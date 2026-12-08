import Foundation

// MARK: - Configuration

public enum LyricsBarTheme: String, Codable, CaseIterable, Sendable, Identifiable {
    case albumGlow
    case frostedGlass
    case oledPitch
    case minimalClean

    public var id: String { rawValue }
}

public enum LyricsHoverMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case cursorSpotlight
    case hideEntireBar

    public var id: String { rawValue }
}

public enum LyricsVisualizerStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case bars
    case wave
    case dots
    case off

    public var id: String { rawValue }
}

public struct LyricsBarConfig: Codable, Equatable, Sendable {
    public var theme: LyricsBarTheme
    public var hoverMode: LyricsHoverMode
    public var spotlightRadius: Double
    public var pillOpacity: Double
    public var fontSize: Double
    public var visualizerStyle: LyricsVisualizerStyle
    public var showProgressHairline: Bool
    public var showTrackTitle: Bool
    public var showInstrumentalUpNext: Bool
    public var enableThreeFingerMenuBarTap: Bool
    public var autoHideWhenPaused: Bool
    public var enableRomanization: Bool
    public var enableBrowserSources: Bool
    public var marginLeft: Double
    public var notchTrailingMargin: Double
    public var marginTop: Double
    public var marginBottom: Double
    public var toggleHotkey: HotkeyBinding?

    public init(
        theme: LyricsBarTheme = .albumGlow,
        hoverMode: LyricsHoverMode = .cursorSpotlight,
        spotlightRadius: Double = 64,
        pillOpacity: Double = 0.96,
        fontSize: Double = 12.5,
        visualizerStyle: LyricsVisualizerStyle = .bars,
        showProgressHairline: Bool = true,
        showTrackTitle: Bool = true,
        showInstrumentalUpNext: Bool = true,
        enableThreeFingerMenuBarTap: Bool = true,
        autoHideWhenPaused: Bool = false,
        enableRomanization: Bool = true,
        enableBrowserSources: Bool = true,
        marginLeft: Double = 38,
        notchTrailingMargin: Double = 64,
        marginTop: Double = 0,
        marginBottom: Double = 0,
        toggleHotkey: HotkeyBinding? = nil
    ) {
        self.theme = theme
        self.hoverMode = hoverMode
        self.spotlightRadius = min(max(spotlightRadius, 32), 140)
        self.pillOpacity = min(max(pillOpacity, 0.50), 1.0)
        self.fontSize = min(max(fontSize, 10.5), 16.0)
        self.visualizerStyle = visualizerStyle
        self.showProgressHairline = showProgressHairline
        self.showTrackTitle = showTrackTitle
        self.showInstrumentalUpNext = showInstrumentalUpNext
        self.enableThreeFingerMenuBarTap = enableThreeFingerMenuBarTap
        self.autoHideWhenPaused = autoHideWhenPaused
        self.enableRomanization = enableRomanization
        self.enableBrowserSources = enableBrowserSources
        self.marginLeft = min(max(marginLeft, 0), 160)
        self.notchTrailingMargin = min(max(notchTrailingMargin, 0), 160)
        self.marginTop = min(max(marginTop, 0), 12)
        self.marginBottom = min(max(marginBottom, 0), 12)
        self.toggleHotkey = toggleHotkey
    }

    public static let `default` = LyricsBarConfig()

    private enum CodingKeys: String, CodingKey {
        case theme
        case hoverMode
        case spotlightRadius
        case pillOpacity
        case fontSize
        case visualizerStyle
        case showProgressHairline
        case showTrackTitle
        case showInstrumentalUpNext
        case enableThreeFingerMenuBarTap
        case autoHideWhenPaused
        case enableRomanization
        case enableBrowserSources
        case marginLeft
        case notchTrailingMargin
        case marginTop
        case marginBottom
        case toggleHotkey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LyricsBarConfig.default
        self.init(
            theme: try c.decodeIfPresent(LyricsBarTheme.self, forKey: .theme) ?? d.theme,
            hoverMode: try c.decodeIfPresent(LyricsHoverMode.self, forKey: .hoverMode) ?? d.hoverMode,
            spotlightRadius: try c.decodeIfPresent(Double.self, forKey: .spotlightRadius) ?? d.spotlightRadius,
            pillOpacity: try c.decodeIfPresent(Double.self, forKey: .pillOpacity) ?? d.pillOpacity,
            fontSize: try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize,
            visualizerStyle: try c.decodeIfPresent(LyricsVisualizerStyle.self, forKey: .visualizerStyle) ?? d.visualizerStyle,
            showProgressHairline: try c.decodeIfPresent(Bool.self, forKey: .showProgressHairline) ?? d.showProgressHairline,
            showTrackTitle: try c.decodeIfPresent(Bool.self, forKey: .showTrackTitle) ?? d.showTrackTitle,
            showInstrumentalUpNext: try c.decodeIfPresent(Bool.self, forKey: .showInstrumentalUpNext) ?? d.showInstrumentalUpNext,
            enableThreeFingerMenuBarTap: try c.decodeIfPresent(Bool.self, forKey: .enableThreeFingerMenuBarTap) ?? d.enableThreeFingerMenuBarTap,
            autoHideWhenPaused: try c.decodeIfPresent(Bool.self, forKey: .autoHideWhenPaused) ?? d.autoHideWhenPaused,
            enableRomanization: try c.decodeIfPresent(Bool.self, forKey: .enableRomanization) ?? d.enableRomanization,
            enableBrowserSources: try c.decodeIfPresent(Bool.self, forKey: .enableBrowserSources) ?? d.enableBrowserSources,
            marginLeft: try c.decodeIfPresent(Double.self, forKey: .marginLeft) ?? d.marginLeft,
            notchTrailingMargin: try c.decodeIfPresent(Double.self, forKey: .notchTrailingMargin) ?? d.notchTrailingMargin,
            marginTop: try c.decodeIfPresent(Double.self, forKey: .marginTop) ?? d.marginTop,
            marginBottom: try c.decodeIfPresent(Double.self, forKey: .marginBottom) ?? d.marginBottom,
            toggleHotkey: try c.decodeIfPresent(HotkeyBinding.self, forKey: .toggleHotkey) ?? d.toggleHotkey
        )
    }
}

