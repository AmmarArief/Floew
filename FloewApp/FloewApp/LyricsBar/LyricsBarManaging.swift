import Combine
import FloewCore
import Foundation

/// Shared contract for Floew's Lyrics Bar controller, observed by the floating
/// menu bar pill, the menu bar popover card, and the Settings tab.
@MainActor
protocol LyricsBarManaging: ObservableObject {
    /// Whether the menu bar lyrics overlay is currently enabled (default false).
    var isVisible: Bool { get }
    /// Current live track, if any player is active.
    var currentTrack: NowPlayingTrack? { get }
    /// Loaded synced lyrics document for `currentTrack`, if found.
    var currentDocument: LyricsDocument? { get }
    /// Resolved display state for the current playback timestamp.
    var displayMode: LyricsDisplayMode { get }
    /// Normalized `0...1` track progress for the `1.5pt` hairline.
    var trackProgress: Double { get }
    /// Per-track user timing offset in seconds (e.g. `-0.2`, `+0.4`).
    var timingOffsetSeconds: Double { get }
    /// Whether a lyrics fetch is currently in flight.
    var isFetchingLyrics: Bool { get }
    /// Current saved Lyrics Bar configuration.
    var config: LyricsBarConfig { get }
    /// Number of cached lyric files stored locally on disk.
    var cachedLyricsCount: Int { get }
    /// Total bytes used by cached lyric files on disk.
    var cachedLyricsBytes: Int64 { get }

    func toggleVisibility()
    func setVisible(_ visible: Bool)
    func playPause()
    func nextTrack()
    func previousTrack()
    func adjustTimingOffset(by deltaSeconds: Double)
    func resetTimingOffset()
    func updateConfig(_ mutate: (inout LyricsBarConfig) -> Void)
    func clearLyricsCache()
    func refreshCacheStats()
}
