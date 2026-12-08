import AppKit
import FloewCore
import Foundation

/// Reads the currently playing track from Spotify, Apple Music, or a supported
/// browser tab. Players are only queried when they are already running, so the
/// monitor never launches an app as a side effect of a poll.
nonisolated final class LyricsMediaMonitor: @unchecked Sendable {
    // MARK: - Public API

    func fetchNowPlaying(includeBrowsers: Bool) async -> NowPlayingTrack? {
        let runningBundleIdentifiers = await Self.runningBundleIdentifiers()

        if runningBundleIdentifiers.contains(Self.spotifyBundleIdentifier),
           let track = await Self.fetchSpotifyTrack() {
            return track
        }

        if runningBundleIdentifiers.contains(Self.appleMusicBundleIdentifier),
           let track = await Self.fetchAppleMusicTrack() {
            return track
        }

        guard includeBrowsers else { return nil }

        for target in Self.browserTargets where runningBundleIdentifiers.contains(target.bundleIdentifier) {
            if let track = await Self.fetchBrowserTrack(for: target) {
                return track
            }
        }

        return nil
    }

    func playPause(for source: MediaSourceKind) {
        Self.runControlScript(Self.controlScript(command: "playpause", for: source))
    }

    func nextTrack(for source: MediaSourceKind) {
        Self.runControlScript(Self.controlScript(command: "next track", for: source))
    }

    func previousTrack(for source: MediaSourceKind) {
        Self.runControlScript(Self.controlScript(command: "previous track", for: source))
    }

    // MARK: - Player identities

    private static let spotifyBundleIdentifier = "com.spotify.client"
    private static let appleMusicBundleIdentifier = "com.apple.Music"
    private static let fieldSeparator: Character = "\u{1F}"

    // MARK: - Running applications

    private static func runningBundleIdentifiers() async -> Set<String> {
        await MainActor.run {
            Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }
    }

    // MARK: - Playback control

    private static func controlScript(command: String, for source: MediaSourceKind) -> String? {
        switch source {
        case .spotify:
            return """
            if application "Spotify" is running then
                tell application "Spotify" to \(command)
            end if
            """
        case .appleMusic:
            return """
            if application "Music" is running then
                tell application "Music" to \(command)
            end if
            """
        case .browserYouTubeMusic, .browserSpotifyWeb, .browserSoundCloud, .unknown:
            return nil
        }
    }

    private static func runControlScript(_ source: String?) {
        guard let source else { return }
        Task.detached(priority: .userInitiated) {
            _ = await runAppleScript(source)
        }
    }

    // MARK: - Spotify

    private static let spotifyScript = """
    if application "Spotify" is running then
        tell application "Spotify"
            set playerStateText to (player state as text)
            if playerStateText is "stopped" then return ""
            set separator to ASCII character 31
            set trackName to name of current track
            set trackArtist to artist of current track
            set trackAlbum to album of current track
            set trackDuration to duration of current track
            set trackPosition to player position
            return playerStateText & separator & trackName & separator & trackArtist & separator & trackAlbum & separator & (trackDuration as text) & separator & (trackPosition as text)
        end tell
    end if
    return ""
    """

    private static func fetchSpotifyTrack() async -> NowPlayingTrack? {
        let start = Date()
        guard let output = await runAppleScript(spotifyScript) else { return nil }
        let sampleTime = start.addingTimeInterval(Date().timeIntervalSince(start) / 2)
        let fields = output
            .split(separator: fieldSeparator, maxSplits: 5, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard fields.count == 6 else { return nil }

        let state = fields[0].lowercased()
        let title = fields[1]
        guard !title.isEmpty else { return nil }

        // Spotify reports the track duration in milliseconds and the position in seconds.
        let durationMilliseconds = parseNumber(fields[4])
        let position = parseNumber(fields[5])

        return NowPlayingTrack(
            title: title,
            artist: fields[2],
            album: fields[3],
            duration: durationMilliseconds / 1000,
            position: position,
            isPlaying: state == "playing",
            source: .spotify,
            sampledAt: sampleTime
        )
    }

    /// AppleScript formats reals with the user's locale (`85,76` in Indonesian),
    /// so normalize the decimal separator before parsing.
    static func parseNumber(_ raw: String) -> Double {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Double(trimmed) { return value }
        let normalized = trimmed
            .replacingOccurrences(of: "\u{00A0}", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized) ?? 0
    }

    // MARK: - Apple Music

    private static let appleMusicScript = """
    if application "Music" is running then
        tell application "Music"
            set playerStateText to (player state as text)
            if playerStateText is "stopped" then return ""
            set separator to ASCII character 31
            set trackName to name of current track
            set trackArtist to artist of current track
            set trackAlbum to album of current track
            set trackDuration to duration of current track
            set trackPosition to player position
            return playerStateText & separator & trackName & separator & trackArtist & separator & trackAlbum & separator & (trackDuration as text) & separator & (trackPosition as text)
        end tell
    end if
    return ""
    """

    private static func fetchAppleMusicTrack() async -> NowPlayingTrack? {
        let start = Date()
        guard let output = await runAppleScript(appleMusicScript) else { return nil }
        let sampleTime = start.addingTimeInterval(Date().timeIntervalSince(start) / 2)
        let fields = output
            .split(separator: fieldSeparator, maxSplits: 5, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard fields.count == 6 else { return nil }

        let state = fields[0].lowercased()
        let title = fields[1]
        guard !title.isEmpty else { return nil }

        return NowPlayingTrack(
            title: title,
            artist: fields[2],
            album: fields[3],
            duration: parseNumber(fields[4]),
            position: parseNumber(fields[5]),
            isPlaying: state == "playing",
            source: .appleMusic,
            sampledAt: sampleTime
        )
    }

    // MARK: - Browsers

    private struct BrowserTarget: Sendable {
        let bundleIdentifier: String
        let applicationName: String
        let usesSafariWebScripting: Bool
    }

    private static let browserTargets: [BrowserTarget] = [
        BrowserTarget(
            bundleIdentifier: "com.google.Chrome",
            applicationName: "Google Chrome",
            usesSafariWebScripting: false
        ),
        BrowserTarget(
            bundleIdentifier: "company.thebrowser.Browser",
            applicationName: "Arc",
            usesSafariWebScripting: false
        ),
        BrowserTarget(
            bundleIdentifier: "com.brave.Browser",
            applicationName: "Brave Browser",
            usesSafariWebScripting: false
        ),
        BrowserTarget(
            bundleIdentifier: "com.microsoft.edgemac",
            applicationName: "Microsoft Edge",
            usesSafariWebScripting: false
        ),
        BrowserTarget(
            bundleIdentifier: "com.apple.Safari",
            applicationName: "Safari",
            usesSafariWebScripting: true
        ),
    ]

    /// Single-quoted JavaScript only: it is embedded verbatim inside an AppleScript
    /// string literal, so double quotes or backslashes would need escaping.
    private static let browserProbeJavaScript = """
    (function(){var v=document.querySelector('video,audio');var paused=true;var pos=0;var dur=0;if(v){paused=v.paused;pos=v.currentTime||0;dur=isFinite(v.duration)?v.duration:0;}return JSON.stringify({t:document.title,c:pos,d:dur,k:paused});})()
    """

    private static func browserScript(for target: BrowserTarget) -> String {
        let webScriptingLine = target.usesSafariWebScripting
            ? "set jsResult to (do JavaScript \"\(browserProbeJavaScript)\" in frontTab)"
            : "set jsResult to (execute frontTab javascript \"\(browserProbeJavaScript)\")"
        let tabLookup = target.usesSafariWebScripting
            ? "set frontTab to current tab of front window"
            : "set frontTab to active tab of front window"

        return """
        if application "\(target.applicationName)" is running then
            tell application "\(target.applicationName)"
                if (count of windows) = 0 then return ""
                \(tabLookup)
                set pageURL to URL of frontTab
                if pageURL contains "music.youtube.com" or pageURL contains "open.spotify.com" or pageURL contains "soundcloud.com" then
                    set separator to ASCII character 31
                    set jsResult to ""
                    try
                        \(webScriptingLine)
                    end try
                    return pageURL & separator & jsResult
                end if
            end tell
        end if
        return ""
        """
    }

    private static func fetchBrowserTrack(for target: BrowserTarget) async -> NowPlayingTrack? {
        guard let output = await runAppleScript(browserScript(for: target)) else { return nil }
        let fields = output
            .split(separator: fieldSeparator, maxSplits: 1, omittingEmptySubsequences: false)
            .map(String.init)
        guard fields.count == 2 else { return nil }

        let pageURL = fields[0]
        guard let source = browserSourceKind(for: pageURL) else { return nil }
        return browserTrack(fromJavaScriptResult: fields[1], source: source)
    }

    private static func browserSourceKind(for pageURL: String) -> MediaSourceKind? {
        if pageURL.contains("music.youtube.com") {
            return .browserYouTubeMusic
        }
        if pageURL.contains("open.spotify.com") {
            return .browserSpotifyWeb
        }
        if pageURL.contains("soundcloud.com") {
            return .browserSoundCloud
        }
        return nil
    }

    private static func browserTrack(
        fromJavaScriptResult result: String,
        source: MediaSourceKind
    ) -> NowPlayingTrack? {
        guard let data = result.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }

        let rawTitle = (object["t"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawTitle.isEmpty else { return nil }

        let duration = max(0, object["d"] as? Double ?? 0)
        let position = min(max(0, object["c"] as? Double ?? 0), duration)
        let isPaused = object["k"] as? Bool ?? true
        let (title, artist) = splitBrowserTitle(rawTitle, source: source)

        return NowPlayingTrack(
            title: title,
            artist: artist,
            album: "",
            duration: duration,
            position: position,
            isPlaying: !isPaused,
            source: source
        )
    }

    private static func splitBrowserTitle(
        _ rawTitle: String,
        source: MediaSourceKind
    ) -> (title: String, artist: String) {
        switch source {
        case .browserYouTubeMusic:
            // YouTube Music titles read "Artist - Song - YouTube Music".
            let cleaned = rawTitle.replacingOccurrences(of: " - YouTube Music", with: "")
            let parts = cleaned.components(separatedBy: " - ")
            if parts.count >= 2 {
                return (parts.dropFirst().joined(separator: " - "), parts[0])
            }
            return (cleaned, "")
        case .browserSpotifyWeb:
            // Spotify Web titles read "Song - song and lyrics by Artist | Spotify".
            let cleaned = rawTitle.replacingOccurrences(of: " | Spotify", with: "")
            if let range = cleaned.range(of: " - song and lyrics by ") {
                return (String(cleaned[..<range.lowerBound]), String(cleaned[range.upperBound...]))
            }
            return (cleaned, "")
        case .browserSoundCloud:
            // SoundCloud titles read "Song by Artist | Listen online for free on SoundCloud".
            let cleaned = rawTitle
                .replacingOccurrences(of: " | Listen online for free on SoundCloud", with: "")
                .replacingOccurrences(of: "Stream ", with: "")
            if let range = cleaned.range(of: " by ") {
                return (String(cleaned[..<range.lowerBound]), String(cleaned[range.upperBound...]))
            }
            return (cleaned, "")
        case .spotify, .appleMusic, .unknown:
            return (rawTitle, "")
        }
    }

    // MARK: - AppleScript runner

    private static func runAppleScript(_ source: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: runAppleScriptSynchronously(source))
            }
        }
    }

    private static let appleScriptTimeout: TimeInterval = 1.5

    private static func runAppleScriptSynchronously(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]

        let standardOutput = Pipe()
        process.standardOutput = standardOutput
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return nil
        }

        let killer = DispatchWorkItem {
            if process.isRunning {
                process.terminate()
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(
            deadline: .now() + appleScriptTimeout,
            execute: killer
        )

        let data = standardOutput.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()

        guard process.terminationStatus == 0,
              let output = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
