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
    private struct WindowCandidate {
        let window: AXWindow
        let displayName: String
        let frame: CGRect
    }

    private let workspaceStore: WorkspaceStore
    private let settingsStore: SettingsStore
    private let log = Logger(subsystem: "com.ammar.Floew.app", category: "window-memory")
    private var deactivationCancellable: AnyCancellable?

    /// Ref-counted pause depth suppressing automatic snapshots while a Workspace
    /// activation or Stop & Save is in flight, so transient half-opened windows
    /// never overwrite saved frames even when operations overlap.
    private var pauseDepth: Int = 0
    var isPaused: Bool { pauseDepth > 0 }

    func beginPause() {
        pauseDepth += 1
    }

    func endPause() {
        pauseDepth = max(0, pauseDepth - 1)
    }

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
        pauseDepth = 0
    }

    // MARK: - Capture

    /// Enumerates every visible window for `bundleIDs` across all connected
    /// screens. Tiny helper/dialog/popover windows and minimized/fullscreen
    /// windows are rejected, then snapshots are sorted deterministically and
    /// capped per app.
    func captureWindows(for bundleIDs: [String]) -> [WindowPlacementSnapshot] {
        let wanted = Set(bundleIDs)
        guard !wanted.isEmpty else { return [] }

        var seenWindowIDs: Set<CGWindowID> = []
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

                let frame = window.frame
                // Deactivation fires with alert sheets and save panels on
                // screen; never let those replace the app's real windows.
                guard WindowPlacementRules.isCapturable(
                    windowFrame: frame,
                    isMinimized: window.isMinimized,
                    isFullscreen: window.isFullscreen
                ) else { continue }

                guard let snapshot = WindowPlacementSnapshot.normalized(
                    bundleID: bundleID,
                    windowIndex: 0,
                    displayName: screen.localizedName,
                    windowFrame: frame,
                    visibleFrame: visibleFrame
                ) else { continue }
                snapshots.append(snapshot)
            }
        }
        return WindowPlacementRules.canonicalized(snapshots)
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

        var windowsByBundle: [String: [WindowCandidate]] = [:]
        var seenWindowIDs: Set<CGWindowID> = []
        for screen in NSScreen.screens {
            guard let windows = try? AXWindowEnumerator.listVisibleWindows(on: screen) else { continue }
            for window in windows where seenWindowIDs.insert(window.id).inserted {
                guard let bundleID = window.bundleID, wanted.contains(bundleID) else { continue }
                let frame = window.frame
                guard WindowPlacementRules.isCapturable(
                    windowFrame: frame,
                    isMinimized: window.isMinimized,
                    isFullscreen: window.isFullscreen
                ) else { continue }
                windowsByBundle[bundleID, default: []].append(WindowCandidate(
                    window: window,
                    displayName: screen.localizedName,
                    frame: frame
                ))
            }
        }
        // Match the canonical capture order so `windowIndex` pairs the same
        // way it did when the snapshot was written.
        for bundleID in Array(windowsByBundle.keys) {
            windowsByBundle[bundleID]?.sort { lhs, rhs in
                if lhs.displayName != rhs.displayName { return lhs.displayName < rhs.displayName }
                if lhs.frame.minX != rhs.frame.minX { return lhs.frame.minX < rhs.frame.minX }
                if lhs.frame.minY != rhs.frame.minY { return lhs.frame.minY < rhs.frame.minY }
                if lhs.frame.width != rhs.frame.width { return lhs.frame.width < rhs.frame.width }
                return lhs.frame.height < rhs.frame.height
            }
        }

        var matched: [(bundleID: String, window: any WindowRef, placement: Placement)] = []

        for snapshot in candidates {
            guard let appWindows = windowsByBundle[snapshot.bundleID],
                  snapshot.windowIndex < appWindows.count else { continue }
            let window = appWindows[snapshot.windowIndex].window
            let targetScreen = screen(named: snapshot.displayName)
            let visibleFrame = TilingFrame.forScreen(
                targetScreen,
                reserveDockOnAllDisplays: settingsStore.dockReserveAllDisplays
            )
            matched.append((
                bundleID: snapshot.bundleID,
                window: window,
                placement: Placement(
                    windowID: window.id,
                    targetFrame: snapshot.resolvedFrame(in: visibleFrame)
                )
            ))
        }

        guard !matched.isEmpty else { return [] }

        if animationConfig.enabled {
            animator.animate(
                windows: matched.map(\.window),
                placements: matched.map(\.placement),
                config: animationConfig
            )
            return Set(matched.map(\.bundleID))
        } else {
            var restoredBundleIDs: Set<String> = []
            for entry in matched {
                do {
                    try entry.window.setFrame(entry.placement.targetFrame)
                    restoredBundleIDs.insert(entry.bundleID)
                } catch {
                    log.warning("restoreWindows: setFrame failed for \(entry.bundleID, privacy: .public): \(String(describing: error), privacy: .public)")
                }
            }
            return restoredBundleIDs
        }
    }

    private func screen(named displayName: String?) -> NSScreen {
        if let displayName {
            if let match = NSScreen.screens.first(where: { $0.localizedName == displayName }) {
                return match
            }
            log.info("restoreWindows: display '\(displayName, privacy: .public)' not connected, falling back to active screen")
        }
        return ScreenResolver.activeScreen()
    }

    // MARK: - Change detection

    /// Normalized tolerance (~2-4 pt on typical displays) so sub-pixel AX frame
    /// jitter does not trigger spurious disk writes on app switches.
    private static let geometryTolerance: Double = 0.002

    private static func hasSameGeometry(
        _ lhs: [WindowPlacementSnapshot],
        _ rhs: [WindowPlacementSnapshot]
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).allSatisfy { old, new in
            old.bundleID == new.bundleID
                && old.windowIndex == new.windowIndex
                && old.displayName == new.displayName
                && abs(old.x - new.x) < geometryTolerance
                && abs(old.y - new.y) < geometryTolerance
                && abs(old.width - new.width) < geometryTolerance
                && abs(old.height - new.height) < geometryTolerance
        }
    }
}
