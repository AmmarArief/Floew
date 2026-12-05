import AppKit
import SwiftUI
import UniformTypeIdentifiers
import FloewCore

/// Settings → Advanced tab: backup export/import, permission reset, and data folder tools.
struct AdvancedTab: View {
    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @EnvironmentObject var workspaceVM: WorkspaceStoreViewModel
    @EnvironmentObject var settingsVM: SettingsStoreViewModel

    @State private var statusBanner: (message: String, isError: Bool)?
    @State private var showResetPermissionsConfirm = false
    @State private var showRestoreLayoutsConfirm = false

    var body: some View {
        SettingsScrollPage {
            if let status = statusBanner {
                SettingsCard(padding: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: status.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(status.isError ? .red : .green)
                        Text(status.message)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Button {
                            statusBanner = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // MARK: Backup
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading("Backup")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Take your setup to another Mac: export your Fast Launch presets, window layouts, and preferences to a JSON file and import them anytime.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 10) {
                            SettingsPillButton(title: "Export settings…", systemImage: "square.and.arrow.up") {
                                exportBackup()
                            }
                            SettingsPillButton(title: "Import settings…", systemImage: "square.and.arrow.down") {
                                importBackup()
                            }
                        }
                    }
                }
            }

            // MARK: Permissions
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading("Permissions")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Resets the macOS Accessibility entry granted to Floew. Useful after a local rebuild or to start fresh — the app stays installed.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        SettingsPillButton(
                            title: "Reset Accessibility permission",
                            systemImage: "hand.raised.slash"
                        ) {
                            showResetPermissionsConfirm = true
                        }
                    }
                }
            }

            // MARK: Data & Defaults
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading("Data & Defaults")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Inspect Floew's local JSON configuration files in Finder or restore any deleted default window layouts.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 10) {
                            SettingsPillButton(title: "Open data folder", systemImage: "folder") {
                                openDataFolder()
                            }
                            SettingsPillButton(
                                title: "Restore default layouts",
                                systemImage: "arrow.counterclockwise",
                                role: .destructive
                            ) {
                                showRestoreLayoutsConfirm = true
                            }
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            "Reset Accessibility permission?",
            isPresented: $showResetPermissionsConfirm
        ) {
            Button("Reset permission", role: .destructive) {
                resetAccessibilityPermission()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("macOS will clear Floew's Accessibility entry. Re-enable Floew in System Settings afterward.")
        }
        .confirmationDialog(
            "Restore missing default layouts?",
            isPresented: $showRestoreLayoutsConfirm
        ) {
            Button("Restore defaults") {
                restoreDefaultLayouts()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Any deleted built-in layouts will be added back. Your custom layouts and Fast Launch presets remain untouched.")
        }
    }

    // MARK: - Actions

    private func exportBackup() {
        let panel = NSSavePanel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "floew-backup-\(formatter.string(from: Date())).json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        let archive = BackupArchive(
            appVersion: version,
            layouts: layoutVM.layouts,
            workspaces: workspaceVM.workspaces,
            animation: settingsVM.animation,
            dragSwap: settingsVM.dragSwap,
            dockReserveAllDisplays: settingsVM.dockReserveAllDisplays,
            diagnosticsEnabled: settingsVM.diagnosticsEnabled
        )
        do {
            let data = try archive.encodedJSON()
            try data.write(to: url, options: .atomic)
            statusBanner = ("Exported \(archive.workspaces.count) presets and \(archive.layouts.count) layouts to \(url.lastPathComponent).", false)
        } catch {
            statusBanner = ("Export failed: \(error.localizedDescription)", true)
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            let archive = try BackupArchive.decode(from: data)
            try layoutVM.store.replaceAll(archive.layouts)
            try workspaceVM.store.replaceAll(archive.workspaces)
            try settingsVM.store.setAnimation(archive.animation)
            try settingsVM.store.setDragSwap(archive.dragSwap)
            try settingsVM.store.setDockReserveAllDisplays(archive.dockReserveAllDisplays)
            Task { await settingsVM.setDiagnosticsEnabled(archive.diagnosticsEnabled) }
            statusBanner = ("Imported \(archive.workspaces.count) presets and \(archive.layouts.count) layouts from \(url.lastPathComponent).", false)
        } catch {
            statusBanner = ("Import failed: \(error.localizedDescription)", true)
        }
    }

    private func resetAccessibilityPermission() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.ammar.Floew"
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = ["reset", "Accessibility", bundleID]
        do {
            try task.run()
            task.waitUntilExit()
            if task.terminationStatus == 0 {
                statusBanner = ("Accessibility permission reset for \(bundleID). Quit and reopen Floew to re-authorize.", false)
            } else {
                statusBanner = ("tccutil exited with status \(task.terminationStatus).", true)
            }
        } catch {
            statusBanner = ("Failed to reset permission: \(error.localizedDescription)", true)
        }
    }

    private func openDataFolder() {
        let supportDir = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent(AppDelegate.applicationSupportFolderName(), isDirectory: true)
        NSWorkspace.shared.open(supportDir)
    }

    private func restoreDefaultLayouts() {
        do {
            try layoutVM.store.restoreDefaultPresets()
            statusBanner = ("Default layouts restored.", false)
        } catch {
            statusBanner = ("Could not restore layouts: \(error.localizedDescription)", true)
        }
    }
}
