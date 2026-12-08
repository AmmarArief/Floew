# Changelog

All notable changes to Floew are documented here.

## [1.4.0] - 2026-12-08

### Added
- **Project & Agent Radar**: Live monitoring of AI coding agents (`Claude`, `omp`, `Antigravity`, `Codex`, `Command Code`) and active builds (`xcodebuild`, `cargo`, `swift`, `npm`/`bun`), Git repository & worktree inspection (clean/modified status, branch, ahead/behind, quick open in Terminal/Editor/Finder/Remote), and safe Trash-based developer cache cleanup (`DerivedData`, `target`, `node_modules`, `.next`, `.build`). Includes Herdr pane integration (`Jump to Agent`), persistent multi-turn notification bells with hysteresis (`RadarBellTracker`), foreground sound+banner notifications with 1-click System Settings permission banner, and a green checkmark menu bar ready indicator that auto-opens Radar and clears on click.
- **Menu Bar Lyrics Bar**: Clean-room karaoke lyrics pill tucked beside the MacBook notch (or centered safely on external displays), **OFF by default** and toggled via **3-finger tap on the menu bar** (with middle-click fallback and popover toggle). Supports **Spotify**, **Apple Music**, and browser music (**YouTube Music**, **Spotify Web**, **SoundCloud**), synced lyrics from **LRCLIB** + **NetEase YRC** with SHA-256 offline disk caching, **JP/KR/ZH romanization**, **Cursor Spotlight** (default) and **Hide Entire Bar** click-through hover modes, `1.5pt` bottom progress hairline, instrumental **"Up next"** hints, 4 themes (`Album Glow`, `Frosted Glass`, `OLED Pitch`, `Minimal Clean`), live 4-side margin sliders (`Left`/`Right`/`Top`/`Bottom`), an **Interactive Live Preview Studio** in Settings → Lyrics Bar, and a compact Now Playing + `±0.2s` sync card in the Sound popover tab.

### Fixed & Hardened
- Normalized locale-formatted AppleScript playback timestamps (e.g. `85,76` in Indonesian locale) and added midpoint sampling + `0.6s` polling / `30fps` ticks with in-flight guards and `1.5s` `osascript` timeouts.
- Fixed mid-song instrumental break detection so slow ballad lines never cut early to *Up next* or revert to the previous lyric line.
- Moved `RadarProcessScanner.jumpToAgent` subprocess calls off `@MainActor`, switched `LyricsFetcher` to an ephemeral `URLSession` with a 2 MB response cap, and added accessibility labels to Lyrics popover controls.

## [1.3.0] - 2026-12-08

