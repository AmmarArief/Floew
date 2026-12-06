# Keep Awake Specification

Clean-room MIT implementation of on-demand and rule-driven macOS sleep prevention for Floew.

## Capabilities
- **Manual Sessions**: Start/stop with presets (`15m`, `30m`, `1h`, `2h`, `4h`, `8h`, `Indefinite`), custom `Until HH:mm` clock target, and live `+15m` / `+1h` session extension.
- **Sleep Assertions**: Native IOKit `IOPMAssertionCreateWithName` supporting both screen-on (`PreventUserIdleDisplaySleep`) and display-sleep-allowed (`PreventUserIdleSystemSleep`), always released on stop or app exit.
- **Closed-Lid Mode**: Optional `pmset -a disablesleep 1` (with explicit admin authorization prompt) that reliably restores `disablesleep 0` on disable or termination.
- **Smart Automation**: Auto-activate when an external display is connected, AC power is connected, or selected apps are running; optional pause/resume while the Mac is locked; optional low-battery auto-stop cutoff.
- **Extra Controls**: Start on launch with default duration, right-click menu bar icon to toggle, show remaining countdown beside the menu bar icon, subtle pointer nudge (`1m`/`3m`/`5m`), customizable active icon style and accent tint.
- **UI**: Distinctive Floew-native interactive circular countdown dial & live sensor strip in a new `Awake` popover tab and a dedicated `Keep Awake` Settings tab, fully localized in English (default) and Bahasa Indonesia.
