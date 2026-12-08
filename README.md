<p align="center">
  <img src="docs/brand/floew-app-icon-squircle.png" width="128" height="128" alt="Floew App Icon" />
</p>

<h1 align="center">Floew</h1>

<p align="center">
  <strong>Effortless flow for macOS — Fast Launch workspaces, window layouts, Keep Awake, Sound Studio, Ports &amp; Tunnels, Project &amp; Agent Radar, and Menu Bar Lyrics Bar in one native app.</strong>
</p>

<p align="center">
  <a href="https://github.com/AmmarArief/Floew/releases/latest">
    <img src="https://img.shields.io/github/v/release/AmmarArief/Floew?style=for-the-badge&color=235FF0&label=Download" alt="Latest Release" />
  </a>
  <a href="https://github.com/AmmarArief/Floew/actions/workflows/ci.yml">
    <img src="https://img.shields.io/github/actions/workflow/status/AmmarArief/Floew/ci.yml?branch=main&style=for-the-badge&label=CI" alt="CI Status" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111827?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-Zero_Dependencies-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Pure Swift, Zero Dependencies" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-10B981?style=for-the-badge" alt="MIT License" />
  </a>
</p>

<p align="center">
  <a href="#install">Install</a> •
  <a href="#features">Features</a> •
  <a href="#screenshots">Screenshots</a> •
  <a href="#automation">Automation</a> •
  <a href="#build-from-source">Build from Source</a>
</p>

<br />

<p align="center">
  <img src="docs/screenshots/menubar-showcase.png" alt="Floew Menu Bar Popover — Fast Launch, Project &amp; Agent Radar, Sound Studio &amp; Lyrics, and Ports &amp; Tunnels" width="100%" />
</p>

<p align="center">
  <em>All-in-one macOS menu bar popover: Fast Launch Window Memory, Project &amp; Agent Radar, Sound Studio + Lyrics sync controls, and Ports &amp; Cloudflare Tunnels.</em>
</p>

<p align="center">
  <img src="docs/screenshots/lyrics-bar-showcase.png" alt="Floew Live Menu Bar Lyrics Bar beside the MacBook Notch" width="100%" />
</p>

<p align="center">
  <em>Live Menu Bar Lyrics Bar tucked beside the MacBook notch — toggled by 3-finger tap with click-through Cursor Spotlight.</em>
</p>

---

## Why Floew?

Most Mac setups end up juggling three separate menu bar utilities — one to launch app stacks, another to tile windows, and a third to keep the Mac awake during long builds or presentations.

**Floew** brings Fast Launch, Window Layouts, Keep Awake, a per-app Sound Studio mixer, Ports & Cloudflare Tunnels, Project & Agent Radar, and a Menu Bar Lyrics Bar together into a single, lightweight **Swift & SwiftUI** native app with **zero third-party dependencies**, built for Apple Silicon and Intel Macs running macOS 14 (Sonoma) or later.

---

## Features

### Fast Launch Workspaces
- **One-click app stacks** — Launch pinned apps, apply a window layout, and switch Focus modes with a single click or global hotkey (`⌥⌘1`, `⌥⌘2`, …).
- **Window Position Memory, Save & Close, and Smart Shortcut Toggle** — Click **Save & Close** on any running preset (or press its global shortcut a second time while active) to snapshot every app window's exact position, size, and display and gently close them; press the shortcut again or click **Launch & Restore** to bring every window right back where you left it.
- **Live running status** — See which apps in your preset are already running right from the menu bar popover.
- **Auto-triggers** — Automatically switch workspaces when connecting/disconnecting an external monitor, at scheduled times, or on calendar events.
- **Always ready** — Pausing automatic window layouts never interrupts Fast Launch presets or hotkeys.

### Window Layouts & Tiling
- **11 ready-to-use presets** — `Full`, `Halves`, `Thirds`, `Quads`, `Main + Side`, split hybrids, and more — each bindable to a global hotkey (`⌃⌘1`–`⌃⌘7`).
- **Visual layout builder** — Customize column/row split ratios or build tree-split layouts with live screen preview and instant auto-save.
- **Direct manipulation** — Drag windows to swap slots and resize shared seams right on screen.

### Keep Awake
- **Interactive countdown dial** — Toggle on demand for `15m`, `30m`, `1h`, `2h`, `4h`, `8h`, `∞`, or `Until…` a specific clock time using native macOS `IOPMAssertion` power assertions.
- **Smart automation** — Automatically keep awake while an external display is connected, on AC power, or while chosen apps are running.
- **Closed-lid & battery safety** — Optional clamshell mode (`pmset`) with safe cleanup, plus automatic low-battery cutoff (`10%`–`30%`).
- **Customizable menu bar indicator** — Choose your active glyph (`Floew`, `Coffee`, `Sun`, `Eye`, `Flame`), tint color (Cobalt Blue by default), optional remaining-time badge, and right-click quick toggle.

