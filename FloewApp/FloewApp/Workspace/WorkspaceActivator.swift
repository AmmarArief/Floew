import AppKit
import Combine
import FloewCore

/// Orchestrates the 7-step Workspace activation sequence (spec §3.5):
///   1. Quit apps (gentle + 5s grace + notify on survivors)
///   2. Launch apps (parallel)
///   3. Settle 1.5s (new windows appear)
///   4. Apply layout (reuses V0.2 Coordinator.applyLayout)
///   5. Run Focus On shortcut (if set)
///   6. Persist activeWorkspaceID
///   7. Notification banner "已啟動 <name> 情境"
///
/// Interpolated strings use the `String(format: String(localized:), arg)`
/// pattern per Cross-cutting §1 so that zh-HK / en catalog values like
/// `"Activated %@"` / `「已啟動 %@ 情境」` resolve correctly.
@MainActor
final class WorkspaceActivator {
    private let appLauncher: AppLauncher
    private let focusController: FocusController
    private let workspaceStore: WorkspaceStore
    private let layoutStore: LayoutStore
    /// Injected to decouple from Coordinator (avoid circular ownership).
    /// Production wire passes `coordinator.applyLayout`. Returns `true` when
    /// the layout was actually applied — the activator uses this to decide
    /// whether to show the success banner and persist `activeWorkspaceID`.
    /// The optional `NSScreen?` parameter targets a specific display; `nil`
    /// means "use ScreenResolver.activeScreen()" (legacy single-display path).
    private let applyLayout: (UUID, NSScreen?) async -> Bool
    private let notifier: NotificationHelper
    private let desktopSwitcher: DesktopSwitching?
    private weak var appPolicyEnforcer: WorkspaceAppPolicyEnforcing?

    /// Window-position memory bridges. Optional so previews / tests can build
    /// an activator without AppKit window plumbing.
    private let windowPositionRecorder: WindowPositionRecorder?
    private let windowAnimator: WindowAnimator?
    private let animationConfig: () -> AnimationConfig
    private let isLayoutPaused: () -> Bool

    private let diagnostics: DiagnosticSink

    init(
        appLauncher: AppLauncher,
        focusController: FocusController,
        workspaceStore: WorkspaceStore,
        layoutStore: LayoutStore,
        applyLayout: @escaping (UUID, NSScreen?) async -> Bool,
        notifier: NotificationHelper,
        desktopSwitcher: DesktopSwitching? = nil,
        appPolicyEnforcer: WorkspaceAppPolicyEnforcing? = nil,
        windowPositionRecorder: WindowPositionRecorder? = nil,
        windowAnimator: WindowAnimator? = nil,
        animationConfig: @escaping () -> AnimationConfig = { .default },
        isLayoutPaused: @escaping () -> Bool = { false },
        diagnostics: DiagnosticSink = .noop
    ) {
        self.appLauncher = appLauncher
        self.focusController = focusController
        self.workspaceStore = workspaceStore
        self.layoutStore = layoutStore
        self.applyLayout = applyLayout
        self.notifier = notifier
        self.desktopSwitcher = desktopSwitcher
        self.appPolicyEnforcer = appPolicyEnforcer
        self.windowPositionRecorder = windowPositionRecorder
        self.windowAnimator = windowAnimator
        self.animationConfig = animationConfig
        self.isLayoutPaused = isLayoutPaused
        self.diagnostics = diagnostics
    }

