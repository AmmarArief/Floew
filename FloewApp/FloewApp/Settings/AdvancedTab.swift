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

    private var lang: AppLanguage { settingsVM.language }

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
                SettingsSectionHeading(lang.t("Backup", id: "Cadangan"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(lang.t(
                            "Take your setup to another Mac: export your Fast Launch presets, window layouts, and preferences to a JSON file and import them anytime.",
                            id: "Pindahkan pengaturanmu ke Mac lain: ekspor preset Fast Launch, tata letak jendela, dan preferensi ke file JSON lalu impor kapan saja."
                        ))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 10) {
                            SettingsPillButton(title: lang.t("Export settings…", id: "Ekspor pengaturan…"), systemImage: "square.and.arrow.up") {
                                exportBackup()
                            }
                            SettingsPillButton(title: lang.t("Import settings…", id: "Impor pengaturan…"), systemImage: "square.and.arrow.down") {
                                importBackup()
                            }
                        }
                    }
                }
            }

            // MARK: Permissions
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Permissions", id: "Izin"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(lang.t(
                            "Resets the macOS Accessibility entry granted to Floew. Useful after a local rebuild or to start fresh — the app stays installed.",
                            id: "Mereset entri izin Aksesibilitas macOS untuk Floew. Berguna setelah build lokal baru atau saat ingin mulai ulang — aplikasi tetap terpasang."
                        ))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        SettingsPillButton(
                            title: lang.t("Reset Accessibility permission", id: "Reset izin Aksesibilitas"),
                            systemImage: "hand.raised.slash"
                        ) {
                            showResetPermissionsConfirm = true
                        }
                    }
                }
            }

            // MARK: Data & Defaults
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Data & Defaults", id: "Data & Bawaan"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(lang.t(
                            "Inspect Floew's local JSON configuration files in Finder or restore any deleted default window layouts.",
                            id: "Lihat file konfigurasi JSON lokal Floew di Finder atau pulihkan layout jendela bawaan yang terhapus."
                        ))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 10) {
                            SettingsPillButton(title: lang.t("Open data folder", id: "Buka folder data"), systemImage: "folder") {
                                openDataFolder()
                            }
                            SettingsPillButton(
                                title: lang.t("Restore default layouts", id: "Pulihkan layout bawaan"),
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
            lang.t("Reset Accessibility permission?", id: "Reset izin Aksesibilitas?"),
            isPresented: $showResetPermissionsConfirm
        ) {
            Button(lang.t("Reset permission", id: "Reset izin"), role: .destructive) {
                resetAccessibilityPermission()
            }
            Button(lang.t("Cancel", id: "Batal"), role: .cancel) {}
        } message: {
            Text(lang.t(
                "macOS will clear Floew's Accessibility entry. Re-enable Floew in System Settings afterward.",
                id: "macOS akan menghapus entri Aksesibilitas Floew. Aktifkan kembali Floew di Pengaturan Sistem setelahnya."
            ))
        }
        .confirmationDialog(
            lang.t("Restore missing default layouts?", id: "Pulihkan layout bawaan yang hilang?"),
            isPresented: $showRestoreLayoutsConfirm
        ) {
            Button(lang.t("Restore defaults", id: "Pulihkan bawaan")) {
                restoreDefaultLayouts()
            }
            Button(lang.t("Cancel", id: "Batal"), role: .cancel) {}
        } message: {
            Text(lang.t(
                "Any deleted built-in layouts will be added back. Your custom layouts and Fast Launch presets remain untouched.",
                id: "Layout bawaan yang terhapus akan ditambahkan kembali. Layout custom dan preset Fast Launch kamu tetap aman."
            ))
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
            diagnosticsEnabled: settingsVM.diagnosticsEnabled,
            language: settingsVM.language,
            keepAwake: settingsVM.keepAwake,
            general: settingsVM.general,
            ports: settingsVM.ports,
            menuBar: settingsVM.menuBar,
            sound: settingsVM.sound,
            radar: settingsVM.radar
        )
        do {
            let data = try archive.encodedJSON()
            try data.write(to: url, options: .atomic)
            statusBanner = (
                lang.t(
                    "Exported \(archive.workspaces.count) presets and \(archive.layouts.count) layouts to \(url.lastPathComponent).",
                    id: "Berhasil ekspor \(archive.workspaces.count) preset dan \(archive.layouts.count) layout ke \(url.lastPathComponent)."
                ),
                false
            )
        } catch {
            statusBanner = (lang.t("Export failed: \(error.localizedDescription)", id: "Ekspor gagal: \(error.localizedDescription)"), true)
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
            if let importedLang = archive.language {
                try settingsVM.store.setLanguage(importedLang)
            }
            if let importedKeepAwake = archive.keepAwake {
                try settingsVM.store.setKeepAwake(importedKeepAwake)
            }
            if let importedGeneral = archive.general {
                try settingsVM.store.setGeneral(importedGeneral)
            }
            if let importedPorts = archive.ports {
                try settingsVM.store.setPorts(importedPorts)
            }
            if let importedMenuBar = archive.menuBar {
                try settingsVM.store.setMenuBar(importedMenuBar)
            }
            if let importedSound = archive.sound {
                try settingsVM.store.setSound(importedSound)
            }
            if let importedRadar = archive.radar {
                try settingsVM.store.setRadar(importedRadar)
            }
            Task { await settingsVM.setDiagnosticsEnabled(archive.diagnosticsEnabled) }
            statusBanner = (
                lang.t(
                    "Imported \(archive.workspaces.count) presets and \(archive.layouts.count) layouts from \(url.lastPathComponent).",
                    id: "Berhasil impor \(archive.workspaces.count) preset dan \(archive.layouts.count) layout dari \(url.lastPathComponent)."
                ),
                false
            )
        } catch {
            statusBanner = (lang.t("Import failed: \(error.localizedDescription)", id: "Impor gagal: \(error.localizedDescription)"), true)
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