### Sound Studio (macOS 14.2+ Per-App Mixer & Audio Routing)
- **Virtual-driver-free CoreAudio Process Taps** — Control per-app volume (`0%`–`200%` with soft-knee boost limiting), Mute, Solo, `100%` reset, live VU level meters, and per-app output routing right from the menu bar or Settings.
- **Master, System Sounds & Microphone** — Quick interactive device switching and volume/mute controls for macOS 14+.
- **Focused mixer list** — Displays user apps by default with a one-click pill to toggle background/helper processes.

### Ports & Cloudflare Tunnels
- **Local TCP Port Inspector** — Search listening ports (`lsof`), group by process (`⌘T`), open in browser, or safely terminate dev servers with protected-process guards.
- **Cloudflare Quick & Named Tunnels** — Spin up ephemeral `trycloudflare.com` URLs or manage configured `cloudflared` tunnels directly in Floew.

### Project & Agent Radar
- **Live AI Agents & Builds** — Detects running AI coding sessions (`Claude`, `omp`, `Antigravity`, `Codex`, `Command Code`) and builds with optional **Herdr** integration to jump straight to the right pane.
- **Persistent Turn Bells & Menu Bar Ready Checkmark** — Arm any agent once to receive a single macOS banner + sound notification each time a turn finishes (with busy/idle hysteresis), plus a crisp green checkmark on Floew's menu bar icon that auto-opens Radar and clears on click.
- **Git Projects & Safe Cache Cleaner** — Scan your workspace roots for repos & worktrees (clean/modified state, branch, quick open in Terminal/Editor/Finder/Remote) and reclaim gigabytes by moving `DerivedData`, `target`, `node_modules`, and `.build` safely to Trash.

### Menu Bar Lyrics Bar
- **Default OFF, 3-Finger Tap to Toggle** — Stays completely out of your way until you tap 3 fingers on the menu bar (or toggle it from the Sound popover).
- **Click-Through Cursor Spotlight** — Always click-through (`ignoresMouseEvents = true`); hovering smoothly punches a transparent spotlight around your cursor (or hides the whole pill) so `File / Edit / View` menus stay effortlessly clickable.
- **Multi-Source Synced Karaoke & Live Studio** — Works with **Spotify**, **Apple Music**, and browser players (**YouTube Music**, **Spotify Web**, **SoundCloud**); pulls synced LRC/YRC lyrics from **LRCLIB** and **NetEase** with offline caching, JP/KR/ZH romanization, 4 themes, `1.5pt` progress hairline, 4-side live margin sliders (for dynamic notch utilities), and an **Interactive Live Preview Studio** in Settings → Lyrics Bar.

### Menu Bar Customizer & Native macOS Craft
- **Live Appearance & Translucent Glass** — Switch Floew between **System**, **Light**, and **Dark** independently of macOS, with separate translucent glass toggles for Settings windows and the menu bar popover.
- **Custom Tab Order & Visibility** — Reorder or toggle feature tabs (`Fast Launch`, `Layouts`, `Keep Awake`, `Sound`, `Ports`, `Controls`) in **Settings → Menu bar** with live preview while keeping Floew's signature sailboat mark in the menu bar.
- **Instant Bilingual UI** — Switch live between **English** and **Bahasa Indonesia** across every window and menu bar panel.
- **Global Quick Shortcuts** — Open the menu bar panel (`⌃⌥⌘F`) or toggle Keep Awake (`⌃⌥⌘K`) from anywhere via lightweight Carbon hotkeys.
- **Built-in Updater & Backups** — Red menu bar update indicator, in-app *What's New* release notes, Launch at Login (`SMAppService`), and full JSON backup/restore.

---

## Screenshots

### Settings — Project & Agent Radar
<p align="center">
  <img src="docs/screenshots/settings-radar.png" alt="Floew Settings — Project & Agent Radar with Herdr Integration" width="88%" />
</p>

### Settings — Menu Bar Lyrics Bar (Interactive Live Preview Studio)
<p align="center">
  <img src="docs/screenshots/settings-lyrics-bar.png" alt="Floew Settings — Menu Bar Lyrics Bar Live Preview Studio and 3-Finger Tap" width="88%" />
</p>

### Settings — Sound Studio (Per-App Mixer & Audio Routing)
<p align="center">
  <img src="docs/screenshots/settings-sound-studio.png" alt="Floew Settings — Sound Studio Per-App Mixer and Device Pickers" width="88%" />
