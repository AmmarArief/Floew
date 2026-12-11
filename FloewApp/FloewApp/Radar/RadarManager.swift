import AppKit
import Combine
import FloewCore
import class FloewCore.Cancellable
import Foundation
import UserNotifications

/// Coordinates live AI agent / build scanning, Git repository discovery, safe
/// developer cache trashing, and zero-idle-cost completion notifications for
/// Floew's Project & Agent Radar.
@MainActor
final class RadarManager: ObservableObject, RadarManaging {
    @Published private(set) var agents: [RadarAgentEntry] = []
    @Published private(set) var repos: [RadarRepoEntry] = []
    @Published private(set) var caches: [RadarCacheEntry] = []

    @Published private(set) var isHerdrAvailable = false
    @Published private(set) var isScanningAgents = false
    @Published private(set) var isScanningRepos = false
    @Published private(set) var isScanningCaches = false
    @Published private(set) var lastError: String?
    @Published private(set) var isNotificationPermissionDenied = false
    @Published private(set) var deniedWatchRootPaths: [String] = []
    @Published private(set) var readyAgentPIDs: Set<Int32> = []

    var armedBellCount: Int { bellTracker.armedCount }

    var readyAgentCount: Int { readyAgentPIDs.count }

    var readyAgentSummary: String? {
        let readyCount = readyAgentPIDs.count
        switch readyCount {
        case 0:
            return nil
        case 1:
            guard let pid = readyAgentPIDs.first else { return nil }
            let title = bellTracker.readyTitles[pid]
                ?? agents.first(where: { $0.pid == pid })?.displayTitle
                ?? "Agent"
            return settingsStore.language.t(
                "\(title) ready for review",
                id: "\(title) siap dicek"
            )
        default:
            return settingsStore.language.t(
                "\(readyCount) agents ready for review",
                id: "\(readyCount) agen siap dicek"
            )
        }
    }

    /// Injected by `AppDelegate` so finished builds or settled agents post a
    /// native macOS notification via `NotificationHelper`.
    var onWatchedProcessFinished: ((String, String) -> Void)?

    private let settingsStore: SettingsStore
    private let processScanner = RadarProcessScanner()
    private let repoScanner = RadarRepoScanner()

    private var bellTracker = RadarBellTracker()
    private var bellWatcherTimer: Timer?
    private var settingsToken: Cancellable?

    private var lastAgentsScanAt: Date?
    private var lastReposScanAt: Date?
    private var lastCachesScanAt: Date?

