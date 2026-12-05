# FastLaunch

A fast, native macOS menu bar workspace launcher and tiling window manager. Built with Swift and SwiftUI, zero third-party dependencies, macOS 14 (Sonoma) or later.

## Features

- **One-click Workspaces**: Launch pinned apps, switch desktops, apply window layouts, and trigger Focus modes in one action.
- **Snap & Tiling Layouts**: Built-in layouts plus a visual tree-split custom layout builder.
- **Global Hotkeys**: Trigger layouts or workspaces from anywhere on macOS.
- **Auto-Triggers**: Automatically switch workspaces on external monitor connect/disconnect, scheduled times, or calendar events.
- **Drag-to-Swap & Seam Resize**: Rearrange tiled windows directly on screen.
- **Automation Surface**: Control FastLaunch via `fastlaunch://` URL schemes and Apple Shortcuts (AppIntents):
  - `fastlaunch://workspace/<name-or-uuid>`
  - `fastlaunch://layout/<name-or-uuid>?screen=primary`
  - `fastlaunch://free-mode/toggle` (`on`, `off`)

## Development & Build

Requirements: macOS 14+ and Xcode installed at `/Applications/Xcode.app`.

```bash
# Run core unit tests
swift test

# Build a side-by-side debug testing app (dist/FastLaunch-testing.app)
./scripts/build-testing.sh --run

# Build a universal Release app + DMG (dist/FastLaunch.app & dist/FastLaunch-1.0.0.dmg)
./scripts/build-dmg.sh 1.0.0

# Regenerate AppIcon, volume icon, DMG backdrop, and SVG brand masters
python3 scripts/generate-icon.py
```

## Architecture

- `Sources/FastLaunchCore/` — Framework-neutral Swift package containing layout geometry, tiling engine, stores, URL router, diagnostics, and hotkey models.
- `Tests/FastLaunchCoreTests/` — Unit test suite for `FastLaunchCore`.
- `FastLaunchApp/` — Native macOS SwiftUI + AppKit menu bar app, Accessibility (AX) integration, AppIntents, and Settings UI.

## License & Attribution

Released under the [MIT License](LICENSE).
Based on [Setpiece](https://github.com/ChiFungHillmanChan/setpiece) (MIT License, Copyright © 2026 Hillman Chan).