</p>

### Settings — Ports & Cloudflare Tunnels
<p align="center">
  <img src="docs/screenshots/settings-ports-tunnels.png" alt="Floew Settings — Ports Inspector and Cloudflare Tunnels" width="88%" />
</p>

### Settings — Menu Bar Customizer & Live Preview
<p align="center">
  <img src="docs/screenshots/settings-menu-bar.png" alt="Floew Settings — Menu Bar Tab Ordering and Live Preview" width="88%" />
</p>

### Settings — Fast Launch & Window Position Memory
<p align="center">
  <img src="docs/screenshots/settings-fast-launch.png" alt="Floew Settings — Fast Launch, Window Placement Memory, and Fallback Layout" width="88%" />
</p>

### Settings — General, Appearance & Live Health
<p align="center">
  <img src="docs/screenshots/settings-general.png" alt="Floew Settings — General, Theme & Glass" width="88%" />
</p>

### Settings — Keep Awake & Smart Automation
<p align="center">
  <img src="docs/screenshots/settings-keep-awake.png" alt="Floew Settings — Keep Awake Dashboard" width="88%" />
</p>

### Settings — Visual Layout Builder
<p align="center">
  <img src="docs/screenshots/settings-layouts.png" alt="Floew Settings — Custom Layout Builder" width="88%" />
</p>

---

## Install

### Download Universal DMG (Recommended)
1. Grab the latest **`Floew-*.dmg`** from [GitHub Releases](https://github.com/AmmarArief/Floew/releases/latest) (Universal binary: Apple Silicon & Intel, macOS 14+).
2. Open the DMG and drag **Floew.app** into **Applications**.
3. Launch **Floew** and grant **Accessibility** permission when prompted (**System Settings → Privacy & Security → Accessibility**).

> **Note for ad-hoc signed releases:** If macOS Gatekeeper warns that the app is from an unidentified developer, run once in Terminal:
> ```bash
> xattr -cr /Applications/Floew.app
> ```
> See [docs/INSTALL.md](docs/INSTALL.md) for local build and Accessibility troubleshooting tips.

---

## Automation

Control Floew from scripts, LaunchBar, Raycast, Alfred, or **Apple Shortcuts** (`AppIntents`):

| URL Scheme | Action |
|---|---|
| `floew://workspace/<name-or-uuid>` | Launch a Fast Launch workspace by name or UUID |
| `floew://workspace/<name-or-uuid>/stop` | Snapshot window positions, enable memory, and gently quit the workspace's apps |
| `floew://workspace/<name-or-uuid>/capture` | Snapshot the workspace's current window positions without quitting apps |
| `floew://layout/<name-or-uuid>?screen=primary` | Apply a window layout on the primary or active display |
| `floew://free-mode/toggle` | Toggle paused window layouts (`on` / `off` / `toggle`) |

---

## Build from Source

**Requirements:** macOS 14+ and Xcode installed at `/Applications/Xcode.app`.

```bash
# Clone the repository
git clone https://github.com/AmmarArief/Floew.git
cd Floew

# Run the core unit test suite (705 tests)
swift test

# Build & run an isolated side-by-side testing app (dist/Floew-testing.app)
./scripts/build-testing.sh --run

# Build a universal Release app + DMG (dist/Floew.app & dist/Floew-1.4.0.dmg)
./scripts/build-dmg.sh 1.4.0

# Regenerate AppIcon, MenuBarIcon, FloewBrandMark, and Floew.icns from docs/brand/
python3 scripts/generate-icon.py
```

---

## Architecture

```text
Floew/
├── Sources/FloewCore/      # Framework-neutral Swift package (layouts, tiling engine,
│                           #   Keep Awake engine, stores, URL router, hotkey models)
├── Tests/FloewCoreTests/   # 705 SwiftPM unit tests covering core logic & persistence
├── FloewApp/               # Native SwiftUI + AppKit menu bar app, AX integration,
│                           #   AppIntents, Keep Awake controller, and Settings UI
├── docs/
│   ├── brand/              # Canonical SVG/PNG sailboat brand kit & AppIcon sources
│   ├── screenshots/        # Retina menu bar and Settings screenshots
│   └── specs/              # Feature specifications
└── scripts/                # Testing build, universal DMG packager, icon generator
```

---

## Contributing

Contributions, bug reports, and feature ideas are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) and verify `swift test` plus an unsigned Xcode build pass before opening a pull request.

## License

Released under the [MIT License](LICENSE) — Copyright © 2026 M. Ammar R. Arief.