### Added
- **Sound Studio (Per-App Mixer & Device Routing)**: Native macOS 14.2+ CoreAudio Process Tap mixer (`AudioHardwareCreateProcessTap`) with per-app volume (`0%`–`200%` through a soft-knee tanh boost limiter), 1-tap Mute & Solo, `↺` 100% reset, live 16 Hz VU level meters, per-app output device routing with disconnect fallback, and interactive capsule dropdown pickers (`NSMenu`) for Master Output, System Sounds, and Microphone (macOS 14.0+). Filters regular user apps by default with a one-click **Show system (+N)** pill and toggle for background helpers/daemons.
- **Ports & Cloudflare Tunnels**: Inspect local listening TCP ports (`lsof`), search/filter ports, switch between Flat and grouped Tree View (`⌘T`), open localhost URLs in browser, spin up ephemeral Cloudflare Quick Tunnels (`*.trycloudflare.com`), or start/stop/copy Named Cloudflare Tunnels (`⌘K` Kill / Kill All with protected system-process safeguards).
- **Settings → Menu Bar Tab Customizer**: Live popover mini-preview, drag-to-reorder (`↑`/`↓`), and per-tab On/Off switches for `Fast Launch`, `Layouts`, `Keep Awake`, `Sound`, `Ports`, and `Controls` (defaulting to the top enabled tab while keeping Floew's signature sailboat mark locked in the menu bar), persisted across backups.
- **Expandable Launch Apps Drawer**: Replaced hidden row clipping in Fast Launch's running apps list with a clear **Show N more / Show less** pill.

### Changed
- **Menu Bar Carousel & Hover Polish**: Switched the popover tab strip to a compact icon-only sliding pill with floating hover badges, GPU-composited horizontal page transitions, and smooth per-tab height resizing (`NSAnimationContext`).

### Performance & Size
- **Smaller Universal Bundle (`11 MB → 10 MB` app, `5.9 MB → 4.8 MB` DMG)**: Excluded the redundant Icon Composer asset duplication from `Assets.car` (`2.1 MB → 1.1 MB`) while preserving full Retina AppIcon resolution ladders and Universal `arm64 + x86_64` binaries.
- **Lower Idle CPU, GPU, and RAM**: Suspended Keep Awake's 60 s battery poll timer when inactive (relying on `IOPSNotificationCreateRunLoopSource`), coalesced automatic `lsof`/`cloudflared` refreshes, removed continuous off-screen `repeatForever` ring animations, and moved app/icon lookups to size- and count-bounded `NSCache` instances.

### Fixed
- Allocated unique Carbon signatures per `HotkeyManager` instance so `Coordinator` layout chords and `AppDelegate` quick shortcuts no longer swallow each other.
- Made `SettingsStore` writes transactional so failed disk saves never mutate in-memory state silently.
- Cleared `EventLog` ring buffer entries when disabling diagnostics, hardened `KeepAwakeController.deinit` timer/observer cleanup, fixed CoreAudio `CFString` retention leaks, and added `os_unfair_lock_trylock` handling on the real-time audio render callback.

## [1.2.0] - 2026-12-07

### Added
- **Fast Launch Window Position Memory**: Fast Launch presets can now remember each app window's exact position, size, and display when you stop or switch away, then restore them right back where you left off when you launch the preset again (falling back to the preset's configured layout if no saved positions match).
- **Clear Launch / Restore & Save & Close action bar in the Menu Bar**: The selected Fast Launch preset now displays explicit color-coded action buttons — blue **Launch & Restore** / **Restore Windows** and red **Save & Close** (with saved-window status hint) — so saving positions and closing apps is unmistakable at a glance.
- **Zero-polling auto-snapshot**: Automatically captures updated window geometry on `NSWorkspace.didDeactivateApplicationNotification` for presets with window memory enabled (0% idle CPU overhead, ignoring tiny dialogs/sheets/minimized/fullscreen windows and suppressing sub-pixel AX jitter).
- **Settings → Fast Launch controls**: Toggle *Remember window positions*, inspect the saved window count pill, capture current positions on demand (*Capture now*), or clear saved snapshots (*Clear saved*), with full English / Bahasa Indonesia localization.
- **Smart Fast Launch shortcut toggle**: Pressing a preset's global shortcut once launches and restores its saved windows; pressing the same shortcut again while the preset is active and running snapshots window positions and gently closes its apps (with a confirmation notification).
- **Manual Window Layouts startup default in Controls**: Window Layouts now start **Paused (Off)** by default when Floew launches and never auto-enable on their own — only you turn them on or off, with a **Default when Floew opens (Paused / Active)** selector in the **Controls** tab (persisted in `GeneralConfig` and included in backups).
- **Automation & Backup support**: Added `floew://workspace/<name-or-uuid>/stop` and `floew://workspace/<name-or-uuid>/capture` URL routes, Apple Shortcuts **Save & Stop Floew Workspace** intent (`StopWorkspaceIntent`), and full JSON backup/restore round-trip preservation for saved window snapshots.

### Changed
- **Higher-contrast Cobalt Ocean AppIcon**: Inverted the macOS Dock icon to a rich cobalt-ocean gradient tile with a crisp pure-white sailboat and slightly bolder waves so Floew is immediately recognizable at Dock sizes from across the desk while preserving balanced margins.
- **Settings → Fast Launch section order**: Promoted **Window placement memory** directly above **Layout & Displays** with a fallback note so the primary feature sits above the fold.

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
