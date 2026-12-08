import SwiftUI
import FloewCore

/// Settings → What's New tab with structured release notes.
struct WhatsNewTab: View {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel

    private var lang: AppLanguage { settingsVM.language }

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private var addedItems: [String] {
        [
            lang.t(
                "Project & Agent Radar: Monitor live AI coding agents (Claude, omp, Antigravity, Codex, Command Code) and builds, inspect Git repositories & worktrees, and safely trash developer caches (DerivedData, target, node_modules).",
                id: "Project & Agent Radar: Pantau AI coding agent (Claude, omp, Antigravity, Codex, Command Code) & build secara live, cek status Git & worktree, serta bersihkan cache developer dengan aman ke Trash."
            ),
            lang.t(
                "Persistent Agent Bells & Menu Bar Ready Checkmark: Arm any agent once to get 1x macOS sound/banner notifications per finished turn plus a green checkmark on Floew's menu bar icon that auto-opens Radar and clears on click.",
                id: "Lonceng Agent Persisten & Centang Hijau Menu Bar: Nyalakan lonceng sekali untuk notifikasi 1x per turn selesai lengkap dengan centang hijau di menu bar Floew yang otomatis membuka Radar & hilang saat diklik."
            ),
            lang.t(
                "Menu Bar Lyrics Bar: Clean-room synced karaoke lyrics tucked beside the MacBook notch (default OFF, toggled by 3-finger tap on the menu bar), supporting Spotify, Apple Music, and browser players with LRCLIB/NetEase, offline caching, and JP/KR/ZH romanization.",
                id: "Menu Bar Lyrics Bar: Lirik karaoke sinkron di samping notch MacBook (default mati, nyala/mati dengan tap 3 jari di menu bar), mendukung Spotify, Apple Music, dan browser dengan LRCLIB/NetEase, cache offline, serta romanisasi JP/KR/ZH."
            ),
            lang.t(
                "Interactive Live Preview Studio & 4-Side Bar Margins: Test Cursor Spotlight click-through live in Settings → Lyrics Bar, customize 4 themes, 1.5pt progress hairline, and fine-tune Left/Right/Top/Bottom margins for dynamic notch apps.",
                id: "Interactive Live Preview Studio & Margin 4 Sisi: Uji Cursor Spotlight secara live di Pengaturan → Lyrics Bar, pilih 4 tema, garis progres 1.5pt, dan atur margin Kiri/Kanan/Atas/Bawah secara presisi."
            )
        ]
    }

    private var changedItems: [String] {
        [
            lang.t(
                "Now Playing & Lyric Sync Card inside the Sound menu bar popover with Play/Pause/Skip, 1-click Lyrics Bar toggle, and ±0.2s sync offset nudges.",
                id: "Kartu kontrol Now Playing & sinkronisasi lirik di dalam popover Sound dengan tombol Putar/Jeda/Lanjut, toggle Lyrics Bar 1-klik, dan geser offset ±0.2s."
            ),
            lang.t(
                "Hysteresis-backed RadarBellTracker eliminates idle CPU notification spam and respects authoritative Herdr idle states.",
                id: "RadarBellTracker berbasis hysteresis menghilangkan spam notifikasi saat agent idle dan menghormati status idle Herdr."
            ),
            lang.t(
                "Hardened subprocess timeouts, non-blocking agent jump, ephemeral lyric HTTP sessions, and 0% idle CPU footprint when Radar bells & Lyrics Bar are off.",
                id: "Timeout proses lebih aman, loncat ke agent tanpa freeze UI, sesi HTTP lirik ephemeral, dan 0% beban CPU idle saat fitur tidak aktif."
            )
        ]
    }

    var body: some View {
        SettingsScrollPage {
            VStack(alignment: .leading, spacing: 4) {
                Text(lang.t("What's new in this version", id: "Yang baru di versi ini"))
                    .font(.system(size: 19, weight: .bold))
                Text("v\(appVersion) · 2026-12-08")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionEyebrow(lang.t("SUMMARY", id: "RINGKASAN"))
                Text(lang.t(
                    "Floew v\(appVersion) adds two flagship developer & daily-flow companions — Project & Agent Radar for live AI agent/build monitoring, Git repos, and safe cache cleanup, plus a clean-room Menu Bar Lyrics Bar with Cursor Spotlight and 3-finger tap toggle.",
                    id: "Floew v\(appVersion) menghadirkan dua fitur unggulan baru — Project & Agent Radar untuk memantau AI agent/build, repo Git, dan pembersihan cache aman, serta Menu Bar Lyrics Bar dengan Cursor Spotlight dan toggle tap 3 jari."
                ))
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionEyebrow(lang.t("ADDED", id: "DITAMBAHKAN"))
                ForEach(addedItems, id: \.self) { item in
                    releaseNoteRow(icon: "plus.circle.fill", text: item)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionEyebrow(lang.t("CHANGED", id: "DIPERBARUI"))
                ForEach(changedItems, id: \.self) { item in
                    releaseNoteRow(icon: "switch.2", text: item)
                }
            }
        }
    }

    private func sectionEyebrow(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }

    private func releaseNoteRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 0.30, green: 0.60, blue: 1.0))
                .frame(width: 18, height: 18)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary.opacity(0.9))
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
