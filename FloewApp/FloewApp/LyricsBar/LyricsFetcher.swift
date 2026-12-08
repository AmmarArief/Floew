import FloewCore
import Foundation

/// Retrieves time-synced lyrics from LRCLIB, falling back to LRCLIB search and
/// then NetEase. Every failure path returns `nil`; no network error escapes.
nonisolated final class LyricsFetcher: Sendable {
    // MARK: - Public API

    func fetchSyncedLyrics(
        for track: NowPlayingTrack
    ) async -> (rawText: String, isYRC: Bool, provider: LyricsSourceProvider)? {
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        if Task.isCancelled { return nil }
        if let lyrics = await Self.fetchFromLRCLibLookup(
            title: title,
            artist: artist,
            album: track.album,
            duration: track.duration
        ) {
            return (lyrics, false, .lrclib)
        }

        if Task.isCancelled { return nil }
        if let lyrics = await Self.fetchFromLRCLibSearch(
            title: title,
            artist: artist,
            duration: track.duration
        ) {
            return (lyrics, false, .lrclib)
        }

        if Task.isCancelled { return nil }
        if let lyrics = await Self.fetchFromNetEase(title: title, artist: artist, duration: track.duration) {
            return (lyrics.rawText, lyrics.isYRC, .netease)
        }

        return nil
    }

    // MARK: - LRCLIB

    private static let userAgent = "Floew/1.4.0"
    private static let requestTimeout: TimeInterval = 8

    private struct LRCLibRecord: Decodable {
        let duration: Double?
        let syncedLyrics: String?
    }

    private static func fetchFromLRCLibLookup(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval
    ) async -> String? {
        var queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "album_name", value: album),
        ]
        if duration > 0 {
            queryItems.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        guard let url = lrclibURL(path: "/api/get", queryItems: queryItems),
              let data = await fetchJSONData(from: url),
              let record = try? JSONDecoder().decode(LRCLibRecord.self, from: data) else {
            return nil
        }
        return normalizedSyncedLyrics(record.syncedLyrics)
    }

    private static func fetchFromLRCLibSearch(
        title: String,
        artist: String,
        duration: TimeInterval
    ) async -> String? {
        let queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        guard let url = lrclibURL(path: "/api/search", queryItems: queryItems),
              let data = await fetchJSONData(from: url),
              let records = try? JSONDecoder().decode([LRCLibRecord].self, from: data),
              let best = bestLRCLibRecord(in: records, duration: duration) else {
            return nil
        }
        return normalizedSyncedLyrics(best.syncedLyrics)
    }

    private static func bestLRCLibRecord(
        in records: [LRCLibRecord],
        duration: TimeInterval
    ) -> LRCLibRecord? {
        let candidates = records.filter { normalizedSyncedLyrics($0.syncedLyrics) != nil }
        guard !candidates.isEmpty else { return nil }
        guard duration > 0 else { return candidates.first }
        return candidates.min { lhs, rhs in
            let lhsDelta = abs((lhs.duration ?? 0) - duration)
            let rhsDelta = abs((rhs.duration ?? 0) - duration)
            return lhsDelta < rhsDelta
        }
    }

    private static func normalizedSyncedLyrics(_ lyrics: String?) -> String? {
        guard let lyrics else { return nil }
        let trimmed = lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func lrclibURL(path: String, queryItems: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = queryItems
        return components.url
    }

    // MARK: - NetEase

    private struct NetEaseSearchResponse: Decodable {
        struct Payload: Decodable {
            let songs: [Song]?
        }

        struct Song: Decodable {
            let id: Int64?
            let name: String?
            let duration: Int64?
        }

        let result: Payload?
    }

    private struct NetEaseLyricResponse: Decodable {
        struct Body: Decodable {
            let lyric: String?
        }

        let yrc: Body?
        let lrc: Body?
    }

    private static let netEaseHeaders = [
        "Referer": "https://music.163.com/",
        "Origin": "https://music.163.com",
    ]

    private static func fetchFromNetEase(
        title: String,
        artist: String,
        duration: TimeInterval
    ) async -> (rawText: String, isYRC: Bool)? {
        let query = artist.isEmpty ? title : "\(title) \(artist)"

        var searchComponents = URLComponents()
        searchComponents.scheme = "https"
        searchComponents.host = "music.163.com"
        searchComponents.path = "/api/search/get"
        searchComponents.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "offset", value: "0"),
            URLQueryItem(name: "limit", value: "10"),
        ]
        guard let searchURL = searchComponents.url,
              let searchData = await fetchJSONData(from: searchURL, headers: netEaseHeaders),
              let searchResponse = try? JSONDecoder().decode(NetEaseSearchResponse.self, from: searchData),
              let songID = bestNetEaseSongID(in: searchResponse, title: title, duration: duration) else {
            return nil
        }

        var lyricComponents = URLComponents()
        lyricComponents.scheme = "https"
        lyricComponents.host = "music.163.com"
        lyricComponents.path = "/api/song/lyric"
        lyricComponents.queryItems = [
            URLQueryItem(name: "id", value: String(songID)),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "yv", value: "1"),
            URLQueryItem(name: "tv", value: "-1"),
        ]
        guard let lyricURL = lyricComponents.url,
              let lyricData = await fetchJSONData(from: lyricURL, headers: netEaseHeaders),
              let lyricResponse = try? JSONDecoder().decode(NetEaseLyricResponse.self, from: lyricData) else {
            return nil
        }

        if let yrc = normalizedSyncedLyrics(lyricResponse.yrc?.lyric) {
            return (yrc, true)
        }
        if let lrc = normalizedSyncedLyrics(lyricResponse.lrc?.lyric) {
            return (lrc, false)
        }
        return nil
    }

    private static func bestNetEaseSongID(
        in response: NetEaseSearchResponse,
        title: String,
        duration: TimeInterval
    ) -> Int64? {
        guard let songs = response.result?.songs, !songs.isEmpty else { return nil }

        let scored = songs.compactMap { song -> (id: Int64, score: Double)? in
            guard let id = song.id else { return nil }
            let namePenalty = (song.name ?? "").caseInsensitiveCompare(title) == .orderedSame ? 0.0 : 500.0
            let songDuration = Double(song.duration ?? 0) / 1000.0
            let durationPenalty: Double
            if duration > 0, songDuration > 0 {
                durationPenalty = min(abs(songDuration - duration), 60)
            } else {
                durationPenalty = 0
            }
            return (id, namePenalty + durationPenalty)
        }
        return scored.min { $0.score < $1.score }?.id
    }

    // MARK: - Networking

    private static let maxResponseBytes = 2 * 1024 * 1024

    private static let ephemeralSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = requestTimeout
        config.timeoutIntervalForResource = requestTimeout
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    private static func fetchJSONData(
        from url: URL,
        headers: [String: String] = [:]
    ) async -> Data? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = requestTimeout
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        do {
            let (data, response) = try await ephemeralSession.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode),
                  data.count <= maxResponseBytes else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }
}
