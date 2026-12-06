import AppKit
import SwiftUI
import FloewCore

/// Native "What's New" update modal window shown when the user clicks the top
/// blue update banner in the menu bar popover (or Update in Settings → About).
struct UpdateReleaseView: View {
    @ObservedObject var updateChecker: UpdateChecker
    @ObservedObject var updateInstaller: UpdateInstaller
    @ObservedObject var settingsVM: SettingsStoreViewModel
    let onCancel: () -> Void
    let onInstall: () -> Void

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)
    private static let brightBlue = Color(red: 0.30, green: 0.62, blue: 1.0)

    private var lang: AppLanguage { settingsVM.language }

    private var versionText: String {
        updateChecker.availableVersion ?? "1.0.0"
    }

    private var parsedNotes: ParsedReleaseNotes {
        ReleaseNotesParser.parse(markdown: updateChecker.releaseNotes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // MARK: Header
            Text(lang.t("What's New", id: "Yang Baru"))
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.3)
                .padding(.horizontal, 24)
                .padding(.top, 38)
                .padding(.bottom, 16)

            // MARK: Scrollable Release Notes
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("v\(versionText)")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Self.brightBlue)

                    if parsedNotes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            sectionHeading(lang.t("SUMMARY", id: "RINGKASAN"))
                            Text(lang.t(
                                "Floew v\(versionText) is ready to download and install. View full details on GitHub Releases or update directly below.",
                                id: "Floew v\(versionText) siap diunduh dan dipasang. Lihat detail lengkapnya di GitHub Releases atau perbarui langsung di bawah."
                            ))
                                .font(.system(size: 13))
                                .foregroundStyle(.primary.opacity(0.88))
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        if let summary = parsedNotes.summary, !summary.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                sectionHeading(lang.t("SUMMARY", id: "RINGKASAN"))
                                Text(summary)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.primary.opacity(0.88))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        ForEach(parsedNotes.sections) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                sectionHeading(localizedSectionTitle(section))
                                ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                                    bulletRow(icon: iconName(for: section.kind), text: item)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if updateInstaller.isInstalling, let status = updateInstaller.statusMessage {
                Divider()
                    .opacity(0.3)
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(status)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
            }

            Divider()
                .opacity(0.35)

            // MARK: Footer Bar
            HStack(spacing: 12) {
                Toggle(isOn: $updateChecker.skipWhatsNewBeforeUpdate) {
                    Text(lang.t(
                        "Don't show what's new before updating",
                        id: "Jangan tampilkan lagi sebelum update"
                    ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .toggleStyle(.checkbox)

                Spacer(minLength: 8)

                UpdateSecondaryButton(title: lang.t("Cancel", id: "Batal")) {
                    onCancel()
                }
                .disabled(updateInstaller.isInstalling)

                UpdatePrimaryButton(
                    title: updateInstaller.isInstalling
                        ? lang.t("Updating…", id: "Memperbarui…")
                        : lang.t("Download and install", id: "Unduh dan pasang"),
                    isDisabled: updateInstaller.isInstalling
                ) {
                    onInstall()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color.primary.opacity(0.03))
        }
        .frame(width: 520, height: 520)
    }

    private func sectionHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }

    private func localizedSectionTitle(_ section: ParsedReleaseNotes.Section) -> String {
        switch section.kind {
        case .added:   return lang.t("ADDED", id: "DITAMBAHKAN")
        case .changed: return lang.t("CHANGED", id: "DIPERBARUI")
        case .fixed:   return lang.t("FIXED", id: "DIPERBAIKI")
        case .other:   return section.title
        }
    }

    private func iconName(for kind: ParsedReleaseNotes.Section.Kind) -> String {
        switch kind {
        case .added:   return "plus.circle.fill"
        case .changed: return "arrow.triangle.2.circlepath.circle.fill"
        case .fixed:   return "checkmark.circle.fill"
        case .other:   return "plus.circle.fill"
        }
    }

    private func bulletRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Self.brightBlue)
                .frame(width: 18, height: 18)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary.opacity(0.92))
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct UpdateSecondaryButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.9))
                .padding(.horizontal, 14)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovering ? Color.primary.opacity(0.14) : Color.primary.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct UpdatePrimaryButton: View {
    let title: String
    var isDisabled: Bool = false
    let action: () -> Void
    @State private var hovering = false

    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 15)
                .frame(height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovering && !isDisabled ? Self.accentBlue.opacity(0.9) : Self.accentBlue)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.55 : 1.0)
        .onHover { hovering = $0 }
    }
}
