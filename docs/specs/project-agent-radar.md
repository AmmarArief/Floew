# Spec: Project & Agent Radar (v1.4.0)

## Goal
Add a native **Project & Agent Radar** workspace inside Floew's menu bar popover and Settings window — giving vibe-coders a live cockpit for running AI coding agents, heavy builds, local Git repositories/worktrees, and reclaimable dev build caches, with zero idle battery drain.

## Core Capabilities
1. **Agents & Builds mode (`Agents`)**:
   - Auto-detect active AI coding agents (`omp`, `claude`, `agy`, `commandcode`, `codex`, `gemini`) and heavy builds (`cargo`, `rustc`, `swift-frontend`, `xcodebuild`, `vite`, `bun`) via `ps` + `lsof -d cwd`, enriched optionally with live `Herdr` (`hc ls --json`) tab names and `working`/`idle` status when Herdr is installed.
   - Display CPU %, RAM, matched project/worktree, **Notify when finished** bell toggle (macOS notification when a watched build finishes or an agent settles idle), and **1-click Jump** (switches directly to the Herdr tab or activates the editor/terminal).
2. **Git Projects Radar (`Projects`)**:
   - Scan configured root folders (default `~/Documents/Coding` + user-added roots) on tab open or manual refresh for Git repos: current branch, uncommitted dirty count, worktree count, last commit age, live search + *Dirty only* filter, and quick open in Terminal/Herdr, Editor, Finder, or GitHub remote.
3. **Dev Cache Cleaner (`Caches`)**:
   - Inspect reclaimable build caches (`DerivedData`, Rust `target/`, Swift `.build/`, `node_modules/`) sorted largest-first and move selected caches safely to **macOS Trash** (`FileManager.trashItem`).
4. **Settings → Radar**: Watch roots manager, default Terminal/Editor picker, optional Herdr integration toggle, watched process patterns, and backup round-trip via `SettingsStore` & `BackupArchive`.

## Production Patterns
- **Applied**: On-demand scan only (0% polling when closed; lightweight watcher timer runs only while ≥1 process bell is armed), subprocess timeouts & single-flight locks, Trash-only cache cleanup (never destructive `rm -rf`), strict non-shell quoted `Process` arguments.
- **Not needed**: Background file watchers (`FSEvents` across all repos), database, remote telemetry.
