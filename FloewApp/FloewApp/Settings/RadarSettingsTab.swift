import AppKit
import FloewCore
import Foundation
import SwiftUI

/// Settings → Radar tab: live agent/project health, coding roots, preferred
/// terminal and editor, Herdr and build-watch toggles, custom agent patterns,
/// plus build cache scanning and safe cleanup.
struct RadarSettingsTab<Controller: RadarManaging>: View {
    @ObservedObject var settingsVM: SettingsStoreViewModel
    @ObservedObject var controller: Controller

    @State private var newPatternDraft = ""
    @State private var confirmingCleanAll = false

    private var lang: AppLanguage { settingsVM.language }

    private var config: RadarConfig { settingsVM.radar }

    private var isRefreshing: Bool {
        controller.isScanningAgents || controller.isScanningRepos || controller.isScanningCaches
    }

    private var totalCacheBytes: UInt64 {
        controller.caches.reduce(UInt64(0)) { $0 + $1.sizeBytes }
    }

    private func update(_ mutate: (inout RadarConfig) -> Void) {
        var next = settingsVM.radar
        mutate(&next)
        settingsVM.setRadar(next)
    }

    private func boolBinding(_ keyPath: WritableKeyPath<RadarConfig, Bool>) -> Binding<Bool> {
        Binding(
            get: { settingsVM.radar[keyPath: keyPath] },
            set: { newValue in update { $0[keyPath: keyPath] = newValue } }
        )
    }

    var body: some View {
        SettingsScrollPage {
            headerSection

            watchRootsSection

            toolsSection

            patternsSection

            cachesSection
        }
        .task {
            await controller.refreshAgents()
            await controller.refreshRepos()
            await controller.refreshCaches()
        }
        .onChange(of: controller.caches.count) { _, _ in
            confirmingCleanAll = false
        }
    }

    // MARK: - Header & Live Health Strip

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(lang.t("Project & Agent Radar", id: "Radar Proyek & Agent"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
                Text(
                    lang.t(
                        "See every running coding agent and local project at a glance, and choose the tools Radar opens for them.",
                        id: "Lihat semua agent coding dan proyek lokal yang berjalan sekilas, dan pilih tool yang dibuka Radar untuk mereka."
                    )
                )
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                statusChip(
                    symbol: "cpu.fill",
                    text: agentsChipText,
                    tint: controller.agents.isEmpty ? .secondary : RadarSettingsPalette.emerald
                )

                statusChip(
                    symbol: "folder.fill",
                    text: projectsChipText,
                    tint: controller.repos.isEmpty ? .secondary : RadarSettingsPalette.emerald
                )

                statusChip(
                    symbol: "rectangle.3.group.fill",
                    text: herdrChipText,
                    tint: controller.isHerdrAvailable ? RadarSettingsPalette.emerald : .secondary
                )

                Spacer()

                SettingsPillButton(
                    title: lang.t("Refresh", id: "Muat ulang"),
                    systemImage: "arrow.clockwise",
                    isDisabled: isRefreshing
                ) {
                    Task {
                        await controller.forceRefreshAgents()
                        await controller.forceRefreshRepos()
                        await controller.forceRefreshCaches()
                    }
                }
            }

            if controller.isNotificationPermissionDenied {
                HStack(spacing: 10) {
                    Image(systemName: "bell.slash.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RadarSettingsPalette.amber)
                    Text(
                        lang.t(
                            "macOS notifications are off for Floew. Enable them to receive agent completion alerts.",
                            id: "Notifikasi macOS untuk Floew sedang mati. Aktifkan agar peringatan selesai dari agent muncul."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    SettingsPillButton(
                        title: lang.t("Notification Settings", id: "Pengaturan Notifikasi"),
                        systemImage: "bell.badge"
                    ) {
                        controller.openNotificationSettings()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(RadarSettingsPalette.amber.opacity(0.11))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(RadarSettingsPalette.amber.opacity(0.28), lineWidth: 0.75)
                )
            }

            if !controller.deniedWatchRootPaths.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(RadarSettingsPalette.amber)
                    Text(
                        lang.t(
                            "macOS blocked access to one or more coding folders. Enable Floew under Privacy & Security → Files & Folders, then click Refresh.",
                            id: "macOS memblokir akses ke satu atau lebih folder coding. Izinkan Floew di Privasi & Keamanan → File & Folder, lalu klik Muat ulang."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary.opacity(0.88))
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    SettingsPillButton(
                        title: lang.t("Files & Folders", id: "File & Folder"),
                        systemImage: "folder.badge.gearshape"
                    ) {
                        controller.openFilesAndFoldersSettings()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(RadarSettingsPalette.amber.opacity(0.11))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(RadarSettingsPalette.amber.opacity(0.28), lineWidth: 0.75)
                )
            }

            if let errorMessage = controller.lastError {
                errorBanner(message: errorMessage)
            }
        }
    }

    private var agentsChipText: String {
        if controller.isScanningAgents {
            return lang.t("Scanning agents…", id: "Memindai agent…")
        }
        let count = controller.agents.count
        return lang.t("\(count) agents", id: "\(count) agent")
    }

    private var projectsChipText: String {
        if controller.isScanningRepos {
            return lang.t("Scanning projects…", id: "Memindai proyek…")
        }
        let count = controller.repos.count
        return lang.t("\(count) projects", id: "\(count) proyek")
    }

    private var herdrChipText: String {
        controller.isHerdrAvailable
            ? lang.t("Herdr connected", id: "Herdr terhubung")
            : lang.t("Herdr standby", id: "Herdr siaga")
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
                .foregroundStyle(RadarSettingsPalette.coral)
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
                .fill(RadarSettingsPalette.coral.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(RadarSettingsPalette.coral.opacity(0.28), lineWidth: 0.75)
        )
    }

    // MARK: - Watch Folders

    private var watchRootsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Coding Roots", id: "Folder Coding"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.t("Watch folders", id: "Folder pantauan"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Text(
                                lang.t(
                                    "Every scan looks for Git repositories and coding agents inside these folders.",
                                    id: "Setiap pemindaian mencari repositori Git dan agent coding di dalam folder ini."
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
                            isDisabled: config.watchRootPaths == RadarConfig.defaultWatchRoots
                        ) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                update { $0.watchRootPaths = RadarConfig.defaultWatchRoots }
                            }
                        }
                    }