// MARK: - Media & Lyrics Models

public enum MediaSourceKind: String, Codable, Sendable, Equatable {
    case spotify
    case appleMusic
    case browserYouTubeMusic
    case browserSpotifyWeb
    case browserSoundCloud
    case unknown

    public var displayName: String {
        switch self {
        case .spotify: return "Spotify"
        case .appleMusic: return "Apple Music"
        case .browserYouTubeMusic: return "YouTube Music"
        case .browserSpotifyWeb: return "Spotify Web"
        case .browserSoundCloud: return "SoundCloud"
        case .unknown: return "Music"
        }
    }
}

public struct NowPlayingTrack: Codable, Equatable, Sendable {
    public let title: String
    public let artist: String
    public let album: String
    public let duration: TimeInterval
    public let position: TimeInterval
    public let isPlaying: Bool
    public let source: MediaSourceKind
    public let sampledAt: Date

    public init(
        title: String,
        artist: String,
        album: String = "",
        duration: TimeInterval,
        position: TimeInterval,
        isPlaying: Bool,
        source: MediaSourceKind,
        sampledAt: Date = Date()
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = max(0, duration)
        self.position = max(0, position)
        self.isPlaying = isPlaying
        self.source = source
        self.sampledAt = sampledAt
    }

    /// Stable cache key normalized by lowercase trimmed artist + title.
    public var cacheKey: String {
        let normArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(normArtist)__\(normTitle)"
    }

    /// Interpolates the current playback position at `now` when playing.
    public func interpolatedPosition(at now: Date = Date()) -> TimeInterval {
        guard isPlaying else { return position }
        let elapsed = max(0, now.timeIntervalSince(sampledAt))
        let est = position + elapsed
        return duration > 0 ? min(est, duration) : est
    }
}

public struct LyricsWord: Codable, Equatable, Sendable {
    public let startTime: TimeInterval
    public let duration: TimeInterval
    public let text: String

    public init(startTime: TimeInterval, duration: TimeInterval, text: String) {
        self.startTime = max(0, startTime)
        self.duration = max(0, duration)
        self.text = text
    }

    public var endTime: TimeInterval { startTime + duration }
}

public struct LyricsLine: Codable, Equatable, Sendable, Identifiable {
    public let id: Int
    public let startTime: TimeInterval
    public let endTime: TimeInterval?
    public let text: String
    public let words: [LyricsWord]

    public init(
        id: Int,
        startTime: TimeInterval,
        endTime: TimeInterval? = nil,
        text: String,
        words: [LyricsWord] = []
    ) {
        self.id = id
        self.startTime = max(0, startTime)
        self.endTime = endTime
        self.text = text
        self.words = words
    }

    public var hasWordTimings: Bool { !words.isEmpty }
}

public enum LyricsSourceProvider: String, Codable, Sendable, Equatable {
    case lrclib
    case netease
    case cache
    case none

    public var displayName: String {
        switch self {
        case .lrclib: return "LRCLIB"
        case .netease: return "NetEase"
        case .cache: return "Cached"
        case .none: return "None"
        }
    }
}

public struct LyricsDocument: Codable, Equatable, Sendable {
    public let cacheKey: String
    public let trackTitle: String
    public let artist: String
    public let provider: LyricsSourceProvider
    public let lines: [LyricsLine]
    public let fetchedAt: Date

    public init(
        cacheKey: String,
        trackTitle: String,
        artist: String,
        provider: LyricsSourceProvider,
        lines: [LyricsLine],
        fetchedAt: Date = Date()
    ) {
        self.cacheKey = cacheKey
        self.trackTitle = trackTitle
        self.artist = artist
        self.provider = provider
        self.lines = lines.sorted { $0.startTime < $1.startTime }
        self.fetchedAt = fetchedAt
    }

    public var isEmpty: Bool { lines.isEmpty }
}

public enum LyricsDisplayMode: Equatable, Sendable {
    /// Active lyric line with normalized karaoke sweep progress `0...1`.
    case line(text: String, progress: Double, words: [LyricsWord], currentTime: TimeInterval)
    /// Instrumental intro or gap (>4s) showing animated dots + optional next line preview.
    case instrumental(upNext: String?)
    /// Track is playing but no synced lyrics exist.
    case trackOnly(title: String, artist: String)
    /// No music is playing.
    case idle
}
