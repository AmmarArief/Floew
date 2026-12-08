import AppKit
import Combine
import FloewCore
import class FloewCore.Cancellable
import Foundation

/// Coordinates Floew's menu bar Lyrics Bar: 3-finger menu bar tap trigger,
/// zero-idle-drain media polling, LRCLIB/NetEase lyric fetching with offline
/// disk caching, karaoke sweep ticks, and the floating click-through panel.
@MainActor
final class LyricsBarManager: ObservableObject, LyricsBarManaging {
    @Published private(set) var isVisible = false
    @Published private(set) var currentTrack: NowPlayingTrack?
    @Published private(set) var currentDocument: LyricsDocument?
    @Published private(set) var displayMode: LyricsDisplayMode = .idle
    @Published private(set) var trackProgress: Double = 0
    @Published private(set) var timingOffsetSeconds: Double = 0
    @Published private(set) var isFetchingLyrics = false
    @Published private(set) var config: LyricsBarConfig
    @Published private(set) var cachedLyricsCount = 0
    @Published private(set) var cachedLyricsBytes: Int64 = 0

    private let settingsStore: SettingsStore
    private let mediaMonitor = LyricsMediaMonitor()
    private let fetcher = LyricsFetcher()
    private let diskCache = LyricsDiskCache()
    private let gestureMonitor = LyricsBarGestureMonitor()

    private lazy var panelController = LyricsBarPanelController(controller: self)

    private var settingsToken: Cancellable?
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var fetchTask: Task<Void, Never>?
    private var lastFetchedCacheKey: String?
    private var offsetsByTrack: [String: Double] = [:]
    private var activeScreen: NSScreen?
    private var isPolling = false

    private static let mediaPollInterval: TimeInterval = 0.6
    private static let displayTickInterval: TimeInterval = 1.0 / 30.0
    /// Small lead compensation for player reporting + UI frame pipeline latency.
    private static let defaultSyncLeadSeconds: TimeInterval = 0.15

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        self.config = settingsStore.lyricsBar

        self.gestureMonitor.onThreeFingerMenuBarTap = { [weak self] screen in
            self?.handleThreeFingerMenuBarTap(on: screen)
        }
        syncGestureMonitor()
        refreshCacheStats()