    /// Returns after the Workspace is activated (all async steps complete).
    func activate(workspaceID: UUID) async {
        guard let workspace = workspaceStore.workspaces.first(where: { $0.id == workspaceID }) else {
            NSLog("[Floew] WorkspaceActivator.activate: unknown workspace \(workspaceID)")
            return
        }

        // Transient windows appear while apps launch and restore; never let
        // those overwrite the snapshots we are about to restore.
        windowPositionRecorder?.beginPause()
        defer { windowPositionRecorder?.endPause() }

        appPolicyEnforcer?.beginActivation(workspaceID: workspaceID)
        defer { appPolicyEnforcer?.finishActivation() }

        // Previous Workspace's Focus Off (per §4.8: do NOT re-run its appsToQuit).
        if let previous = workspaceStore.activeWorkspaceID,
           previous != workspaceID,
           let previousWorkspace = workspaceStore.workspaces.first(where: { $0.id == previous }) {
            focusController.run(focusMode: previousWorkspace.focusMode, activating: false)
        }

        // 1. Quit (gentle + grace + notify)
        let quitStart = Date()
        let quitReport = await appLauncher.quit(bundleIDs: workspace.appsToQuit)
        diagnostics.log(.workspaceStep(.init(
            workspaceID: workspaceID, step: .quit,
            status: quitReport.survivors.isEmpty ? .ok : .failure,
            durationMs: Int(Date().timeIntervalSince(quitStart) * 1000),
            appCount: workspace.appsToQuit.count,
            survivorCount: quitReport.survivors.count
        )))
        if !quitReport.survivors.isEmpty {
            let names = quitReport.survivors.compactMap { $0.localizedName }.joined(separator: "、")
            notifier.notify(
                title: String(localized: "workspace.quit.partial.title"),
                body: String(format: String(localized: "workspace.quit.partial.body"), names)
            )
        }

        if let desktop = workspace.assignedDesktop {
            let switched = await desktopSwitcher?.switchToDesktop(desktop) ?? false
            if !switched {
                NSLog("[Floew] WorkspaceActivator.activate: failed to switch to Desktop \(desktop)")
            }
        }

        // 2. Launch (parallel)
        let launchIDs = uniqueAppIDs(workspace.pinnedApps + workspace.appsToLaunch)
        let launchStart = Date()
        await appLauncher.launch(bundleIDs: launchIDs)
        diagnostics.log(.workspaceStep(.init(
            workspaceID: workspaceID, step: .launch, status: .ok,
            durationMs: Int(Date().timeIntervalSince(launchStart) * 1000),
            appCount: launchIDs.count
        )))

        // 3. Settle — only when we actually launched something that may still
        // be registering its first windows. Skipping the 1.5s delay on empty
        // lists (typical for default seeded Workspaces) keeps menu-click
        // feedback near-instant.
        if !launchIDs.isEmpty {
            try? await Task.sleep(for: .milliseconds(1500))
            diagnostics.log(.workspaceStep(.init(
                workspaceID: workspaceID, step: .settle, status: .ok,
                durationMs: 1500, appCount: launchIDs.count
            )))
        } else {
            diagnostics.log(.workspaceStep(.init(
                workspaceID: workspaceID, step: .settle, status: .skipped,
                durationMs: 0
            )))
        }

        // 4. Restore saved window positions first. The configured layout is a
        // fallback only when the preset has no snapshots or nothing matched.
        let applyStart = Date()
        var restoredAny = false
        if workspace.rememberWindowPositions,
           !workspace.savedWindowPositions.isEmpty,
           let recorder = windowPositionRecorder,
           let animator = windowAnimator {
            restoredAny = !recorder.restoreWindows(
                snapshots: workspace.savedWindowPositions,
                bundleIDs: launchIDs,
                animationConfig: animationConfig(),
                animator: animator
            ).isEmpty
            // Cold-launching Electron/browser apps can register their first
            // AX window slightly after the initial 1.5s settle window. Retry
            // once before falling back to the preset's configured layout.
            if !restoredAny, !launchIDs.isEmpty {
                try? await Task.sleep(for: .milliseconds(1500))
                restoredAny = !recorder.restoreWindows(
                    snapshots: workspace.savedWindowPositions,
                    bundleIDs: launchIDs,
                    animationConfig: animationConfig(),
                    animator: animator
                ).isEmpty
            }
        }
        let layoutApplied: Bool
        let layoutStatus: WorkspaceStepPayload.Status
        if restoredAny {
            layoutApplied = true
            layoutStatus = .ok
        } else if isLayoutPaused() {
            // Window layouts are paused by the user: still activate the preset's
            // apps/Focus cleanly without forcing a tiling layout or error banner.
            layoutApplied = true
            layoutStatus = .skipped
        } else {
            layoutApplied = await applyConfiguredLayout(for: workspace)
            layoutStatus = layoutApplied ? .ok : .failure
        }
        diagnostics.log(.workspaceStep(.init(
            workspaceID: workspaceID, step: .applyLayout,
            status: layoutStatus,
            durationMs: Int(Date().timeIntervalSince(applyStart) * 1000)
        )))

        // 5. Focus On
        focusController.run(focusMode: workspace.focusMode, activating: true)
        diagnostics.log(.workspaceStep(.init(
            workspaceID: workspaceID, step: .focusOn,
            status: workspace.focusMode == nil ? .skipped : .ok,
            durationMs: 0
        )))

        guard layoutApplied else { return }

        // 6. Persist active state
        try? workspaceStore.setActive(workspaceID)
        diagnostics.log(.workspaceStep(.init(
            workspaceID: workspaceID, step: .setActive, status: .ok, durationMs: 0
        )))

        // 7. Activation banner
        notifier.notify(
            title: String(localized: "workspace.activated.title"),
            body: String(format: String(localized: "workspace.activated.body"), workspace.name)
        )
        diagnostics.log(.workspaceStep(.init(
            workspaceID: workspaceID, step: .banner, status: .ok, durationMs: 0
        )))
    }

    /// Applies the preset's configured layout(s). When `displayLayouts` is
    /// non-empty, iterates connected screens and applies the per-display
    /// layout (falling back to `layoutID` for screens without an explicit
    /// assignment). Otherwise uses the legacy single-display path (applies to
    /// the screen under the mouse).
    private func applyConfiguredLayout(for workspace: Workspace) async -> Bool {
        if workspace.displayLayouts.isEmpty {
            guard layoutStore.layouts.contains(where: { $0.id == workspace.layoutID }) else {
                notifier.notify(
                    title: String(localized: "workspace.missing_layout.title"),
                    body: String(format: String(localized: "workspace.missing_layout.body"), workspace.name)
                )
                return false
            }
            let applied = await applyLayout(workspace.layoutID, nil)
            if !applied {
                notifier.notify(
                    title: String(localized: "workspace.apply_failed.title"),
                    body: String(format: String(localized: "workspace.apply_failed.body"), workspace.name)
                )
            }
            return applied
        }

        var anyApplied = false
        for screen in NSScreen.screens {
            let targetID = workspace.resolvedLayoutID(forDisplay: screen.localizedName)
            guard layoutStore.layouts.contains(where: { $0.id == targetID }) else { continue }
            let ok = await applyLayout(targetID, screen)
            anyApplied = anyApplied || ok
        }
        if !anyApplied {
            notifier.notify(
                title: String(localized: "workspace.apply_failed.title"),
                body: String(format: String(localized: "workspace.apply_failed.body"), workspace.name)
            )
        }
        return anyApplied
    }

    private func uniqueAppIDs(_ bundleIDs: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for id in bundleIDs where !seen.contains(id) {
            seen.insert(id)
            result.append(id)
        }
        return result
    }
}
