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
                "Sound Studio (macOS 14.2+): Per-app CoreAudio mixer with 0%–200% boost limiting, 1-tap Mute & Solo, live VU meters, per-app output routing, and a Show system & helpers toggle.",
                id: "Sound Studio (macOS 14.2+): Mixer audio per aplikasi dengan limiter boost 0%–200%, Mute & Solo satu klik, VU meter live, routing keluaran per aplikasi, serta tombol tampilkan proses sistem."
            ),
            lang.t(
                "Ports & Cloudflare Tunnels: Inspect listening ports, group by process, terminate servers safely, or launch Cloudflare Quick and Named Tunnels directly from Floew.",
                id: "Ports & Cloudflare Tunnels: Pantau port aktif, kelola proses per grup, matikan server dengan aman, atau jalankan Quick dan Named Tunnel Cloudflare langsung dari Floew."
            ),
            lang.t(
                "Settings → Menu bar customizer: Drag to reorder or toggle which tabs appear in the menu bar panel with a live popover preview.",
                id: "Pengaturan → Menu bar: Seret untuk mengurutkan atau menyalakan/mematikan tab di panel menu bar lengkap dengan pratinjau langsung."
            ),
            lang.t(
                "Expandable Launch Apps drawer with a clear Show more / Show less pill when presets have many apps.",
                id: "Daftar Launch Apps yang bisa diperluas dengan tombol Tampilkan lainnya agar jumlah aplikasi tidak tersembunyi."
            )
        ]
    }

    private var changedItems: [String] {
        [
            lang.t(
                "Compact icon-only popover tab strip with floating hover labels, GPU-composited sliding carousel, and smooth animated per-tab sizing.",
                id: "Bar tab popover ringkas berbasis ikon dengan label hover mengambang, transisi karusel mulus, dan animasi tinggi otomatis per tab."
            ),
            lang.t(
                "Interactive capsule NSMenu device pickers across Output, System sounds, and Microphone so switching audio hardware is unmistakable.",
                id: "Pemilih perangkat kapsul interaktif untuk Keluaran, Suara sistem, dan Mikrofon agar perpindahan perangkat audio terlihat jelas."
            ),
            lang.t(
                "Smaller ~4.8 MB universal DMG, zero idle power-poll wakeups when Keep Awake is off, and fixed cross-manager global hotkeys.",
                id: "Ukuran DMG universal lebih ramping (~4.8 MB), nol polling baterai saat Keep Awake mati, serta perbaikan pintasan global antar-manager."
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
                    "Floew v\(appVersion) expands Floew into a complete macOS command center — adding Sound Studio per-app audio mixing, Ports & Cloudflare Tunnels, customizable menu bar tabs, and major energy & bundle size optimizations.",
                    id: "Floew v\(appVersion) memperluas Floew menjadi pusat kendali macOS yang lengkap — menghadirkan mixer audio per aplikasi Sound Studio, Ports & Cloudflare Tunnels, kustomisasi tab menu bar, serta penghematan baterai dan ukuran aplikasi."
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
