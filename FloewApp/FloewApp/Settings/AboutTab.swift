import AppKit
import SwiftUI

/// Settings → About tab (hero identity card, update status, and diagnostics).
struct AboutTab: View {
    var reopenWelcome: () -> Void
    var exportDiagnostics: () async -> Void
    var openWhatsNew: () -> Void

    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @EnvironmentObject var updateChecker: UpdateChecker

    @State private var exporting = false
    @State private var showDisableConfirm = false

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private static let repoURL = URL(string: "https://github.com/AmmarArief/Floew")!

    var body: some View {
        SettingsScrollPage {
            // MARK: Hero Identity Card
            SettingsCard(padding: 24) {
                VStack(spacing: 12) {
                    if let appIcon = NSApp.applicationIconImage {
                        Image(nsImage: appIcon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 68, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }

                    VStack(spacing: 4) {
                        Text("Floew")
                            .font(.system(size: 20, weight: .bold))
                        Text("Version \(appVersion)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }

                    Text("A utility hub for your Mac.\nFast Launch presets, window layouts, global shortcuts, and auto-triggers — right in the menu bar.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                        .padding(.top, 2)

                    HStack(spacing: 10) {
                        SettingsPillButton(title: "Review welcome") {
                            reopenWelcome()
                        }
                        SettingsPillButton(title: "What's new") {
                            openWhatsNew()
                        }
                        Button {
                            NSWorkspace.shared.open(Self.repoURL)
                        } label: {
                            Text("View on GitHub")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Color(red: 0.35, green: 0.66, blue: 1.0))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)

                    Text("© 2026 M. Ammar R. Arief · MIT License (Based on Setpiece)")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
            }

            // MARK: Updates Card
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading("Updates")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            if let available = updateChecker.availableVersion {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(SettingsTheme.accentBlue)
                                Text("Floew v\(available) is available.")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                if let url = updateChecker.releasePageURL {
                                    SettingsPillButton(title: "Open Release") {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.green)
                                Text("You're on the latest version.")
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                            }
                        }

                        HStack(spacing: 10) {
                            SettingsPillButton(
                                title: updateChecker.isChecking ? "Checking…" : "Check now",
                                isDisabled: updateChecker.isChecking
                            ) {
                                updateChecker.forceCheck()
                            }
                            if updateChecker.isChecking {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }

                        if let lastChecked = updateChecker.lastCheckedAt {
                            Text("Last checked: \(formattedCheckDate(lastChecked))")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            // MARK: Diagnostics Card
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading("Diagnostics")

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsToggleRow(
                            title: "Local diagnostic log",
                            subtitle: "Records anonymized layout and trigger events locally so you can attach a sanitized zip to bug reports. Zero telemetry leaves your Mac automatically.",
                            isOn: Binding(
                                get: { settingsVM.diagnosticsEnabled },
                                set: { newValue in
                                    if newValue {
                                        Task { await settingsVM.setDiagnosticsEnabled(true) }
                                    } else {
                                        showDisableConfirm = true
                                    }
                                }
                            )
                        )

                        SettingsDivider()

                        HStack {
                            SettingsPillButton(
                                title: exporting ? "Exporting…" : "Export diagnostics…",
                                systemImage: "square.and.arrow.up",
                                isDisabled: exporting || !settingsVM.diagnosticsEnabled
                            ) {
                                guard !exporting else { return }
                                exporting = true
                                Task {
                                    await exportDiagnostics()
                                    exporting = false
                                }
                            }
                            Spacer()
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            "Disable diagnostic logging?",
            isPresented: $showDisableConfirm
        ) {
            Button("Disable and clear logs", role: .destructive) {
                Task { await settingsVM.setDiagnosticsEnabled(false) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Existing local diagnostic logs will be deleted.")
        }
    }

    private func formattedCheckDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yy, HH.mm"
        return f.string(from: date)
    }
}
