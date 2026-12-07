# Spec: Fast Launch Overflow Clarity, Menu Bar Customizer & Sound Studio (v1.3.0)

## Scope
1. **Fast Launch App List Clarity**: Replace the hidden 5-row scroll cut in `Launch Apps` with a clear expandable `+N more` / `Show less` pill (plus visible scroll cue when expanded) so counts like `6/6 running` never look truncated.
2. **Settings → Menu Bar**: Add a dedicated **Menu bar** Settings tab with a live Floew popover mini-preview, drag-to-reorder (and ↑/↓ buttons) + On/Off toggles for every popover tab (`Fast Launch`, `Layouts`, `Keep Awake`, `Sound`, `Ports`, `Controls`), while keeping Floew's signature sailboat mark locked in the menu bar. The first enabled tab becomes the default landing tab; persisted in `SettingsStore` and `BackupArchive`.
3. **Sound Studio (Per-App Volume Mixer)**: Native CoreAudio Process Tap mixer (`AudioHardwareCreateProcessTap`, macOS 14.2+, zero virtual driver) + interactive capsule `NSMenu` device pickers for Master Output, System Sounds, and Microphone gain/mute (macOS 14.0+):
   - **Live real-time VU level meter** per playing app (non-blocking audio render thread) with actively playing apps surfaced first, regular user apps shown by default (`AudioProcessClassifier`), and a one-click `Show system & helpers` toggle pill for background daemons/helpers.
   - **Per-app Volume (0%–200% with soft-knee boost limiter)**, **1-tap Mute**, **1-tap Solo** (focus one app instantly), **1-click 100% reset**, and **per-app Output Device routing** with disconnect fallback.
   - Available in both the Menu Bar **Sound** tab and **Settings → Sound**, 100% in Floew's visual language (EN/ID).

## Production Patterns
- **Applied**: Real-time-safe audio callback (atomic gain/mute/peak reads, zero heap allocation on CoreAudio render thread), soft-knee boost limiter (>100% protection), device-disconnect fallback listener, deterministic tap/aggregate-device cleanup on quit (`cleanupOnTerminate()`), explicit permission onboarding state (`NSAudioCaptureUsageDescription`), backward-compatible `SettingsStore` + `BackupArchive` migration.
- **Not needed**: Virtual HAL driver/kext, CQRS, event sourcing, external database.
