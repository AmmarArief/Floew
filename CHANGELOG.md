# Changelog

All notable changes to Floew are documented here.

## [1.0.0] - 2026-12-06

### Added
- Initial public release of **Floew**, a native Swift/SwiftUI macOS menu bar utility combining Fast Launch workspaces, tiling Window Layouts, and Keep Awake (originally based on MIT-licensed Setpiece).
- **Keep Awake**: native `IOPMAssertion` power assertions, interactive countdown dial (`15m`–`8h`, `∞`, `Until…`), optional closed-lid (`pmset`) mode with safe termination cleanup, low-battery auto-stop, automation triggers (external display, AC power, running apps), customizable menu bar icon & color (Cobalt Blue default), right-click toggle, and JSON backup support.
- **Settings → General**: live System Health pills, independent System / Light / Dark appearance for Floew windows, per-surface Translucent Glass toggles, Launch at Login (`SMAppService`), global Carbon quick shortcuts (`⌃⌥⌘F`, `⌃⌥⌘K`), and live **English / Bahasa Indonesia** switching.
- **Native macOS 26 Tahoe polish**: sidebar toggle, Back/Forward settings navigation history, capsule settings search, anchored `NSPopover` menu bar panel with native caret, and one-click *Reset & Reopen Floew* for stale Accessibility grants.
- **In-app release updater**: GitHub Releases checker with red menu bar update tint, *What's New* release notes modal, and live download progress.
- **Floew Sailboat Brand Kit**: custom vector sailboat-on-waves mark (`docs/brand/`), lit macOS AppIcon with balanced four-sided proportions, landscape `26×18pt` menu bar template mark, and universal `arm64 + x86_64` DMG packaging.
- Clean bundle identity (`com.ammar.Floew`), `floew://` URL scheme, `FloewCore` Swift package (505 unit tests), and isolated `~/Library/Application Support/Floew` data directory.
