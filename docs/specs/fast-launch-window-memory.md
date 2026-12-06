# Spec: Fast Launch Window Position Memory (v1.2.0)

## Goal
Let a Fast Launch preset remember the exact window position, size, and display of its apps when they are stopped or closed, and restore them back to those exact positions when launched again.

## Behavior
1. **Per-preset setting (`Workspace.rememberWindowPositions`)**:
   - Stored on `Workspace` alongside `savedWindowPositions: [WindowPlacementSnapshot]` (backward-compatible JSON decoding; default `false` for existing presets, automatically enabled when user toggles it on or uses **Stop & Save**).
   - Each snapshot stores `bundleID`, `windowIndex`, `displayName`, normalized frame `(x, y, width, height)` in `0.0...1.0` relative to that screen's visible tiling frame, and `capturedAt`.
2. **Capture paths (0% idle CPU polling)**:
   - **Auto-snapshot on deactivation**: when `rememberWindowPositions == true`, `WindowPositionRecorder` observes `NSWorkspace.didDeactivateApplicationNotification` and updates the saved frames for the deactivated app if it belongs to any remembering workspace.
   - **Explicit Stop & Save (`stopAndSaveWorkspace(id:)`)**: clicking **Stop** on a running preset card in the Menu Bar Popover snapshots all currently open windows of that preset's apps across connected displays, persists them (and sets `rememberWindowPositions = true`), then gently quits those apps via `AppLauncher.quit`.
   - **Manual Capture / Clear in Settings**: **Capture now** snapshots open windows immediately; **Clear saved** resets `savedWindowPositions`.
3. **Restore on Fast Launch (`WorkspaceActivator.activate`)**:
   - When `rememberWindowPositions == true` and `savedWindowPositions` is non-empty: launches preset apps, waits for windows to settle, restores every matched app window onto its saved display (falling back to active screen if disconnected) using `WindowPlacementSnapshot.resolvedFrame(in:)` + `WindowAnimator`/`AXWindow`.
   - Apps without a saved snapshot fall back gracefully to the preset's configured layout.
4. **Known macOS limitation**: Position, size, and connected display are restored precisely; Mission Control Spaces cannot be assigned directly by public macOS APIs (existing `assignedDesktop` behavior stays unchanged).