    private static let automaticCoalesceWindow: TimeInterval = 2.5
    private static let cachesCoalesceWindow: TimeInterval = 10.0
    private static let bellPollInterval: TimeInterval = 5.0

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        self.settingsToken = settingsStore.onChange { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Invalidate coalesce timestamps when roots or patterns change.
                self.lastAgentsScanAt = nil
                self.lastReposScanAt = nil
                self.lastCachesScanAt = nil
            }
        }
    }

    deinit {
        bellWatcherTimer?.invalidate()
        bellWatcherTimer = nil
        settingsToken?.cancel()
        settingsToken = nil
    }

    // MARK: - Refresh

    func refreshAgents() async {
        await scanAgents(force: false)
    }

    func forceRefreshAgents() async {
        await scanAgents(force: true)
    }

    func refreshRepos() async {
        await scanRepos(force: false)
    }

    func forceRefreshRepos() async {
        await scanRepos(force: true)
    }

    func refreshCaches() async {
        await scanCaches(force: false)
    }

    func forceRefreshCaches() async {
        await scanCaches(force: true)
    }

    private func scanAgents(force: Bool) async {
        guard !isScanningAgents else { return }
        if !force, let last = lastAgentsScanAt,
           Date().timeIntervalSince(last) < Self.automaticCoalesceWindow {
            return
        }
        isScanningAgents = true
        defer { isScanningAgents = false }

        let config = settingsStore.radar
        let result = await processScanner.scanAgents(
            customPatterns: config.customAgentPatterns,
            enableHerdr: config.enableHerdrIntegration
        )
        lastAgentsScanAt = Date()
        isHerdrAvailable = result.herdrAvailable

        var updated = result.agents
        if config.watchAllBuildsByDefault {
            for entry in updated where entry.kind.isBuild && !bellTracker.isArmed(entry.pid) {
                bellTracker.arm(agent: entry)
            }
        }

        evaluateArmedBells(against: updated)

        for idx in updated.indices {
            updated[idx].isBellArmed = bellTracker.isArmed(updated[idx].pid)
        }
        agents = updated
        syncReadyStateFromTracker()
        syncBellWatcherTimer()
        await refreshNotificationPermissionStatus()
    }

    private func scanRepos(force: Bool) async {
        guard !isScanningRepos else { return }
        if !force, let last = lastReposScanAt,
           Date().timeIntervalSince(last) < Self.automaticCoalesceWindow {
            return
        }
        isScanningRepos = true
        defer { isScanningRepos = false }

        let roots = settingsStore.radar.watchRootPaths
        let result = await repoScanner.scanRepos(roots: roots)
        lastReposScanAt = Date()
        repos = result.repos
        deniedWatchRootPaths = result.deniedPaths
    }

    private func scanCaches(force: Bool) async {
        guard !isScanningCaches else { return }
        if !force, let last = lastCachesScanAt,
           Date().timeIntervalSince(last) < Self.cachesCoalesceWindow {
            return
        }
        isScanningCaches = true
        defer { isScanningCaches = false }

        let roots = settingsStore.radar.watchRootPaths
        let found = await repoScanner.scanCaches(roots: roots)
        lastCachesScanAt = Date()
        caches = found
    }

    // MARK: - Bell Watcher (Zero Idle Drain)

    func toggleBell(pid: Int32) {
        var didArm = false
        if let entry = agents.first(where: { $0.pid == pid }) {
            didArm = bellTracker.toggle(agent: entry)
        } else if bellTracker.isArmed(pid) {
            bellTracker.acknowledgeReady(pid: pid)
        }
        for idx in agents.indices where agents[idx].pid == pid {
            agents[idx].isBellArmed = bellTracker.isArmed(pid)
        }
        syncReadyStateFromTracker()
        syncBellWatcherTimer()
        if didArm {
            Task { await ensureNotificationPermission() }
        }
    }

    func armAllRunningBuilds() {
        var armedAny = false
        for idx in agents.indices where agents[idx].kind.isBuild || agents[idx].status == .building {
            let entry = agents[idx]
            bellTracker.arm(agent: entry)
            agents[idx].isBellArmed = true
            armedAny = true
        }
        syncReadyStateFromTracker()
        syncBellWatcherTimer()
        if armedAny {
            Task { await ensureNotificationPermission() }
        }
    }

    func openNotificationSettings() {
        NotificationHelper.openSystemNotificationSettings()
    }

    func openFilesAndFoldersSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func ensureNotificationPermission() async {
        let status = await NotificationHelper.ensureAuthorization()
        isNotificationPermissionDenied = (status == .denied)
    }

    private func refreshNotificationPermissionStatus() async {
        let status = await NotificationHelper.authorizationStatus()
        isNotificationPermissionDenied = (status == .denied)
    }

    private func evaluateArmedBells(against liveAgents: [RadarAgentEntry]) {
        let events = bellTracker.evaluate(against: liveAgents)
        guard !events.isEmpty else { return }
        let lang = settingsStore.language

        for event in events {
            switch event {
            case .finished(_, let title):
                onWatchedProcessFinished?(
                    lang.t("\(title) finished", id: "\(title) selesai"),
                    lang.t("Session is now idle and ready for review.", id: "Sesi sudah idle dan siap dicek.")
                )
            case .exited(_, let title, let isBuild):
                let body = isBuild
                    ? lang.t("Build process exited.", id: "Proses build telah selesai.")
                    : lang.t("Agent process exited.", id: "Proses agent telah berakhir.")
                onWatchedProcessFinished?(
                    lang.t("\(title) completed", id: "\(title) selesai"),
                    body
                )
            }
        }
    }

    private func syncReadyStateFromTracker() {
        if readyAgentPIDs != bellTracker.readyPIDs {
            readyAgentPIDs = bellTracker.readyPIDs
        }
    }

    private func syncBellWatcherTimer() {
        if bellTracker.armedCount == 0 {
            bellWatcherTimer?.invalidate()
            bellWatcherTimer = nil
            return
        }
        guard bellWatcherTimer == nil else { return }
        let timer = Timer(timeInterval: Self.bellPollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.scanAgents(force: true)
            }
        }
        timer.tolerance = 1.0
        RunLoop.main.add(timer, forMode: .common)
        bellWatcherTimer = timer
    }

    // MARK: - Actions

    func jumpToAgent(_ agent: RadarAgentEntry) {
        acknowledgeReady(pid: agent.pid)
        processScanner.jumpToAgent(agent, preferredTerminal: settingsStore.radar.preferredTerminal)
    }

    func acknowledgeReady(pid: Int32) {
        bellTracker.acknowledgeReady(pid: pid)
        syncReadyStateFromTracker()
    }

    func clearAllReadyAgents() {
        bellTracker.clearAllReady()
        syncReadyStateFromTracker()
    }

    func openRepoInTerminal(_ repo: RadarRepoEntry) {
        repoScanner.openInTerminal(repo.path, app: settingsStore.radar.preferredTerminal)
    }

    func openRepoInEditor(_ repo: RadarRepoEntry) {
        repoScanner.openInEditor(repo.path, app: settingsStore.radar.preferredEditor)
    }

    func openRepoInFinder(_ repo: RadarRepoEntry) {
        repoScanner.openInFinder(repo.path)
    }

    func openRepoRemote(_ repo: RadarRepoEntry) {
        guard let url = repo.remoteURL else { return }
        repoScanner.openURL(url)
    }

    func trashCache(_ cache: RadarCacheEntry) async {
        let scanner = repoScanner
        let path = cache.path
        do {
            try await Task.detached(priority: .userInitiated) {
                try scanner.moveCacheToTrash(path: path)
            }.value
            caches.removeAll { $0.path == path }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func trashAllCaches() async {
        let snapshot = caches
        guard !snapshot.isEmpty else { return }
        let scanner = repoScanner
        var removedPaths = Set<String>()
        var firstError: String?

        for entry in snapshot {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try scanner.moveCacheToTrash(path: entry.path)
                }.value
                removedPaths.insert(entry.path)
            } catch {
                if firstError == nil { firstError = error.localizedDescription }
            }
        }
        caches.removeAll { removedPaths.contains($0.path) }
        lastError = firstError
    }

    func clearError() {
        lastError = nil
    }

    // MARK: - Termination

    func cleanupOnTerminate() {
        bellWatcherTimer?.invalidate()
        bellWatcherTimer = nil
        bellTracker.clearAll()
        syncReadyStateFromTracker()
        settingsToken?.cancel()
        settingsToken = nil
    }
}
