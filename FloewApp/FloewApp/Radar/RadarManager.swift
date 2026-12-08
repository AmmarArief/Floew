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
    @Published private(set) var readyAgentPIDs: Set<Int32> = []

    var armedBellCount: Int { armedBells.count }

    var readyAgentCount: Int { readyAgentPIDs.count }

    var readyAgentSummary: String? {
        let ready = agents.filter { readyAgentPIDs.contains($0.pid) }
        switch ready.count {
        case 0:
            return nil
        case 1:
            let title = ready[0].displayTitle
            return settingsStore.language.t(
                "\(title) ready for review",
                id: "\(title) siap dicek"
            )
        default:
            let count = ready.count
            return settingsStore.language.t(
                "\(count) agents ready for review",
                id: "\(count) agen siap dicek"
            )
        }
    }

    /// Injected by `AppDelegate` so finished builds or settled agents post a
    /// native macOS notification via `NotificationHelper`.
    var onWatchedProcessFinished: ((String, String) -> Void)?

    private struct ArmedBellState {
        let title: String
        let isBuild: Bool
        var wasBusy: Bool
    }

    private let settingsStore: SettingsStore
    private let processScanner = RadarProcessScanner()
    private let repoScanner = RadarRepoScanner()

    private var armedBells: [Int32: ArmedBellState] = [:]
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
            for entry in updated where entry.kind.isBuild && armedBells[entry.pid] == nil {
                armedBells[entry.pid] = ArmedBellState(
                    title: entry.displayTitle,
                    isBuild: true,
                    wasBusy: entry.status.isBusy
                )
            }
        }

        evaluateArmedBells(against: updated)

        for idx in updated.indices {
            updated[idx].isBellArmed = armedBells[updated[idx].pid] != nil
        }
        agents = updated
        if !readyAgentPIDs.isEmpty {
            // Drop ready badges for agents that already exited.
            readyAgentPIDs.formIntersection(updated.map(\.pid))
        }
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
        let found = await repoScanner.scanRepos(roots: roots)
        lastReposScanAt = Date()
        repos = found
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
        if armedBells[pid] != nil {
            armedBells.removeValue(forKey: pid)
        } else if let entry = agents.first(where: { $0.pid == pid }) {
            armedBells[pid] = ArmedBellState(
                title: entry.displayTitle,
                isBuild: entry.kind.isBuild,
                wasBusy: entry.status.isBusy
            )
            didArm = true
        }
        for idx in agents.indices where agents[idx].pid == pid {
            agents[idx].isBellArmed = armedBells[pid] != nil
        }
        syncBellWatcherTimer()
        if didArm {
            Task { await ensureNotificationPermission() }
        }
    }

    func armAllRunningBuilds() {
        var armedAny = false
        for idx in agents.indices where agents[idx].kind.isBuild || agents[idx].status == .building {
            let entry = agents[idx]
            armedBells[entry.pid] = ArmedBellState(
                title: entry.displayTitle,
                isBuild: true,
                wasBusy: entry.status.isBusy
            )
            agents[idx].isBellArmed = true
            armedAny = true
        }
        syncBellWatcherTimer()
        if armedAny {
            Task { await ensureNotificationPermission() }
        }
    }

    func openNotificationSettings() {
        NotificationHelper.openSystemNotificationSettings()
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
        guard !armedBells.isEmpty else { return }
        let byPID = Dictionary(uniqueKeysWithValues: liveAgents.map { ($0.pid, $0) })
        let lang = settingsStore.language
        var exitedPIDs: [Int32] = []

        for (pid, var state) in armedBells {
            if let current = byPID[pid] {
                if state.wasBusy && current.status == .idle {
                    // Keep the bell armed across turns until the user turns it
                    // off manually or the process exits, resetting `wasBusy` so
                    // the next turn notifies again when it finishes.
                    state.wasBusy = false
                    armedBells[pid] = state
                    onWatchedProcessFinished?(
                        lang.t("\(state.title) finished", id: "\(state.title) selesai"),
                        lang.t("Session is now idle and ready for review.", id: "Sesi sudah idle dan siap dicek.")
                    )
                } else if current.status.isBusy && !state.wasBusy {
                    state.wasBusy = true
                    armedBells[pid] = state
                }
            } else {
                exitedPIDs.append(pid)
                let body = state.isBuild
                    ? lang.t("Build process exited.", id: "Proses build telah selesai.")
                    : lang.t("Agent process exited.", id: "Proses agent telah berakhir.")
                onWatchedProcessFinished?(
                    lang.t("\(state.title) completed", id: "\(state.title) selesai"),
                    body
                )
            }
        }

        for pid in exitedPIDs {
            armedBells.removeValue(forKey: pid)
        }
    }

    private func syncBellWatcherTimer() {
        if armedBells.isEmpty {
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
        readyAgentPIDs.remove(pid)
    }

    func clearAllReadyAgents() {
        readyAgentPIDs.removeAll()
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
        armedBells.removeAll()
        settingsToken?.cancel()
        settingsToken = nil
    }
}
