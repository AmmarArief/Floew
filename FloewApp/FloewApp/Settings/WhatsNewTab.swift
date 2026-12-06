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
                "Fast Launch presets with customizable SF Symbol icons, Star/Pin sorting to keep favorites at the top, and an inline Launch Apps drawer showing live running indicators.",
                id: "Preset Fast Launch dengan pilihan ikon SF Symbol, sematan Bintang agar favorit di paling atas, dan daftar aplikasi dengan indikator status aktif."
            ),
            lang.t(
                "Live English and Bahasa Indonesia language switcher in both Quick Controls and Settings (English by default).",
                id: "Pengalih bahasa Inggris dan Bahasa Indonesia secara langsung di Kontrol Cepat dan Pengaturan (default Inggris)."
            ),
            lang.t(
                "Instant auto-save across Fast Launch and Layouts editors — no manual Save buttons needed.",
                id: "Simpan otomatis di editor Fast Launch dan Layout — tidak perlu menekan tombol Save manual."
            ),
            lang.t(
                "Portable JSON backup export and import in Settings → Advanced so you can move your setup between Macs.",
                id: "Ekspor dan impor cadangan JSON di Pengaturan → Lanjutan untuk memindahkan konfigurasi ke Mac lain."
            )
        ]
    }

    private var changedItems: [String] {
        [
            lang.t(
                "Anchored menu bar popover centered directly beneath Floew's icon with native top caret and 3 clear tabs: Launch, Layouts, and Controls.",
                id: "Popover menu bar tepat di tengah bawah ikon Floew dengan panah caret native dan 3 tab ringkas: Launch, Layout, dan Kontrol."
            ),
            lang.t(
                "Rebuilt Settings with a searchable grouped sidebar, full-width horizontal preset switcher, card-based Interaction controls, and inline Keyboard Shortcut recorders.",
                id: "Pengaturan diperbarui dengan sidebar yang bisa dicari, pemilih preset horizontal, kontrol Interaksi berbasis kartu, dan perekam pintasan keyboard langsung."
            ),
            lang.t(
                "Redesigned Welcome screen with native translucent macOS 26 chrome and a menu bar spotlight preview.",
                id: "Layar sambutan baru dengan tampilan transparan macOS 26 dan pratinjau sorotan menu bar."
            )
        ]
    }

    var body: some View {
        SettingsScrollPage {
            VStack(alignment: .leading, spacing: 4) {
                Text(lang.t("What's new in this version", id: "Yang baru di versi ini"))
                    .font(.system(size: 19, weight: .bold))
                Text("v\(appVersion) · 2026-12-06")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionEyebrow(lang.t("SUMMARY", id: "RINGKASAN"))
                Text(lang.t(
                    "Floew v\(appVersion) brings together one-click Fast Launch app presets, snap & custom tree-split window layouts, global keyboard shortcuts, and quick controls in a fast native Swift macOS menu bar utility.",
                    id: "Floew v\(appVersion) menggabungkan preset Fast Launch satu klik, tata letak jendela bawaan maupun custom, pintasan keyboard global, dan kontrol cepat dalam aplikasi menu bar Swift native untuk macOS."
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
