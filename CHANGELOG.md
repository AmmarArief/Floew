# Changelog

All notable changes to Floew are documented here.

## [1.1.5] - 2026-12-06

### Added
- Clicking Floew in the Dock or reopening it from Spotlight while running in the menu bar now opens the menu bar popover automatically (`applicationShouldHandleReopen`).

## [1.1.4] - 2026-12-06

### Fixed
- Automatically reset stale macOS Accessibility TCC entries after ad-hoc self-updates (`tccutil reset Accessibility`) before relaunching, preventing the confusing "switch already ON in System Settings but Check again fails" state (Developer ID builds remain untouched).
- Automatically expand the one-click **Reset & Reopen Floew** troubleshooting card in the Accessibility window whenever **Check again** still detects missing permission.

## [1.1.3] - 2026-12-06

### Fixed
- Kept the GitHub Releases `ETag` strictly in memory instead of persisting it in `UserDefaults`, fixing a bug where quitting and relaunching an older version received `304 Not Modified` and left the red update indicator and popover banner hidden until clicking *Check now*.

## [1.1.2] - 2026-12-06

### Changed
- Matched the menu bar popover's **Update available** banner, update progress bar, and Settings update status tint to the red menu bar update indicator (`#E63B35` / `#F5453B`).

## [1.1.1] - 2026-12-06

### Added
- **Responsive automatic update checks (Vorssaint pattern + ETag)**: checks 5 seconds after launch, hourly in the background (with 5-minute power tolerance, removing the old 24-hour block), and automatically when waking from sleep, reactivating the app, or opening the menu bar popover if the last check is ≥ 15 minutes old — using GitHub `ETag` (`If-None-Match`) so unchanged checks cost zero API rate limit.
- **One-time macOS update notification**: posts a native macOS notification once per newly discovered release (EN / ID localized).
- **Verified one-click self-update for community ad-hoc builds**: verifies GitHub Releases HTTPS host, exact file size, GitHub's official `SHA-256` asset digest, `hdiutil verify`, and matching `CFBundleIdentifier` (while still enforcing strict Apple Developer `TeamIdentifier` checks on Developer ID signed builds), plus pre-flight checks for read-only / App Translocation paths and human-readable error alerts.

## [1.1.0] - 2026-12-06

### Performance & Size
- **74% smaller app bundle (`33 MB → 8.4 MB`) & 38% smaller DMG (`9.4 MB → 5.8 MB`)**: disabled `ENABLE_DEBUG_DYLIB` and `ENABLE_PREVIEWS` in Release builds (removing the 31 MB `Floew.debug.dylib` and `__preview.dylib`), enabled `-Osize` + whole-module optimization + ThinLTO + symbol stripping + space-optimized Asset Catalog, and losslessly LZW-compressed `dmg/background.tiff` (`786 KB → 24 KB`).
- **Significantly lower idle RAM & GPU usage**: release SwiftUI `NSHostingController` view trees and translucent `NSVisualEffectView` Metal backing layers whenever the menu bar popover, Settings, Welcome, or What's New windows close.
- **Near-zero idle CPU wake-ups**: replaced Keep Awake's unconditional 10 s power poll with event-driven `IOPSNotificationCreateRunLoopSource` notifications + adaptive 60 s battery polling with tolerance, cached rendered status bar icons and diffed status presentations, lazy-initialized `EKEventStore`, and gated time/calendar trigger timers to run only when workspaces actually configure those triggers.

### Fixed
- Guarded `AXValue` CF type IDs before casting in `AXWindow` and `AXWindowEnumerator` to prevent crashes with non-conforming third-party apps.
- Prevented duplicate workspace IDs in `WorkspaceStore.applyFutureSeeds` when a workspace with the same ID already exists (with regression unit test).
- Cleared all Swift 6 concurrency and actor-isolation warnings across `FloewCore` and `FloewApp` (0 warnings on a clean build) and added defensive `deinit` cleanup for `IOPSNotificationCreateRunLoopSource`.
- Extracted `LayoutEditorView` preview subviews to prevent Swift type-checker timeouts in CI.

### Cleanup
- Removed unused dead helpers (`AppLanguage.shortCode`, `AXWindow.axElement`, `AnimatedOutcomePayload.completedNormally`, `ScreenResolver.screenForWindow`, `HotkeyModifiers.cmdShift`) and redundant `.gitkeep` placeholder files.

## [1.0.0] - 2026-12-06

### Added
- Initial public release of **Floew**, a native Swift/SwiftUI macOS menu bar utility combining Fast Launch workspaces, tiling Window Layouts, and Keep Awake.
- **Keep Awake**: native `IOPMAssertion` power assertions, interactive countdown dial (`15m`–`8h`, `∞`, `Until…`), optional closed-lid (`pmset`) mode with safe termination cleanup, low-battery auto-stop, automation triggers (external display, AC power, running apps), customizable menu bar icon & color (Cobalt Blue default), right-click toggle, and JSON backup support.
- **Settings → General**: live System Health pills, independent System / Light / Dark appearance for Floew windows, per-surface Translucent Glass toggles, Launch at Login (`SMAppService`), global Carbon quick shortcuts (`⌃⌥⌘F`, `⌃⌥⌘K`), and live **English / Bahasa Indonesia** switching.
- **Native macOS 26 Tahoe polish**: sidebar toggle, Back/Forward settings navigation history, capsule settings search, anchored `NSPopover` menu bar panel with native caret, and one-click *Reset & Reopen Floew* for stale Accessibility grants.
- **In-app release updater**: GitHub Releases checker with red menu bar update tint, *What's New* release notes modal, and live download progress.
- **Floew Sailboat Brand Kit**: custom vector sailboat-on-waves mark (`docs/brand/`), lit macOS AppIcon with balanced four-sided proportions, landscape `26×18pt` menu bar template mark, and universal `arm64 + x86_64` DMG packaging.
- Clean bundle identity (`com.ammar.Floew`), `floew://` URL scheme, `FloewCore` Swift package (505 unit tests), and isolated `~/Library/Application Support/Floew` data directory.
