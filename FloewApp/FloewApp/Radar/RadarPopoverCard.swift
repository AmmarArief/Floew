import AppKit
import FloewCore
import Foundation
import SwiftUI

/// Shared visual language for Floew's Project & Agent Radar surfaces.
enum RadarUI {
    static let accent = Color(red: 0.145, green: 0.455, blue: 0.955)
    static let emerald = Color(red: 0.20, green: 0.80, blue: 0.48)
    static let amber = Color(red: 0.96, green: 0.62, blue: 0.16)
    static let coral = Color(red: 0.96, green: 0.36, blue: 0.36)
    static let listMaxHeight: CGFloat = 250
    static let rowHeight: CGFloat = 30
    static let rowGap: CGFloat = 3
}

/// Project & Agent Radar panel rendered inside Floew's menu bar popover.
struct RadarPopoverCard<Controller: RadarManaging>: View {
    @ObservedObject var controller: Controller
    @Binding var config: RadarConfig
    let language: AppLanguage
    var isVisibleTab: Bool = true
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var mode: RadarSubTab = .agents
    @Namespace private var modeSwitchNS
    @State private var searchQuery = ""
    @State private var dirtyOnly = false
    @State private var confirmingCleanAll = false
    @State private var copiedPath: String?
    @State private var hoveringFooter = false

