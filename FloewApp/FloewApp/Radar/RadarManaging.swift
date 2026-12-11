import Combine
import FloewCore
import Foundation

/// View-facing contract for Floew's Project & Agent Radar (`Agents`, `Projects`, `Caches`).
@MainActor
protocol RadarManaging: ObservableObject {
    var agents: [RadarAgentEntry] { get }
    var repos: [RadarRepoEntry] { get }
    var caches: [RadarCacheEntry] { get }

    var isHerdrAvailable: Bool { get }
    var isScanningAgents: Bool { get }
    var isScanningRepos: Bool { get }
    var isScanningCaches: Bool { get }
    var lastError: String? { get }
    var armedBellCount: Int { get }
    var isNotificationPermissionDenied: Bool { get }
    var deniedWatchRootPaths: [String] { get }

    /// PIDs of agents that finished their turn and are waiting for review.
    var readyAgentPIDs: Set<Int32> { get }
    var readyAgentCount: Int { get }
    /// e.g. `"Antigravity · ammar ready for review"` or
    /// `"2 agents ready for review"`, or `nil` when nothing is ready.
    var readyAgentSummary: String? { get }

    func refreshAgents() async
    func forceRefreshAgents() async
    func refreshRepos() async
    func forceRefreshRepos() async
    func refreshCaches() async
    func forceRefreshCaches() async

    func toggleBell(pid: Int32)
    func armAllRunningBuilds()
    func jumpToAgent(_ agent: RadarAgentEntry)
    func acknowledgeReady(pid: Int32)
    func clearAllReadyAgents()

    func openRepoInTerminal(_ repo: RadarRepoEntry)
    func openRepoInEditor(_ repo: RadarRepoEntry)
    func openRepoInFinder(_ repo: RadarRepoEntry)
    func openRepoRemote(_ repo: RadarRepoEntry)

    func trashCache(_ cache: RadarCacheEntry) async
    func trashAllCaches() async
    func openNotificationSettings()
    func openFilesAndFoldersSettings()
    func clearError()
}