        self.settingsToken = settingsStore.onChange { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let latest = self.settingsStore.lyricsBar
                if latest != self.config {
                    self.config = latest
                    self.syncGestureMonitor()
                    self.recomputeDisplayState()
                    self.syncPanelVisibility()
                    if self.isVisible { self.panelController.relayoutIfShown() }
                }
            }
        }
    }

    deinit {
        pollTimer?.invalidate()
        tickTimer?.invalidate()
        fetchTask?.cancel()
        settingsToken?.cancel()
    }

    // MARK: - Visibility & Gesture

    func toggleVisibility() {
        setVisible(!isVisible, on: activeScreen)
    }

    func setVisible(_ visible: Bool) {
        setVisible(visible, on: activeScreen)
    }

    private func handleThreeFingerMenuBarTap(on screen: NSScreen?) {
        guard config.enableThreeFingerMenuBarTap else { return }
        if isVisible {
            if let screen, activeScreen != screen {
                activeScreen = screen
                panelController.updateScreen(screen)
            } else {
                setVisible(false, on: screen)
            }
        } else {
            setVisible(true, on: screen)
        }
    }

    private func setVisible(_ visible: Bool, on screen: NSScreen?) {
        if let screen {
            activeScreen = screen
        }
        guard isVisible != visible else {
            if visible, let screen {
                panelController.updateScreen(screen)
            }
            return
        }
        isVisible = visible
        syncPanelVisibility()
        syncTimers()
        if visible {
            Task { await pollNowPlaying() }
        }
    }

    /// Lightweight one-shot poll when the user opens Floew's popover so the
    /// Now Playing control card shows fresh info without background polling.
    func refreshNowPlayingForPopover() {
        Task { await pollNowPlaying() }
    }

    // MARK: - Playback Controls

    func playPause() {
        let source = currentTrack?.source ?? .spotify
        mediaMonitor.playPause(for: source)
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            await pollNowPlaying()
        }
    }

    func nextTrack() {
        let source = currentTrack?.source ?? .spotify
        mediaMonitor.nextTrack(for: source)
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            await pollNowPlaying()
        }
    }

    func previousTrack() {
        let source = currentTrack?.source ?? .spotify
        mediaMonitor.previousTrack(for: source)
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            await pollNowPlaying()
        }
    }

    // MARK: - Timing Offset

    func adjustTimingOffset(by deltaSeconds: Double) {
        let updated = ((timingOffsetSeconds + deltaSeconds) * 10).rounded() / 10
        timingOffsetSeconds = min(max(updated, -10.0), 10.0)
        if let key = currentTrack?.cacheKey {
            offsetsByTrack[key] = timingOffsetSeconds
        }
        recomputeDisplayState()
    }

    func resetTimingOffset() {
        timingOffsetSeconds = 0
        if let key = currentTrack?.cacheKey {
            offsetsByTrack.removeValue(forKey: key)
        }
        recomputeDisplayState()
    }

    // MARK: - Config & Cache

    func updateConfig(_ mutate: (inout LyricsBarConfig) -> Void) {
        var next = config
        mutate(&next)
        guard next != config else { return }
        config = next
        try? settingsStore.setLyricsBar(next)
        syncGestureMonitor()
        syncPanelVisibility()
        if isVisible { panelController.relayoutIfShown() }
        recomputeDisplayState()
    }

    func clearLyricsCache() {
        diskCache.clearAll()
        refreshCacheStats()
    }

    func refreshCacheStats() {
        let stats = diskCache.stats()
        cachedLyricsCount = stats.count
        cachedLyricsBytes = stats.totalBytes
    }

    // MARK: - Polling & Lyrics Resolution

    private func pollNowPlaying() async {
        guard !isPolling else { return }
        isPolling = true
        defer { isPolling = false }

        let includeBrowsers = config.enableBrowserSources
        let track = await mediaMonitor.fetchNowPlaying(includeBrowsers: includeBrowsers)
        let previousKey = currentTrack?.cacheKey
        currentTrack = track

        guard let track else {
            currentDocument = nil
            lastFetchedCacheKey = nil
            timingOffsetSeconds = 0
            recomputeDisplayState()
            syncPanelVisibility()
            syncTickTimer()
            return
        }

        if track.cacheKey != previousKey {
            timingOffsetSeconds = offsetsByTrack[track.cacheKey] ?? 0
            loadOrFetchLyrics(for: track)
        }
        recomputeDisplayState()
        syncPanelVisibility()
        syncTickTimer()
    }

    private func loadOrFetchLyrics(for track: NowPlayingTrack) {
        let key = track.cacheKey
        guard lastFetchedCacheKey != key else { return }
        lastFetchedCacheKey = key
        fetchTask?.cancel()

        if let cached = diskCache.load(cacheKey: key) {
            currentDocument = cached
            isFetchingLyrics = false
            recomputeDisplayState()
            return
        }

        currentDocument = nil
        isFetchingLyrics = true
        recomputeDisplayState()

        let fetcher = self.fetcher
        let cache = self.diskCache
        fetchTask = Task { [weak self] in
            let fetched = await fetcher.fetchSyncedLyrics(for: track)
            guard !Task.isCancelled else { return }

            let doc: LyricsDocument?
            if let fetched {
                let parsed = fetched.isYRC
                    ? LyricsParser.parseYRC(
                        fetched.rawText,
                        cacheKey: key,
                        trackTitle: track.title,
                        artist: track.artist,
                        provider: fetched.provider
                    )
                    : LyricsParser.parseLRC(
                        fetched.rawText,
                        cacheKey: key,
                        trackTitle: track.title,
                        artist: track.artist,
                        provider: fetched.provider
                    )
                if !parsed.isEmpty {
                    cache.save(parsed)
                    doc = parsed
                } else {
                    doc = nil
                }
            } else {
                doc = nil
            }

            await MainActor.run { [weak self] in
                guard let self, self.currentTrack?.cacheKey == key else { return }
                self.currentDocument = doc
                self.isFetchingLyrics = false
                self.refreshCacheStats()
                self.recomputeDisplayState()
            }
        }
    }

    private func recomputeDisplayState() {
        guard let track = currentTrack else {
            displayMode = .idle
            trackProgress = 0
            return
        }
        let now = Date()
        let position = track.interpolatedPosition(at: now)
        trackProgress = track.duration > 0 ? min(max(position / track.duration, 0), 1) : 0
        displayMode = LyricsParser.resolveDisplayMode(
            document: currentDocument,
            track: track,
            at: position,
            timingOffset: timingOffsetSeconds + Self.defaultSyncLeadSeconds,
            showInstrumentalUpNext: config.showInstrumentalUpNext,
            enableRomanization: config.enableRomanization
        )
    }

    // MARK: - Timers & Monitors

    private func syncGestureMonitor() {
        if config.enableThreeFingerMenuBarTap {
            gestureMonitor.start()
        } else {
            gestureMonitor.stop()
        }
    }

    private func syncPanelVisibility() {
        let shouldShow = isVisible && !(config.autoHideWhenPaused && currentTrack?.isPlaying == false)
        if shouldShow {
            panelController.show(on: activeScreen)
        } else {
            panelController.hide()
        }
    }

    private func syncTimers() {
        if isVisible {
            if pollTimer == nil {
                let timer = Timer(timeInterval: Self.mediaPollInterval, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        await self?.pollNowPlaying()
                    }
                }
                timer.tolerance = 0.25
                RunLoop.main.add(timer, forMode: .common)
                pollTimer = timer
            }
        } else {
            pollTimer?.invalidate()
            pollTimer = nil
        }
        syncTickTimer()
    }

    private func syncTickTimer() {
        let needsTicks = isVisible && (currentTrack?.isPlaying == true)
        if needsTicks {
            if tickTimer == nil {
                let timer = Timer(timeInterval: Self.displayTickInterval, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.recomputeDisplayState()
                    }
                }
                timer.tolerance = 0.02
                RunLoop.main.add(timer, forMode: .common)
                tickTimer = timer
            }
        } else {
            tickTimer?.invalidate()
            tickTimer = nil
        }
    }

    // MARK: - Termination

    func cleanupOnTerminate() {
        pollTimer?.invalidate()
        pollTimer = nil
        tickTimer?.invalidate()
        tickTimer = nil
        fetchTask?.cancel()
        fetchTask = nil
        gestureMonitor.stop()
        panelController.hide()
        settingsToken?.cancel()
        settingsToken = nil
    }
}
