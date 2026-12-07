import FloewCore
import Foundation
import SwiftUI

/// Settings → Ports & Tunnels tab: `cloudflared` health, local port filters,
/// protected process list, and Cloudflare tunnel defaults.
struct PortsSettingsTab<Controller: PortManaging>: View {
    @ObservedObject var controller: Controller
    @ObservedObject var settingsVM: SettingsStoreViewModel

    @State private var pathDraft = ""
    @State private var newProcessName = ""
    @FocusState private var pathFieldFocused: Bool

    private var lang: AppLanguage { settingsVM.language }

    private var config: PortsConfig { settingsVM.ports }

    private var status: CloudflaredStatus { controller.cloudflaredStatus }

    private func update(_ mutate: (inout PortsConfig) -> Void) {
        var next = settingsVM.ports
        mutate(&next)
        settingsVM.setPorts(next)
    }

    private func boolBinding(_ keyPath: WritableKeyPath<PortsConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { settingsVM.ports[keyPath: keyPath] },
            set: { newValue in update { $0[keyPath: keyPath] = newValue } }
        )
    }

    var body: some View {
        SettingsScrollPage {
            headerSection

            localPortsSection

            cloudflareSection
        }
        .task {
            await controller.refreshCloudflare()
        }
        .onAppear {
            pathDraft = settingsVM.ports.customCloudflaredPath ?? ""
        }
    }

    // MARK: - Header & Live Health Strip

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(lang.t("Ports & Tunnels", id: "Port & Tunnel"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text(
                    lang.t(
                        "Inspect and stop local dev servers, then expose any port to the internet with Cloudflare Tunnels.",
                        id: "Periksa dan hentikan server dev lokal, lalu ekspos port mana pun ke internet lewat Cloudflare Tunnel."
                    )
                )
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                statusChip(
                    symbol: status.isInstalled ? "checkmark.seal.fill" : "exclamationmark.triangle.fill",
                    text: cloudflaredChipText,
                    tint: status.isInstalled ? PortsUI.emerald : PortsUI.amber
                )

                statusChip(
                    symbol: status.isAuthenticated ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.questionmark",
                    text: status.isAuthenticated
                        ? lang.t("Authenticated", id: "Terautentikasi")
                        : lang.t("Not logged in", id: "Belum login"),
                    tint: status.isAuthenticated ? PortsUI.emerald : .secondary
                )

                statusChip(
                    symbol: "cloud.fill",
                    text: lang.t(
                        "\(controller.activeTunnelCount) active tunnels",
                        id: "\(controller.activeTunnelCount) tunnel aktif"
                    ),
                    tint: controller.activeTunnelCount > 0 ? PortsUI.emerald : .secondary
                )

                Spacer()

                SettingsPillButton(
                    title: lang.t("Refresh", id: "Muat ulang"),
                    systemImage: "arrow.clockwise",
                    isDisabled: controller.isRefreshingCloudflare
                ) {
                    Task { await controller.forceRefreshCloudflare() }
                }
            }

            if let errorMessage = controller.lastError {
                errorBanner(message: errorMessage)
            }
        }
    }

    private var cloudflaredChipText: String {
        guard status.isInstalled else {
            return lang.t("Not installed", id: "Belum terpasang")
        }
        if let version = status.version, !version.isEmpty {
            return "cloudflared \(version)"
        }
        return "cloudflared"
    }

    private func statusChip(symbol: String, text: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.primary.opacity(0.86))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(
            Capsule()
                .fill(tint == .secondary ? Color.primary.opacity(0.06) : tint.opacity(0.13))
        )
        .overlay(
            Capsule()
                .stroke(
                    tint == .secondary ? Color.primary.opacity(0.08) : tint.opacity(0.28),
                    lineWidth: 0.75
                )
        )
    }

    private func errorBanner(message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PortsUI.coral)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Button {
                controller.clearError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(lang.t("Dismiss", id: "Tutup"))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(PortsUI.coral.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(PortsUI.coral.opacity(0.28), lineWidth: 0.75)
        )
    }

    // MARK: - Local Ports

    private var localPortsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Local Ports", id: "Port Lokal"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    SettingsToggleRow(
                        title: lang.t(
                            "Hide macOS system processes",
                            id: "Sembunyikan proses sistem macOS"
                        ),
                        subtitle: lang.t(
                            "Keep the popover focused on your own dev servers by hiding system daemons and protected processes.",
                            id: "Fokuskan popover ke server dev milikmu dengan menyembunyikan daemon sistem dan proses terlindungi."
                        ),
                        isOn: boolBinding(\.hideSystemProcesses)
                    )

                    SettingsDivider()

                    SettingsToggleRow(
                        title: lang.t(
                            "Confirm before Kill All",
                            id: "Konfirmasi sebelum Hentikan Semua"
                        ),
                        subtitle: lang.t(
                            "Ask inline before stopping every unprotected process, so you never kill all dev servers by accident.",
                            id: "Tanya dulu sebelum menghentikan semua proses yang tidak dilindungi, agar server dev tidak terhenti tanpa sengaja."
                        ),
                        isOn: boolBinding(\.confirmKillAll)
                    )

                    SettingsDivider()

                    protectedProcessEditor
                }
            }
        }
    }

    private var protectedProcessEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lang.t("Protected processes", id: "Proses terlindungi"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(
                        lang.t(
                            "These processes are never stopped by Kill All and can be hidden from the port list.",
                            id: "Proses ini tidak pernah dihentikan oleh Hentikan Semua dan bisa disembunyikan dari daftar port."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                SettingsPillButton(
                    title: lang.t("Reset defaults", id: "Kembalikan bawaan"),
                    systemImage: "arrow.counterclockwise",
                    isDisabled: config.protectedProcessNames == PortsConfig.defaultProtectedProcesses
                ) {
                    update { $0.protectedProcessNames = PortsConfig.defaultProtectedProcesses }
                }
            }

            if config.protectedProcessNames.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "shield.slash")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                    Text(
                        lang.t(
                            "No protected processes. Kill All can stop any process.",
                            id: "Tidak ada proses terlindungi. Hentikan Semua bisa menghentikan proses apa pun."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 118), spacing: 6, alignment: .leading)],
                    alignment: .leading,
                    spacing: 6
                ) {
                    ForEach(config.protectedProcessNames, id: \.self) { name in
                        protectedProcessChip(name)
                    }
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField(
                        lang.t("Add process name…", id: "Tambah nama proses…"),
                        text: $newProcessName
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .onSubmit { addProcessName() }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(0.075))
                )
                .overlay(
                    Capsule()
                        .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
                )

                SettingsPillButton(
                    title: lang.t("Add", id: "Tambah"),
                    systemImage: "plus",
                    isDisabled: trimmedNewProcessName.isEmpty
                ) {
                    addProcessName()
                }
            }
        }
    }

    private var trimmedNewProcessName: String {
        newProcessName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func protectedProcessChip(_ name: String) -> some View {
        HStack(spacing: 4) {
            Text(name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 2)

            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    update { $0.protectedProcessNames.removeAll { $0 == name } }
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(lang.t("Remove \(name)", id: "Hapus \(name)"))
            .accessibilityLabel(lang.t("Remove \(name)", id: "Hapus \(name)"))
        }
        .padding(.leading, 8)
        .padding(.trailing, 5)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
        )
    }

    private func addProcessName() {
        let name = trimmedNewProcessName
        guard !name.isEmpty else { return }
        guard !config.protectedProcessNames.contains(name) else {
            newProcessName = ""
            return
        }
        withAnimation(.easeOut(duration: 0.14)) {
            update { $0.protectedProcessNames.append(name) }
            newProcessName = ""
        }
    }

    // MARK: - Cloudflare Tunnels

    private var cloudflareSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Cloudflare Tunnels", id: "Tunnel Cloudflare"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    originSchemeRow

                    SettingsDivider()

                    cloudflaredPathEditor
                }
            }
        }
    }

    private var originSchemeRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lang.t("Default origin protocol", id: "Protokol origin default"))
                    .font(.system(size: 13, weight: .medium))
                Text(
                    lang.t(
                        "Used when Floew starts a Quick Tunnel from the menu bar.",
                        id: "Dipakai saat Floew memulai Quick Tunnel dari menu bar."
                    )
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                ForEach(TunnelOriginScheme.allCases) { scheme in
                    SchemeOptionChip(
                        label: scheme.label,
                        isSelected: config.defaultTunnelScheme == scheme
                    ) {
                        withAnimation(.easeOut(duration: 0.14)) {
                            update { $0.defaultTunnelScheme = scheme }
                        }
                    }
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
        }
    }

    private var cloudflaredPathEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(lang.t("cloudflared binary", id: "Biner cloudflared"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)

            Text(
                lang.t(
                    "Leave empty to auto-detect Homebrew and PATH installs.",
                    id: "Biarkan kosong untuk mendeteksi otomatis instalasi Homebrew dan PATH."
                )
            )
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "terminal")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField(
                        lang.t("Auto-detect (Homebrew)", id: "Deteksi otomatis (Homebrew)"),
                        text: $pathDraft
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12).monospaced())
                    .focused($pathFieldFocused)
                    .onSubmit {
                        commitPathDraft()
                        pathFieldFocused = false
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(0.075))
                )
                .overlay(
                    Capsule()
                        .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
                )

                SettingsPillButton(
                    title: lang.t("Auto-detect", id: "Deteksi otomatis"),
                    systemImage: "location.magnifyingglass",
                    isDisabled: (config.customCloudflaredPath ?? "").isEmpty && pathDraft.isEmpty
                ) {
                    pathDraft = ""
                    update { $0.customCloudflaredPath = nil }
                    Task { await controller.forceRefreshCloudflare() }
                }
            }
            .onChange(of: pathFieldFocused) { _, isFocused in
                if !isFocused { commitPathDraft() }
            }
            .onChange(of: settingsVM.ports.customCloudflaredPath) { _, newValue in
                let incoming = newValue ?? ""
                if !pathFieldFocused && pathDraft != incoming {
                    pathDraft = incoming
                }
            }

            HStack(spacing: 5) {
                Image(systemName: status.isInstalled ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 10.5))
                    .foregroundStyle(status.isInstalled ? PortsUI.emerald : Color.secondary.opacity(0.55))

                Text(
                    status.isInstalled
                        ? status.binaryPath ?? lang.t("Detected", id: "Terdeteksi")
                        : lang.t("cloudflared not detected", id: "cloudflared tidak terdeteksi")
                )
                .font(.system(size: 11, weight: .medium).monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            }
        }
    }

    private func commitPathDraft() {
        let trimmed = pathDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized: String? = trimmed.isEmpty ? nil : trimmed
        guard normalized != config.customCloudflaredPath else { return }
        update { $0.customCloudflaredPath = normalized }
        Task { await controller.forceRefreshCloudflare() }
    }
}

// MARK: - Settings Subcomponents

private struct SchemeOptionChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(isSelected ? .white : .primary.opacity(0.82))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(
                            isSelected
                                ? SettingsTheme.accentBlue
                                : (isHovering ? Color.primary.opacity(0.08) : Color.clear)
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
    }
}
