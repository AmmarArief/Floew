import SwiftUI

/// Settings → What's New tab with structured release notes.
struct WhatsNewTab: View {
    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private let addedItems: [String] = [
        "Fast Launch presets with customizable SF Symbol icons, Star/Pin sorting to keep favorites at the top, and an inline Launch Apps drawer showing live running indicators.",
        "Explicit Run button on every preset card so clicking a card inspects its apps safely without unexpectedly launching or rearranging windows.",
        "Portable JSON backup export and import in Settings → Advanced so you can move your presets, layouts, and preferences between Macs.",
        "Direct tab deep-links from the menu bar popover straight into Fast Launch, Layouts, and Interaction settings."
    ]

    private let changedItems: [String] = [
        "Rebranded the macOS utility hub to Floew with a fresh geometric icon, dedicated floew:// URL scheme, and isolated application support directory.",
        "Redesigned the menu bar popover into a compact, tabbed dark-glass control hub covering Fast Launch, Layouts, Auto-Triggers, and Controls.",
        "Rebuilt Settings with a searchable grouped sidebar, full-width horizontal preset switcher, card-based Interaction controls, and inline Keyboard Shortcut recorders."
    ]

    var body: some View {
        SettingsScrollPage {
            VStack(alignment: .leading, spacing: 4) {
                Text("What's new in this version")
                    .font(.system(size: 19, weight: .bold))
                Text("v\(appVersion) · 2026-12-06")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionEyebrow("SUMMARY")
                Text("Floew v\(appVersion) brings together one-click Fast Launch app presets, snap & custom tree-split window layouts, global keyboard shortcuts, and automatic monitor/schedule/calendar triggers in a fast, zero-dependency native Swift macOS menu bar utility.")
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionEyebrow("ADDED")
                ForEach(addedItems, id: \.self) { item in
                    releaseNoteRow(icon: "plus.circle.fill", text: item)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionEyebrow("CHANGED")
                ForEach(changedItems, id: \.self) { item in
                    releaseNoteRow(icon: "slider.horizontal.3", text: item)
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
