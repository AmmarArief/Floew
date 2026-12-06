import AppKit
import SwiftUI
import FloewCore

/// Settings → About tab (hero identity card, update status, and diagnostics).
struct AboutTab: View {
    var reopenWelcome: () -> Void
    var exportDiagnostics: () async -> Void
    var openWhatsNew: () -> Void

    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @EnvironmentObject var updateChecker: UpdateChecker

    @State private var exporting = false
    @State private var showDisableConfirm = false

    private var lang: AppLanguage { settingsVM.language }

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
                        Text("\(lang.t("Version", id: "Versi")) \(appVersion)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }

                    Text(lang.t(
                        "A utility hub for your Mac.\nFast Launch presets, window layouts, global shortcuts, and quick controls — right in the menu bar.",
                        id: "Hub utilitas untuk Mac kamu.\nPreset Fast Launch, tata letak jendela, pintasan global, dan kontrol cepat — langsung dari menu bar."
                    ))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                        .padding(.top, 2)

                    HStack(spacing: 10) {
                        SettingsPillButton(title: lang.t("Review welcome", id: "Lihat sambutan")) {
                            reopenWelcome()
                        }
                        SettingsPillButton(title: lang.t("What's new", id: "Yang baru")) {
                            openWhatsNew()
                        }
                        Button {
                            NSWorkspace.shared.open(Self.repoURL)
                        } label: {
                            Text(lang.t("View on GitHub", id: "Lihat di GitHub"))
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
                SettingsSectionHeading(lang.t("Updates", id: "Pembaruan"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            if let available = updateChecker.availableVersion {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(SettingsTheme.accentBlue)
                                Text(lang.t("Floew v\(available) is available.", id: "Floew v\(available) tersedia."))
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                if let url = updateChecker.releasePageURL {
                                    SettingsPillButton(title: lang.t("Open Release", id: "Buka Rilis")) {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.green)
                                Text(lang.t("You're on the latest version.", id: "Kamu memakai versi terbaru."))
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                            }
                        }

                        HStack(spacing: 10) {
                            SettingsPillButton(
                                title: updateChecker.isChecking
                                    ? lang.t("Checking…", id: "Memeriksa…")
                                    : lang.t("Check now", id: "Periksa sekarang"),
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
                            Text("\(lang.t("Last checked:", id: "Terakhir diperiksa:")) \(formattedCheckDate(lastChecked))")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }

            // MARK: Diagnostics Card
            VStack(alignment: .leading, spacing: 10) {
                SettingsSectionHeading(lang.t("Diagnostics", id: "Diagnostik"))

                SettingsCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsToggleRow(
                            title: lang.t("Local diagnostic log", id: "Log diagnostik lokal"),
                            subtitle: lang.t(
                                "Records anonymized layout and trigger events locally so you can attach a sanitized zip to bug reports. Zero telemetry leaves your Mac automatically.",
                                id: "Mencatat aktivitas layout dan trigger secara anonim di lokal agar bisa dilampirkan saat lapor bug. Tidak ada data yang dikirim otomatis."
                            ),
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
                                title: exporting
                                    ? lang.t("Exporting…", id: "Mengekspor…")
                                    : lang.t("Export diagnostics…", id: "Ekspor diagnostik…"),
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
            lang.t("Disable diagnostic logging?", id: "Matikan log diagnostik?"),
            isPresented: $showDisableConfirm
        ) {
            Button(lang.t("Disable and clear logs", id: "Matikan dan hapus log"), role: .destructive) {
                Task { await settingsVM.setDiagnosticsEnabled(false) }
            }
            Button(lang.t("Cancel", id: "Batal"), role: .cancel) {}
        } message: {
            Text(lang.t(
                "Existing local diagnostic logs will be deleted.",
                id: "Log diagnostik lokal yang ada akan dihapus."
            ))
        }
    }

    private func formattedCheckDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "dd/MM/yy, HH.mm"
        return f.string(from: date)
    }
}
