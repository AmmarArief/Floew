# Floew Lyrics Bar — Feature Spec

## Goal
Add an all-in-one, clean-room macOS menu bar karaoke lyrics overlay to Floew so users no longer need a separate lyrics app.

## Core Behavior
- **Default OFF**: Never hijacks the menu bar automatically until summoned.
- **Trigger**: 3-finger tap on the menu bar (trackpad multitouch + middle-click fallback), plus optional global hotkey (`⌃⌥L`) and 1-click toggle in Floew's menu bar popover.
- **Clean Pill**: No logo/artwork icon box inside the pill. Optional minimal visualizer (`Bars / Wave / Dots / Off`), glowing word/line karaoke sweep, subtle right track title with smooth edge-fade, optional `1.5pt` bottom progress hairline, and `••• Up next:` hint during instrumental breaks (>4s).
- **Hover Click-Through**: Window always sets `ignoresMouseEvents = true`. Default mode **Cursor Spotlight** smoothly punches a radial transparent cutout around the pointer so underlying app menus (`File / Edit / View`) remain visible and clickable; optional **Hide Entire Bar** fades the whole pill out on hover.
- **Multi-Monitor**: Anchors to `NSScreen.auxiliaryTopLeftArea` on notched MacBooks and a safe centered top zone on non-notch displays, following the display where the 3-finger tap occurs.
- **Sources & Lyrics**: Spotify, Apple Music, and opt-in browser music (YouTube Music, Spotify Web, SoundCloud in Chrome/Arc/Brave/Safari). Synced lyrics fetched from LRCLIB + NetEase YRC fallback with local disk cache and JP/KR/ZH romanization.
- **Controls & Settings**: Compact Now Playing + Lyrics Bar toggle + Prev/Play-Pause/Next + `-0.2s/+0.2s` timing offset inside Floew's popover; dedicated **Lyrics Bar** Settings tab with an **Interactive Live Preview Studio** (Dark/Light/Wallpaper switcher, live mouse-tracked Cursor Spotlight test, theme presets, sliders, and cache management).
