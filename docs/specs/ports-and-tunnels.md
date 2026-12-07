# Spec: Ports & Cloudflare Tunnels (v1.3.0)

## Goal
Add a native **Ports & Tunnels** workspace inside Floew's menu bar popover and Settings window — inspired by PortKiller's fast local port inspection & termination, extended with first-class **Local / Cloudflare Tunnels** switching — styled 100% in Floew's native macOS design system.

## Core Capabilities
1. **Local Ports mode**: On-demand scan (`/usr/sbin/lsof -iTCP -sTCP:LISTEN -P -n -F pcnTu`, 0% idle polling) with live search (`port`, `process`, `PID`), active count pill, Flat & **Tree View** (`⌘T`, grouped by process+PID), per-port **Open in Browser**, 1-click **Expose via Cloudflare Tunnel**, and **Kill** (`SIGTERM` → bounded grace → `SIGKILL`), plus bottom **Refresh (`⌘R`)**, **Tree View (`⌘T`)**, and protected **Kill All (`⌘K`)** with confirmation.
2. **Cloudflare Tunnels mode**: Auto-detect `cloudflared`, launch & stop **Quick Tunnels** (`cloudflared tunnel --url <scheme>://localhost:<port> --no-autoupdate`) with live `https://*.trycloudflare.com` URL capture, 1-click Copy/Open/Stop, plus list & run/stop **Named Tunnels** from the user's authenticated Cloudflare account (`cloudflared tunnel list --output json`).
3. **Settings → Ports & Tunnels**: Live `cloudflared` status health strip, hide-system-processes toggle, Kill All confirmation toggle, protected process list, default tunnel origin scheme (`http`/`https`), custom `cloudflared` path, persisted in `SettingsStore` and `BackupArchive`.

## Production Patterns
- **Applied**: Subprocess timeouts (5s `lsof`, 10s tunnel list, 20s quick-tunnel URL), single-flight scan/start locks, graceful `SIGTERM` → `SIGKILL` escalation, protected PID/process guard (never kills Floew or macOS core daemons in Kill All), deterministic `cleanupOnTerminate()` stopping all Floew-spawned `cloudflared` children, backward-compatible `SettingsStore`/`BackupArchive` decoding.
- **Not needed**: CQRS, event sourcing, external DB, microservices (local desktop utility inspecting OS sockets and local CLI).
