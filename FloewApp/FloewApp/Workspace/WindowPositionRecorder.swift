import AppKit
import Combine
import FloewCore
import protocol FloewCore.WindowRef
import os

/// Captures and restores window positions for Fast Launch workspaces that
/// opted into `rememberWindowPositions`.
///
/// **Zero polling.** Only `NSWorkspace.didDeactivateApplicationNotification`
/// drives automatic snapshots, so an idle Floew process costs no CPU for this
/// feature. Explicit captures (Stop & Save / Capture now) call
/// `captureWindows(for:)` directly.
@MainActor
final class WindowPositionRecorder {
    private let workspaceStore: WorkspaceStore
    private let settingsStore: SettingsStore
    private let log = Logger(subsystem: "com.ammar.Floew.app", category: "window-memory")
    private var deactivationCancellable: AnyCancellable?

    /// Suppresses automatic snapshots while a Workspace activation is launching
    /// or restoring apps, so transient half-opened windows never overwrite the
    /// user's saved frames. Explicit captures ignore this flag.
    var isPaused: Bool = false

    init(workspaceStore: WorkspaceStore, settingsStore: SettingsStore) {
        self.workspaceStore = workspaceStore
        self.settingsStore = settingsStore
    }

    deinit {
        deactivationCancellable?.cancel()
    }

    // MARK: - Lifecycle

    func start() {
        guard deactivationCancellable == nil else { return }
        deactivationCancellable = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didDeactivateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] notification in
                let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication)?.bundleIdentifier
                Task { @MainActor [weak self] in
                    guard let self, !self.isPaused, let bundleID else { return }
                    self.captureOnDeactivation(bundleID: bundleID)
                }
            }
    }

    func stop() {
        deactivationCancellable?.cancel()
        deactivationCancellable = nil
    }

    // MARK: - Capture

    /// Enumerates every visible window for `bundleIDs` across all connected
    /// screens and returns normalized snapshots in front-to-back order per app.
    func captureWindows(for bundleIDs: [String]) -> [WindowPlacementSnapshot] {
        let wanted = Set(bundleIDs)
        guard !wanted.isEmpty else { return [] }

        var seenWindowIDs: Set<CGWindowID> = []
        var windowCounts: [String: Int] = [:]
        var snapshots: [WindowPlacementSnapshot] = []

        for screen in NSScreen.screens {
            let windows: [AXWindow]
            do {
                windows = try AXWindowEnumerator.listVisibleWindows(on: screen)
            } catch {
                continue
            }
            let visibleFrame = TilingFrame.forScreen(
                screen,
                reserveDockOnAllDisplays: settingsStore.dockReserveAllDisplays
            )
            for window in windows {
                guard let bundleID = window.bundleID,
                      wanted.contains(bundleID),
                      seenWindowIDs.insert(window.id).inserted else { continue }

                let index = windowCounts[bundleID, default: 0]
                windowCounts[bundleID] = index + 1
                guard let snapshot = WindowPlacementSnapshot.normalized(
                    bundleID: bundleID,
                    windowIndex: index,
                    displayName: screen.localizedName,
                    windowFrame: window.frame,
                    visibleFrame: visibleFrame
                ) else { continue }
                snapshots.append(snapshot)
            }
        }
        return snapshots
    }

    private func captureOnDeactivation(bundleID: String) {
        let matching = workspaceStore.workspaces.filter { workspace in
            workspace.rememberWindowPositions
                && (workspace.pinnedApps.contains(bundleID) || workspace.appsToLaunch.contains(bundleID))
        }
        guard !matching.isEmpty else { return }

        let captured = captureWindows(for: [bundleID])
        guard !captured.isEmpty else { return }

        for var workspace in matching {
            let merged = WindowPlacementSnapshot.merging(
                existing: workspace.savedWindowPositions,
                updating: captured
            )
            // `capturedAt` always differs; skip the disk write unless the
            // geometry actually moved.
            guard !Self.hasSameGeometry(workspace.savedWindowPositions, merged) else { continue }
            workspace.savedWindowPositions = merged
            do {
                try workspaceStore.update(workspace)
            } catch {
                log.error("failed to persist window snapshots for \(bundleID, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: - Restore

    /// Restores matched windows onto their saved display. Returns the bundle
    /// IDs for which at least one window was restored.
    func restoreWindows(
        snapshots: [WindowPlacementSnapshot],
        bundleIDs: [String],
        animationConfig: AnimationConfig,
        animator: WindowAnimator
    ) -> Set<String> {
        let wanted = Set(bundleIDs)
        let candidates = snapshots.filter { wanted.contains($0.bundleID) }
        guard !candidates.isEmpty else { return [] }

        var windowsByBundle: [String: [AXWindow]] = [:]
        var seenWindowIDs: Set<CGWindowID> = []
        for screen in NSScreen.screens {
            guard let windows = try? AXWindowEnumerator.listVisibleWindows(on: screen) else { continue }
            for window in windows where seenWindowIDs.insert(window.id).inserted {
                guard let bundleID = window.bundleID, wanted.contains(bundleID) else { continue }
                windowsByBundle[bundleID, default: []].append(window)
            }
        }

        var windows: [any WindowRef] = []
        var placements: [Placement] = []
        var restoredBundleIDs: Set<String> = []

        for snapshot in candidates {
            guard let appWindows = windowsByBundle[snapshot.bundleID],
                  snapshot.windowIndex < appWindows.count else { continue }
            let window = appWindows[snapshot.windowIndex]
            let targetScreen = screen(named: snapshot.displayName)
            let visibleFrame = TilingFrame.forScreen(
                targetScreen,
                reserveDockOnAllDisplays: settingsStore.dockReserveAllDisplays
            )
            windows.append(window)
            placements.append(Placement(
                windowID: window.id,
                targetFrame: snapshot.resolvedFrame(in: visibleFrame)
            ))
            restoredBundleIDs.insert(snapshot.bundleID)
        }

        guard !placements.isEmpty else { return [] }

        if animationConfig.enabled {
            animator.animate(windows: windows, placements: placements, config: animationConfig)
        } else {
            for (window, placement) in zip(windows, placements) {
                try? window.setFrame(placement.targetFrame)
            }
        }
        return restoredBundleIDs
    }

    private func screen(named displayName: String?) -> NSScreen {
        if let displayName,
           let match = NSScreen.screens.first(where: { $0.localizedName == displayName }) {
            return match
        }
        return ScreenResolver.activeScreen()
    }

    // MARK: - Change detection

    private static func hasSameGeometry(
        _ lhs: [WindowPlacementSnapshot],
        _ rhs: [WindowPlacementSnapshot]
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { old, new in
            old.bundleID == new.bundleID
                && old.windowIndex == new.windowIndex
                && old.displayName == new.displayName
                && old.x == new.x
                && old.y == new.y
                && old.width == new.width
                && old.height == new.height
        }
    }
}