                    if config.watchRootPaths.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.questionmark")
                                .font(.system(size: 13))
                                .foregroundStyle(.tertiary)
                            Text(
                                lang.t(
                                    "No watch folders. Radar has nowhere to look for projects.",
                                    id: "Belum ada folder pantauan. Radar tidak punya tempat mencari proyek."
                                )
                            )
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(config.watchRootPaths, id: \.self) { path in
                                watchRootRow(path)
                            }
                        }
                    }

                    SettingsPillButton(
                        title: lang.t("Add Folder…", id: "Tambah Folder…"),
                        systemImage: "folder.badge.plus"
                    ) {
                        addWatchRoot()
                    }
                }
            }
        }
    }

    private func watchRootRow(_ path: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .font(.system(size: 11))
                .foregroundStyle(RadarSettingsPalette.accent)

            Text(path)
                .font(.system(size: 11.5).monospaced())
                .foregroundStyle(.primary.opacity(0.86))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)

            Spacer(minLength: 6)

            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    update { $0.watchRootPaths.removeAll { $0 == path } }
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(config.watchRootPaths.count <= 1)
            .opacity(config.watchRootPaths.count <= 1 ? 0.35 : 1)
            .help(
                config.watchRootPaths.count <= 1
                    ? lang.t("Keep at least one watch folder", id: "Sisakan minimal satu folder pantauan")
                    : lang.t("Remove \(path)", id: "Hapus \(path)")
            )
            .accessibilityLabel(lang.t("Remove \(path)", id: "Hapus \(path)"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    private func addWatchRoot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true
        panel.prompt = lang.t("Add Folder", id: "Tambah Folder")
        panel.message = lang.t(
            "Choose folders where Radar should look for projects and agents.",
            id: "Pilih folder tempat Radar mencari proyek dan agent."
        )
        guard panel.runModal() == .OK else { return }

        let existing = Set(config.watchRootPaths)
        var additions: [String] = []
        for url in panel.urls {
            let path = url.standardizedFileURL.path
            if !existing.contains(path) && !additions.contains(path) {
                additions.append(path)
            }
        }
        guard !additions.isEmpty else { return }

        withAnimation(.easeOut(duration: 0.14)) {
            update { $0.watchRootPaths.append(contentsOf: additions) }
        }
    }

    // MARK: - Tools & Integration

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Tools & Integration", id: "Tool & Integrasi"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.t("Preferred terminal", id: "Terminal pilihan"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Text(
                                lang.t(
                                    "Used when Radar opens a project or jumps to an agent session.",
                                    id: "Dipakai saat Radar membuka proyek atau melompat ke sesi agent."
                                )
                            )
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        RadarOptionMenu(
                            selection: config.preferredTerminal,
                            options: RadarTerminalApp.allCases,
                            label: { $0.title(in: lang) }
                        ) { app in
                            update { $0.preferredTerminal = app }
                        }
                    }

                    SettingsDivider()

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.t("Preferred editor", id: "Editor pilihan"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Text(
                                lang.t(
                                    "Used by the Open in Editor action on every project card.",
                                    id: "Dipakai aksi Buka di Editor pada setiap kartu proyek."
                                )
                            )
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        RadarOptionMenu(
                            selection: config.preferredEditor,
                            options: RadarEditorApp.allCases,
                            label: { $0.title(in: lang) }
                        ) { app in
                            update { $0.preferredEditor = app }
                        }
                    }

                    SettingsDivider()

                    SettingsToggleRow(
                        title: lang.t("Integrate with Herdr", id: "Integrasi dengan Herdr"),
                        subtitle: lang.t(
                            "Show Herdr tab names in the Radar list and enable one-click tab focus while Herdr is running.",
                            id: "Tampilkan nama tab Herdr di daftar Radar dan aktifkan fokus tab sekali klik selama Herdr berjalan."
                        ),
                        isOn: boolBinding(\.enableHerdrIntegration)
                    )

                    SettingsDivider()

                    SettingsToggleRow(
                        title: lang.t("Auto-watch running builds", id: "Pantau build otomatis"),
                        subtitle: lang.t(
                            "Arm completion notifications automatically for active cargo, xcodebuild, swift, and node builds while the panel is open.",
                            id: "Aktifkan notifikasi selesai secara otomatis untuk build cargo, xcodebuild, swift, dan node yang aktif selama panel terbuka."
                        ),
                        isOn: boolBinding(\.watchAllBuildsByDefault)
                    )
                }
            }
        }
    }

    // MARK: - Custom Agent & Build Patterns

    private var patternsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(
                lang.t("Custom Agent & Build Patterns", id: "Pola Agent & Build Kustom")
            )

            SettingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.t("Process name patterns", id: "Pola nama proses"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Text(
                                lang.t(
                                    "Any process whose command matches a pattern below is listed as a custom agent.",
                                    id: "Proses yang perintahnya cocok dengan pola di bawah ditampilkan sebagai agent kustom."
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
                            isDisabled: config.customAgentPatterns == RadarConfig.default.customAgentPatterns
                        ) {
                            withAnimation(.easeOut(duration: 0.14)) {
                                update { $0.customAgentPatterns = RadarConfig.default.customAgentPatterns }
                            }
                        }
                    }

                    if config.customAgentPatterns.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "cpu")
                                .font(.system(size: 13))
                                .foregroundStyle(.tertiary)
                            Text(
                                lang.t(
                                    "No custom patterns. Only Floew's built-in agents and builds are detected.",
                                    id: "Belum ada pola kustom. Hanya agent dan build bawaan Floew yang terdeteksi."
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
                            ForEach(config.customAgentPatterns, id: \.self) { pattern in
                                patternChip(pattern)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            TextField(
                                lang.t("Add process pattern…", id: "Tambah pola proses…"),
                                text: $newPatternDraft
                            )
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .onSubmit { addPattern() }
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
                            isDisabled: trimmedNewPattern.isEmpty
                        ) {
                            addPattern()
                        }
                    }
                }
            }
        }
    }

    private var trimmedNewPattern: String {
        newPatternDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func patternChip(_ pattern: String) -> some View {
        HStack(spacing: 4) {
            Text(pattern)
                .font(.system(size: 11, weight: .medium).monospaced())
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 2)

            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    update { $0.customAgentPatterns.removeAll { $0 == pattern } }
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(lang.t("Remove \(pattern)", id: "Hapus \(pattern)"))
            .accessibilityLabel(lang.t("Remove \(pattern)", id: "Hapus \(pattern)"))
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

    private func addPattern() {
        let pattern = trimmedNewPattern
        guard !pattern.isEmpty else { return }
        guard !config.customAgentPatterns.contains(pattern) else {
            newPatternDraft = ""
            return
        }
        withAnimation(.easeOut(duration: 0.14)) {
            update { $0.customAgentPatterns.append(pattern) }
            newPatternDraft = ""
        }
    }

    // MARK: - Build Caches

    private var cachesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsSectionHeading(lang.t("Build Caches", id: "Cache Build"))

            SettingsCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.t("Reclaimable space", id: "Ruang yang bisa dibebaskan"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                            Text(cachesSummaryText)
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 8) {
                            SettingsPillButton(
                                title: lang.t("Scan Sizes", id: "Pindai Ukuran"),
                                systemImage: "ruler",
                                isDisabled: controller.isScanningCaches
                            ) {
                                Task { await controller.forceRefreshCaches() }
                            }

                            if confirmingCleanAll {
                                SettingsPillButton(
                                    title: lang.t("Cancel", id: "Batal"),
                                    systemImage: "xmark"
                                ) {
                                    confirmingCleanAll = false
                                }

                                SettingsPillButton(
                                    title: lang.t("Confirm clean all", id: "Konfirmasi bersihkan"),
                                    systemImage: "trash",
                                    role: .destructive,
                                    isDisabled: controller.caches.isEmpty
                                ) {
                                    confirmingCleanAll = false
                                    Task { await controller.trashAllCaches() }
                                }
                            } else {
                                SettingsPillButton(
                                    title: lang.t("Clean All to Trash", id: "Bersihkan ke Trash"),
                                    systemImage: "trash",
                                    role: .destructive,
                                    isDisabled: controller.caches.isEmpty
                                ) {
                                    confirmingCleanAll = true
                                }
                            }
                        }
                    }

                    SettingsDivider()

                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "trash.slash")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text(
                            lang.t(
                                "Cleaning moves these folders to the Trash, so nothing is deleted outright and you can put anything back.",
                                id: "Pembersihan memindahkan folder ini ke Trash, jadi tidak ada yang dihapus permanen dan semuanya bisa dikembalikan."
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var cachesSummaryText: String {
        if controller.isScanningCaches {
            return lang.t("Scanning build caches…", id: "Memindai cache build…")
        }
        guard !controller.caches.isEmpty else {
            return lang.t("No build caches found yet", id: "Belum ada cache build ditemukan")
        }
        let count = controller.caches.count
        return lang.t(
            "\(count) caches · \(formattedBytes(totalCacheBytes))",
            id: "\(count) cache · \(formattedBytes(totalCacheBytes))"
        )
    }

    private func formattedBytes(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useMB, .useGB]
        return formatter.string(fromByteCount: Int64(clamping: bytes))
    }
}

// MARK: - Radar Palette

private enum RadarSettingsPalette {
    static let accent = Color(red: 0.145, green: 0.455, blue: 0.955)
    static let emerald = Color(red: 0.20, green: 0.80, blue: 0.48)
    static let amber = Color(red: 0.96, green: 0.62, blue: 0.16)
    static let coral = Color(red: 0.96, green: 0.36, blue: 0.36)
}

// MARK: - Radar Option Menu

private struct RadarOptionMenu<Option: Identifiable & Hashable>: View {
    let selection: Option
    let options: [Option]
    let label: (Option) -> String
    let onSelect: (Option) -> Void

    @State private var isHovering = false

    var body: some View {
        Menu {
            ForEach(options) { option in
                Button {
                    onSelect(option)
                } label: {
                    if option == selection {
                        Label(label(option), systemImage: "checkmark")
                    } else {
                        Text(label(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(label(selection))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary.opacity(0.92))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovering ? Color.primary.opacity(0.13) : Color.primary.opacity(0.085))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovering = $0 }
    }
}
