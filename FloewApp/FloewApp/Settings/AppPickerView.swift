import AppKit
import FloewCore
import SwiftUI
import UniformTypeIdentifiers

/// Bundle-ID list editor used twice in the Workspace editor (apps-to-launch and
/// apps-to-quit). Adds apps via either NSOpenPanel (primary) or Finder
/// drag-drop (`.fileURL` provider). Stored bundle IDs are deduped so the same
/// app cannot be added twice.
///
/// Icon and display name are resolved on-the-fly from `NSWorkspace`; if the
/// app is not installed, we show the raw bundle ID and no icon — the
/// Workspace is still valid and will simply no-op that bundle at activate
/// time.
struct AppPickerView: View {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @Binding var bundleIDs: [String]
    let label: LocalizedStringKey
    @State private var errorMessage: String?
    @State private var isDropTargeted = false

    private var lang: AppLanguage { settingsVM.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: 13, weight: .semibold))
                if !bundleIDs.isEmpty {
                    Text(lang.t(
                        bundleIDs.count == 1 ? "1 app" : "\(bundleIDs.count) apps",
                        id: "\(bundleIDs.count) aplikasi"
                    ))
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Spacer()
                Button {
                    addViaPanel()
                } label: {
                    Label(lang.t("Add App…", id: "Tambah Aplikasi…"), systemImage: "plus")
                }
                .controlSize(.small)
            }

            Group {
                if bundleIDs.isEmpty {
                    emptyState
                } else {
                    appList
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers: providers)
            }

            if let err = errorMessage {
                Text(err).font(.caption).foregroundStyle(.red)
            }
        }
    }

    /// Every selected app is always visible (no inner scroll), so the list
    /// never hides rows behind an invisible scroll region.
    private var appList: some View {
        VStack(spacing: 0) {
            ForEach(Array(bundleIDs.enumerated()), id: \.element) { index, id in
                if index > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.07))
                        .frame(height: 0.75)
                        .padding(.leading, 40)
                }
                HStack(spacing: 10) {
                    if let icon = appIcon(for: id) {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "app.dashed")
                            .font(.system(size: 15))
                            .frame(width: 20, height: 20)
                            .foregroundStyle(.secondary)
                    }
                    Text(appName(for: id) ?? id)
                        .font(.system(size: 12.5))
                        .lineLimit(1)
                    Spacer()
                    Button(action: { bundleIDs.removeAll { $0 == id } }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(lang.t("Remove", id: "Hapus"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(isDropTargeted ? 0.10 : 0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isDropTargeted ? SettingsTheme.accentBlue : Color.primary.opacity(0.08),
                    lineWidth: isDropTargeted ? 1.5 : 0.75
                )
        )
    }

    private var emptyState: some View {
        Button {
            addViaPanel()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "plus.app")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(lang.t("No apps yet", id: "Belum ada aplikasi"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(lang.t(
                    "Click to choose apps, or drag them here from Finder.",
                    id: "Klik untuk memilih aplikasi, atau seret dari Finder ke sini."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isDropTargeted ? SettingsTheme.accentBlue.opacity(0.10) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? SettingsTheme.accentBlue : Color.primary.opacity(0.16),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        )
    }

    // MARK: - Actions

    private func addViaPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application]
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            add(url: url)
        }
    }

    @discardableResult
    private func add(url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "app" else { return false }
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return false }
        if !bundleIDs.contains(id) {
            bundleIDs.append(id)
            return true
        }
        return false
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            handled = true
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url = url else { return }
                DispatchQueue.main.async {
                    _ = add(url: url)
                }
            }
        }
        return handled
    }

    // MARK: - NSWorkspace lookup

    private func appName(for bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return FileManager.default.displayName(atPath: url.path)
    }

    private func appIcon(for bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