    private var lang: AppLanguage { language }
    private var accent: Color { RadarUI.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let errorMessage = controller.lastError {
                errorBanner(message: errorMessage)
            }

            headerStatus
            if controller.isNotificationPermissionDenied {
                notificationPermissionBanner
            }
            modeSwitcher

            popoverDivider

            ZStack(alignment: .top) {
                Group {
                    switch mode {
                    case .agents: agentsBody
                    case .projects: projectsBody
                    case .caches: cachesBody
                    }
                }
                .compositingGroup()
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .offset(x: 16)),
                            removal: .opacity.combined(with: .offset(x: -14))
                        )
                )
            }
            .clipped()
            .animation(modeSpring, value: mode)

            popoverDivider

            settingsFooterButton
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(SettingsTheme.surfaceFill(for: colorScheme))
                .shadow(
                    color: SettingsTheme.surfaceShadow(for: colorScheme),
                    radius: colorScheme == .light ? 5 : 0,
                    x: 0,
                    y: colorScheme == .light ? 1.5 : 0
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(SettingsTheme.surfaceStroke(for: colorScheme), lineWidth: 0.75)
        )
        .background(shortcutButtons)
        .task {
            // Only scan when this card is actually on screen. The popover rebuilds
            // on every open, so `.task` would otherwise scan for a hidden tab.
            if isVisibleTab { await refreshActive() }
        }
        .onChange(of: isVisibleTab) { _, visible in
            if visible {
                Task { await refreshActive() }
            } else {
                setConfirmingCleanAll(false)
            }
        }
        .onChange(of: mode) { _, _ in
            setConfirmingCleanAll(false)
            guard isVisibleTab else { return }
            Task { await refreshActive() }
        }
    }

    // MARK: - Header

    private var headerStatus: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(controller.isHerdrAvailable ? RadarUI.emerald : Color.primary.opacity(0.25))
                .frame(width: 6, height: 6)

            Text(
                controller.isHerdrAvailable
                    ? lang.t("Herdr linked", id: "Herdr terhubung")
                    : lang.t("Herdr off", id: "Herdr mati")
            )
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(controller.isHerdrAvailable ? RadarUI.emerald : .secondary)
            .lineLimit(1)

            Spacer(minLength: 2)

            if controller.armedBellCount > 0 {
                RadarStatusPill(
                    text: "\(controller.armedBellCount)",
                    tint: RadarUI.amber,
                    showsSpinner: false,
                    showsDot: true
                )
                .help(lang.t("Armed notifications", id: "Notifikasi aktif"))
            }

            if isAnyScanning {
                ProgressView()
                    .controlSize(.mini)
            }
        }
    }

    private var isAnyScanning: Bool {
        switch mode {
        case .agents: return controller.isScanningAgents
        case .projects: return controller.isScanningRepos
        case .caches: return controller.isScanningCaches
        }
    }

    // MARK: - Mode Switcher

    private var modeSpring: Animation {
        reduceMotion
            ? .easeOut(duration: 0.12)
            : .spring(response: 0.30, dampingFraction: 0.86, blendDuration: 0.06)
    }

    private var modeSwitcher: some View {
        HStack(spacing: 3) {
            RadarModeSegment(
                title: lang.t("Agents", id: "Agen"),
                badgeText: "\(controller.agents.count)",
                badgeTint: accent,
                isSelected: mode == .agents,
                namespace: modeSwitchNS
            ) {
                withAnimation(modeSpring) { mode = .agents }
            }

            RadarModeSegment(
                title: lang.t("Projects", id: "Proyek"),
                badgeText: "\(controller.repos.count)",
                badgeTint: RadarUI.emerald,
                isSelected: mode == .projects,
                namespace: modeSwitchNS
            ) {
                withAnimation(modeSpring) { mode = .projects }
            }

            RadarModeSegment(
                title: lang.t("Caches", id: "Cache"),
                badgeText: cacheSizeLabel,
                badgeTint: RadarUI.amber,
                isSelected: mode == .caches,
                namespace: modeSwitchNS
            ) {
                withAnimation(modeSpring) { mode = .caches }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(Color.primary.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
        )
    }

    // MARK: - Agents

    private var agentsBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.agents.isEmpty {
                emptyState(
                    symbol: controller.isScanningAgents ? "hourglass" : "cpu",
                    message: controller.isScanningAgents
                        ? lang.t("Scanning for agents…", id: "Memindai agen…")
                        : lang.t(
                            "No active agents or builds",
                            id: "Tidak ada agen atau build aktif"
                        )
                )
            } else {
                ScrollView(.vertical, showsIndicators: controller.agents.count > 4) {
                    VStack(spacing: RadarUI.rowGap) {
                        ForEach(controller.agents) { entry in
                            agentRow(entry)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: agentsListHeight)
            }

            HStack(spacing: 5) {
                RadarActionButton(
                    title: lang.t("Refresh", id: "Muat ulang"),
                    systemImage: "arrow.clockwise",
                    hint: "⌘R",
                    isActive: false,
                    isDestructive: false,
                    isBusy: controller.isScanningAgents,
                    isDisabled: controller.isScanningAgents
                ) {
                    Task { await controller.forceRefreshAgents() }
                }

                RadarActionButton(
                    title: lang.t("Watch All Builds", id: "Pantau Semua Build"),
                    systemImage: "bell.badge.fill",
                    hint: nil,
                    isActive: false,
                    isDestructive: false,
                    isBusy: false,
                    isDisabled: !controller.agents.contains(where: { $0.kind.isBuild })
                ) {
                    controller.armAllRunningBuilds()
                }
            }
        }
    }

    private var agentsListHeight: CGFloat {
        min(CGFloat(controller.agents.count) * (RadarUI.rowHeight + RadarUI.rowGap), RadarUI.listMaxHeight)
    }

    private func agentRow(_ entry: RadarAgentEntry) -> some View {
        let isReady = controller.readyAgentPIDs.contains(entry.pid)
        return HStack(spacing: 6) {
            Circle()
                .fill(agentStatusColor(entry.status))
                .frame(width: 6, height: 6)
                .shadow(color: agentStatusColor(entry.status).opacity(0.45), radius: 2)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(entry.displayTitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    RadarStatusPill(
                        text: entry.status.label(in: lang),
                        tint: agentStatusColor(entry.status),
                        showsSpinner: entry.status == .building,
                        showsDot: entry.status != .building
                    )
                }

                Text(agentSubtitle(entry))
                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            if isReady {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 7.5, weight: .heavy))
                    Text(lang.t("Ready", id: "Siap"))
                        .font(.system(size: 9, weight: .semibold))
                    Button {
                        controller.acknowledgeReady(pid: entry.pid)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 6.5, weight: .bold))
                            .padding(1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(lang.t("Dismiss ready badge", id: "Tutup tanda siap"))
                }
                .foregroundStyle(RadarUI.emerald)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(RadarUI.emerald.opacity(0.16)))
                .overlay(Capsule().stroke(RadarUI.emerald.opacity(0.40), lineWidth: 0.75))
            }

            RadarIconButton(
                symbol: entry.isBellArmed ? "bell.fill" : "bell",
                tint: entry.isBellArmed ? RadarUI.amber : .secondary,
                help: entry.isBellArmed
                    ? lang.t("Notification armed", id: "Notifikasi aktif")
                    : lang.t("Notify when done", id: "Beri tahu saat selesai"),
                isActive: entry.isBellArmed
            ) {
                controller.toggleBell(pid: entry.pid)
            }

            Button {
                controller.jumpToAgent(entry)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: entry.herdrTerminalAddress != nil ? "rectangle.inset.filled.and.person.filled" : "arrow.up.forward.app")
                        .font(.system(size: 8.5, weight: .semibold))
                    Text(entry.herdrTerminalAddress != nil ? "Herdr" : lang.t("Jump", id: "Lompat"))
                        .font(.system(size: 9.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(accent)
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Capsule().fill(accent.opacity(0.13)))
                .overlay(Capsule().stroke(accent.opacity(0.28), lineWidth: 0.75))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(lang.t("Jump to agent session", id: "Lompat ke sesi agen"))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(height: RadarUI.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isReady ? RadarUI.emerald.opacity(0.10) : Color.primary.opacity(0.045))
        )
        .overlay {
            if isReady {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(RadarUI.emerald.opacity(0.45), lineWidth: 0.75)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onTapGesture {
            if isReady { controller.jumpToAgent(entry) }
        }
    }

    private func agentStatusColor(_ status: RadarAgentStatus) -> Color {
        switch status {
        case .working, .active: return RadarUI.emerald
        case .building:         return RadarUI.amber
        case .idle:             return Color.secondary
        }
    }

    private func agentSubtitle(_ entry: RadarAgentEntry) -> String {
        var parts: [String] = []
        if let branch = entry.branch, !branch.isEmpty { parts.append(branch) }
        parts.append(String(format: "%.0f%% CPU", entry.cpuPercent))
        parts.append(ByteCountFormatter.string(fromByteCount: Int64(entry.memoryBytes), countStyle: .memory))
        return parts.joined(separator: " · ")
    }

    // MARK: - Projects

    private var visibleRepos: [RadarRepoEntry] {
        var repos = controller.repos
        if dirtyOnly { repos = repos.filter { !$0.isClean } }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            repos = repos.filter {
                $0.name.lowercased().contains(query) || $0.branch.lowercased().contains(query)
            }
        }
        return repos.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private var projectsBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            searchRow

            if controller.repos.isEmpty && !controller.isScanningRepos {
                if !controller.deniedWatchRootPaths.isEmpty {
                    folderPermissionEmptyState
                } else {
                    emptyState(
                        symbol: "folder.badge.questionmark",
                        message: lang.t("No repositories found", id: "Tidak ada repositori ditemukan")
                    )
                }
            } else if visibleRepos.isEmpty {
                emptyState(
                    symbol: "magnifyingglass",
                    message: dirtyOnly
                        ? lang.t("No dirty repositories", id: "Tidak ada repo dengan perubahan")
                        : lang.t("No projects match your search", id: "Tidak ada proyek yang cocok")
                )
            } else {
                if !controller.deniedWatchRootPaths.isEmpty {
                    folderPermissionBanner
                }
                ScrollView(.vertical, showsIndicators: visibleRepos.count > 4) {
                    VStack(spacing: RadarUI.rowGap) {
                        ForEach(visibleRepos) { repo in
                            projectRow(repo)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: projectsListHeight)
            }

            HStack(spacing: 5) {
                RadarActionButton(
                    title: lang.t("Rescan", id: "Pindai Ulang"),
                    systemImage: "arrow.clockwise",
                    hint: "⌘R",
                    isActive: false,
                    isDestructive: false,
                    isBusy: controller.isScanningRepos,
                    isDisabled: controller.isScanningRepos
                ) {
                    Task { await controller.forceRefreshRepos() }
                }

                if let root = config.watchRootPaths.first {
                    Text(abbreviatedPath(root))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(root)
                }
            }
        }
    }

    private var projectsListHeight: CGFloat {
        min(CGFloat(visibleRepos.count) * (RadarUI.rowHeight + RadarUI.rowGap), RadarUI.listMaxHeight)
    }

    private var searchRow: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(
                    lang.t("Search repo or branch…", id: "Cari repo atau branch…"),
                    text: $searchQuery
                )
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .frame(maxWidth: .infinity, alignment: .leading)

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(lang.t("Clear search", id: "Hapus pencarian"))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(Capsule().fill(Color.primary.opacity(0.075)))
            .overlay(Capsule().stroke(Color.primary.opacity(0.11), lineWidth: 0.75))

            Button {
                withAnimation(.easeOut(duration: 0.14)) { dirtyOnly.toggle() }
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "pencil.line")
                        .font(.system(size: 9, weight: .bold))
                    Text(lang.t("Dirty \(dirtyCount)", id: "Kotor \(dirtyCount)"))
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                }
                .foregroundStyle(dirtyOnly ? .white : RadarUI.amber)
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(
                    Capsule().fill(dirtyOnly ? RadarUI.amber : RadarUI.amber.opacity(0.14))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(lang.t("Show only dirty repositories", id: "Tampilkan hanya repo dengan perubahan"))
        }
    }

    private var dirtyCount: Int {
        controller.repos.filter { !$0.isClean }.count
    }

    private func projectRow(_ repo: RadarRepoEntry) -> some View {
        HStack(spacing: 6) {
            Text(repo.name)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)

            if repo.isClean {
                RadarStatusPill(
                    text: lang.t("clean", id: "bersih"),
                    tint: RadarUI.emerald,
                    showsSpinner: false,
                    showsDot: false
                )
            } else {
                RadarStatusPill(
                    text: lang.t("\(repo.dirtyCount) modified", id: "\(repo.dirtyCount) berubah"),
                    tint: RadarUI.amber,
                    showsSpinner: false,
                    showsDot: false
                )
            }

            Spacer(minLength: 2)

            HStack(spacing: 3) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Text(repo.worktreeCount > 1 ? "\(repo.branch) • \(repo.worktreeCount) wt" : repo.branch)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            HStack(spacing: 1) {
                RadarIconButton(symbol: "terminal", tint: .secondary, help: lang.t("Open in Terminal", id: "Buka di Terminal")) {
                    controller.openRepoInTerminal(repo)
                }
                RadarIconButton(symbol: "chevron.left.forwardslash.chevron.right", tint: .secondary, help: lang.t("Open in Editor", id: "Buka di Editor")) {
                    controller.openRepoInEditor(repo)
                }
                RadarIconButton(symbol: "folder", tint: .secondary, help: lang.t("Open in Finder", id: "Buka di Finder")) {
                    controller.openRepoInFinder(repo)
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(height: RadarUI.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .contextMenu {
            if repo.remoteURL != nil {
                Button(lang.t("Open Remote on Web", id: "Buka Remote di Web")) {
                    controller.openRepoRemote(repo)
                }
                Divider()
            }
            Button(lang.t("Open in Terminal", id: "Buka di Terminal")) { controller.openRepoInTerminal(repo) }
            Button(lang.t("Open in Editor", id: "Buka di Editor")) { controller.openRepoInEditor(repo) }
            Button(lang.t("Open in Finder", id: "Buka di Finder")) { controller.openRepoInFinder(repo) }
            Divider()
            Button(lang.t("Copy Path", id: "Salin Path")) {
                copyToPasteboard(repo.path, key: repo.path)
            }
        }
    }

    // MARK: - Caches

    private var totalCacheBytes: UInt64 {
        controller.caches.reduce(0) { $0 + $1.sizeBytes }
    }

    private var cacheSizeLabel: String {
        formatGB(totalCacheBytes)
    }

    private var cachesBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(cacheSizeLabel)
                    .font(.system(size: 15, weight: .bold).monospacedDigit())
                    .foregroundStyle(.primary)
                Text(lang.t("reclaimable", id: "bisa dibebaskan"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(lang.t("Moves safely to Trash", id: "Dipindah aman ke Trash"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            if controller.caches.isEmpty {
                emptyState(
                    symbol: controller.isScanningCaches ? "hourglass" : "internaldrive",
                    message: controller.isScanningCaches
                        ? lang.t("Scanning caches…", id: "Memindai cache…")
                        : lang.t("No build caches found", id: "Tidak ada cache build")
                )
            } else {
                ScrollView(.vertical, showsIndicators: controller.caches.count > 4) {
                    VStack(spacing: RadarUI.rowGap) {
                        ForEach(controller.caches) { entry in
                            cacheRow(entry)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: cachesListHeight)
            }

            cachesBottomBar
        }
    }

    private var cachesListHeight: CGFloat {
        min(CGFloat(controller.caches.count) * (RadarUI.rowHeight + RadarUI.rowGap), RadarUI.listMaxHeight)
    }

    private func cacheRow(_ entry: RadarCacheEntry) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(entry.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(entry.kind.tagLabel)
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }

                Text(entry.detail)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 2)

            Text(formatGB(entry.sizeBytes))
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(RadarUI.amber)
                .lineLimit(1)

            RadarIconButton(
                symbol: "trash.fill",
                tint: RadarUI.coral,
                help: lang.t("Move \(entry.name) to Trash", id: "Pindah \(entry.name) ke Trash"),
                isDestructive: true
            ) {
                Task { await controller.trashCache(entry) }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(height: RadarUI.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }

    @ViewBuilder
    private var cachesBottomBar: some View {
        if confirmingCleanAll {
            HStack(spacing: 5) {
                Text(lang.t("Trash all caches?", id: "Pindah semua cache ke Trash?"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(RadarUI.coral)
                    .lineLimit(1)

                Spacer(minLength: 2)

                RadarActionButton(
                    title: lang.t("Cancel", id: "Batal"),
                    systemImage: nil,
                    hint: nil,
                    isActive: false,
                    isDestructive: false,
                    isBusy: false,
                    isDisabled: false
                ) {
                    setConfirmingCleanAll(false)
                }

                RadarActionButton(
                    title: lang.t("Trash", id: "Hapus"),
                    systemImage: "trash.fill",
                    hint: nil,
                    isActive: false,
                    isDestructive: true,
                    isBusy: controller.isScanningCaches,
                    isDisabled: controller.isScanningCaches
                ) {
                    setConfirmingCleanAll(false)
                    Task { await controller.trashAllCaches() }
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        } else {
            HStack(spacing: 5) {
                RadarActionButton(
                    title: lang.t("Scan Sizes", id: "Pindai Ukuran"),
                    systemImage: "arrow.clockwise",
                    hint: "⌘R",
                    isActive: false,
                    isDestructive: false,
                    isBusy: controller.isScanningCaches,
                    isDisabled: controller.isScanningCaches
                ) {
                    Task { await controller.forceRefreshCaches() }
                }

                RadarActionButton(
                    title: lang.t("Clean All to Trash", id: "Bersihkan Semua ke Trash"),
                    systemImage: "trash",
                    hint: nil,
                    isActive: false,
                    isDestructive: true,
                    isBusy: false,
                    isDisabled: controller.caches.isEmpty
                ) {
                    setConfirmingCleanAll(true)
                }
            }
        }
    }

    private func setConfirmingCleanAll(_ show: Bool) {
        withAnimation(.easeOut(duration: 0.14)) { confirmingCleanAll = show }
    }

    // MARK: - Shared

    private func refreshActive() async {
        switch mode {
        case .agents: await controller.refreshAgents()
        case .projects: await controller.refreshRepos()
        case .caches: await controller.refreshCaches()
        }
    }

    private func formatGB(_ bytes: UInt64) -> String {
        guard bytes > 0 else { return "0 GB" }
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = Double(bytes) / 1_048_576
        return String(format: "%.0f MB", mb)
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func emptyState(symbol: String, message: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 8)
    }

    private func errorBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(RadarUI.coral)
                .padding(.top, 1)

            Text(message)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button {
                controller.clearError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lang.t("Dismiss error", id: "Tutup pesan error"))
            .help(lang.t("Dismiss", id: "Tutup"))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(RadarUI.coral.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(RadarUI.coral.opacity(0.28), lineWidth: 0.75)
        )
    }

    private var notificationPermissionBanner: some View {
        HStack(spacing: 7) {
            Image(systemName: "bell.slash.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(RadarUI.amber)

            Text(
                lang.t(
                    "macOS notifications are off for Floew.",
                    id: "Notifikasi macOS mati untuk Floew."
                )
            )
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.primary.opacity(0.92))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button {
                controller.openNotificationSettings()
            } label: {
                Text(lang.t("Enable", id: "Aktifkan"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(RadarUI.amber)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(RadarUI.amber.opacity(0.16))
                    )
            }
            .buttonStyle(.plain)
            .help(lang.t("Open macOS Notification Settings", id: "Buka Pengaturan Notifikasi macOS"))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(RadarUI.amber.opacity(0.11))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(RadarUI.amber.opacity(0.28), lineWidth: 0.75)
        )
    }

    private var folderPermissionEmptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(RadarUI.amber)

            Text(
                lang.t(
                    "macOS blocked access to your coding folder",
                    id: "macOS memblokir akses ke folder coding kamu"
                )
            )
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.primary.opacity(0.92))
            .multilineTextAlignment(.center)

            Text(
                lang.t(
                    "Allow Floew in Privacy & Security → Files & Folders, then click Rescan.",
                    id: "Izinkan Floew di Privasi & Keamanan → File & Folder, lalu klik Pindai Ulang."
                )
            )
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            Button {
                controller.openFilesAndFoldersSettings()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(lang.t("Open Files & Folders", id: "Buka File & Folder"))
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(RadarUI.amber)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(RadarUI.amber.opacity(0.16))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(RadarUI.amber.opacity(0.32), lineWidth: 0.75)
                )
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 12)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(RadarUI.amber.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(RadarUI.amber.opacity(0.24), lineWidth: 0.75)
        )
    }

    private var folderPermissionBanner: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(RadarUI.amber)

            Text(
                lang.t(
                    "Some coding folders are blocked by macOS Files & Folders.",
                    id: "Sebagian folder coding diblokir oleh File & Folder macOS."
                )
            )
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(.primary.opacity(0.92))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button {
                controller.openFilesAndFoldersSettings()
            } label: {
                Text(lang.t("Allow", id: "Izinkan"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(RadarUI.amber)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(RadarUI.amber.opacity(0.16))
                    )
            }
            .buttonStyle(.plain)
            .help(lang.t("Open macOS Files & Folders Settings", id: "Buka Pengaturan File & Folder macOS"))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(RadarUI.amber.opacity(0.11))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(RadarUI.amber.opacity(0.28), lineWidth: 0.75)
        )
    }

    private var settingsFooterButton: some View {
        Button(action: onOpenSettings) {
            HStack {
                Text(lang.t("Radar settings", id: "Pengaturan Radar"))
                    .font(.system(size: 11.5, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(hoveringFooter ? Color.primary : Color.primary.opacity(0.86))
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringFooter = $0 }
        .accessibilityLabel(lang.t("Open Radar settings", id: "Buka Pengaturan Radar"))
    }

    private var popoverDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.75)
    }

    @ViewBuilder
    private var shortcutButtons: some View {
        if isVisibleTab {
            VStack(spacing: 0) {
                Button("") {
                    Task { await forceRefreshActive() }
                }
                .keyboardShortcut("r", modifiers: .command)
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private func forceRefreshActive() async {
        switch mode {
        case .agents: await controller.forceRefreshAgents()
        case .projects: await controller.forceRefreshRepos()
        case .caches: await controller.forceRefreshCaches()
        }
    }

    private func copyToPasteboard(_ text: String, key: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        withAnimation(.easeOut(duration: 0.12)) { copiedPath = key }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            if copiedPath == key {
                withAnimation(.easeOut(duration: 0.16)) { copiedPath = nil }
            }
        }
    }
}

// MARK: - Popover Subcomponents

private struct RadarModeSegment: View {
    let title: String
    let badgeText: String?
    let badgeTint: Color
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)

                if let badgeText {
                    Text(badgeText)
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .lineLimit(1)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.92) : badgeTint)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white.opacity(0.22) : badgeTint.opacity(0.15))
                        )
                }
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(0.82))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background {
                ZStack {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(RadarUI.accent)
                            .matchedGeometryEffect(id: "radarModePill", in: namespace)
                    } else if isHovering {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct RadarIconButton: View {
    let symbol: String
    let tint: Color
    let help: String
    var isDestructive: Bool = false
    var isActive: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        isHovering && !isDisabled
                            ? tint.opacity(isDestructive ? 0.16 : 0.12)
                            : Color.clear
                    )
                    .frame(width: 22, height: 22)

                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(
                        isDisabled
                            ? AnyShapeStyle(Color.secondary.opacity(0.45))
                            : AnyShapeStyle(isActive || isDestructive ? tint : Color.secondary)
                    )
            }
            .frame(width: 22, height: 22)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct RadarActionButton: View {
    let title: String
    let systemImage: String?
    let hint: String?
    let isActive: Bool
    let isDestructive: Bool
    let isBusy: Bool
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 9.5, weight: .semibold))
                }

                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                if let hint {
                    Text(hint)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(foregroundColor.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(foregroundColor)
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(borderColor, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1)
        .onHover { isHovering = $0 }
    }

    private var foregroundColor: Color {
        if isActive { return .white }
        if isDestructive { return RadarUI.coral }
        return .primary.opacity(0.88)
    }

    private var backgroundColor: Color {
        if isActive { return RadarUI.accent }
        if isDestructive {
            return RadarUI.coral.opacity(isHovering && !isDisabled ? 0.2 : 0.12)
        }
        return Color.primary.opacity(isHovering && !isDisabled ? 0.13 : 0.07)
    }

    private var borderColor: Color {
        if isActive { return Color.white.opacity(0.2) }
        if isDestructive { return RadarUI.coral.opacity(0.3) }
        return Color.primary.opacity(isHovering && !isDisabled ? 0.15 : 0.09)
    }
}

private struct RadarStatusPill: View {
    let text: String
    let tint: Color
    let showsSpinner: Bool
    let showsDot: Bool

    var body: some View {
        HStack(spacing: 3.5) {
            if showsSpinner {
                ProgressView()
                    .controlSize(.mini)
            } else if showsDot {
                Circle()
                    .fill(tint)
                    .frame(width: 5, height: 5)
            }

            Text(text)
                .font(.system(size: 9, weight: .semibold).monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(tint.opacity(0.13)))
        .overlay(Capsule().stroke(tint.opacity(0.26), lineWidth: 0.75))
    }
}
