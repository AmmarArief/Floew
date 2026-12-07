import AppKit
import FloewCore
import Foundation
import SwiftUI

/// Shared visual language for the Ports & Cloudflare Tunnels surfaces.
enum PortsUI {
    static let accent = Color(red: 0.145, green: 0.455, blue: 0.955)
    static let emerald = Color(red: 0.20, green: 0.80, blue: 0.48)
    static let amber = Color(red: 0.96, green: 0.62, blue: 0.16)
    static let coral = Color(red: 0.96, green: 0.36, blue: 0.36)
    static let listMaxHeight: CGFloat = 250
}

/// Ports & Cloudflare Tunnels panel rendered inside Floew's menu bar popover.
struct PortsPopoverCard<Controller: PortManaging>: View {
    @ObservedObject var controller: Controller
    @Binding var config: PortsConfig
    let language: AppLanguage
    var isVisibleTab: Bool = true
    let onOpenSettings: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var mode: PortViewMode = .local
    @Namespace private var modeSwitchNS
    @State private var searchQuery = ""
    @State private var isTreeView = false
    @State private var confirmingKillAll = false
    @State private var quickPortText = ""
    @State private var quickScheme: TunnelOriginScheme?
    @State private var copiedKey: String?
    @State private var hoveringFooter = false

    private var lang: AppLanguage { language }
    private var accent: Color { PortsUI.accent }

    private var activeScheme: TunnelOriginScheme {
        quickScheme ?? config.defaultTunnelScheme
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let errorMessage = controller.lastError {
                errorBanner(message: errorMessage)
            }

            modeSwitcher

            popoverDivider

            ZStack(alignment: .top) {
                if mode == .local {
                    localBody
                        .compositingGroup()
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(x: -18)),
                                    removal: .opacity.combined(with: .offset(x: -14))
                                )
                        )
                } else {
                    cloudflareBody
                        .compositingGroup()
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(x: 18)),
                                    removal: .opacity.combined(with: .offset(x: 14))
                                )
                        )
                }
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
            // The popover is rebuilt on every open, so `.task` fires for the Ports
            // tab even while another tab is on screen. Only scan when this card is
            // the visible tab, otherwise opening the popover spawns `lsof` for a
            // panel the user never sees.
            if isVisibleTab {
                await controller.refreshLocalPorts()
            }
        }
        .onChange(of: isVisibleTab) { _, visible in
            if visible {
                // Coming back to the tab: refresh, and re-survey Cloudflare if the
                // status is still unknown from a previous failed lookup.
                Task {
                    await controller.refreshLocalPorts()
                    if mode == .cloudflare, controller.cloudflaredStatus == .unknown {
                        await controller.refreshCloudflare()
                    }
                }
            } else {
                confirmKillAll(show: false)
            }
        }
        .onChange(of: mode) { _, newMode in
            confirmKillAll(show: false)
            guard newMode == .cloudflare, controller.cloudflaredStatus == .unknown else { return }
            Task { await controller.refreshCloudflare() }
        }
        .onChange(of: visiblePorts.isEmpty) { _, isEmpty in
            if isEmpty { confirmKillAll(show: false) }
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
            PortsModeSegment(
                title: PortViewMode.local.displayName(in: lang),
                badgeText: "\(visiblePorts.count)",
                badgeTint: accent,
                showsDot: false,
                isSelected: mode == .local,
                namespace: modeSwitchNS
            ) {
                withAnimation(modeSpring) { mode = .local }
            }

            PortsModeSegment(
                title: PortViewMode.cloudflare.displayName(in: lang),
                badgeText: controller.activeTunnelCount > 0 ? "\(controller.activeTunnelCount)" : nil,
                badgeTint: PortsUI.emerald,
                showsDot: controller.activeTunnelCount > 0,
                isSelected: mode == .cloudflare,
                namespace: modeSwitchNS
            ) {
                withAnimation(modeSpring) { mode = .cloudflare }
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

    // MARK: - Local Ports

    private var visiblePorts: [ListeningPort] {
        var ports = controller.localPorts
        if config.hideSystemProcesses {
            ports.removeAll(where: \.isSystemOrProtected)
        }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            ports = ports.filter { port in
                "\(port.port)".contains(query)
                    || port.processName.lowercased().contains(query)
                    || "\(port.pid)".contains(query)
            }
        }
        return ports.sorted { $0.port < $1.port }
    }

    /// Quick tunnels indexed by port, built once per render pass. Rows used to run
    /// a linear scan over `quickTunnels` per row (and per chip in tree view), which
    /// is O(ports × tunnels) on every redraw.
    private var quickTunnelsByPort: [Int: CloudflareQuickTunnel] {
        var index: [Int: CloudflareQuickTunnel] = [:]
        for tunnel in controller.quickTunnels where tunnel.status.isLive || tunnel.status.isStarting {
            if index[tunnel.port] == nil { index[tunnel.port] = tunnel }
        }
        return index
    }

    private var processGroups: [PortProcessGroup] {
        var order: [Int32] = []
        var buckets: [Int32: [ListeningPort]] = [:]
        for port in visiblePorts {
            if buckets[port.pid] == nil { order.append(port.pid) }
            buckets[port.pid, default: []].append(port)
        }
        return order.compactMap { pid in
            guard let ports = buckets[pid], let first = ports.first else { return nil }
            return PortProcessGroup(
                pid: pid,
                processName: first.processName,
                isSystemOrProtected: ports.contains(where: \.isSystemOrProtected),
                ports: ports
            )
        }
    }

    private var ownProcessID: Int32 {
        ProcessInfo.processInfo.processIdentifier
    }

    private func isProtected(_ port: ListeningPort) -> Bool {
        port.isSystemOrProtected || port.pid == ownProcessID
    }

    private var killablePIDCount: Int {
        Set(controller.localPorts.filter { !isProtected($0) }.map(\.pid)).count
    }

    private var localBody: some View {
        VStack(spacing: 8) {
            searchRow
            localList
            bottomActionStrip
        }
    }

    private var searchRow: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(
                    lang.t("Search port, process, PID…", id: "Cari port, proses, PID…"),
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
                    .help(lang.t("Clear search", id: "Hapus pencarian"))
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.075))
            )
            .overlay(
                Capsule()
                    .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
            )

            PortsIconButton(
                symbol: config.hideSystemProcesses ? "eye.slash" : "eye",
                tint: config.hideSystemProcesses ? accent : .secondary,
                help: config.hideSystemProcesses
                    ? lang.t("Show macOS system processes", id: "Tampilkan proses sistem macOS")
                    : lang.t("Hide macOS system processes", id: "Sembunyikan proses sistem macOS"),
                isActive: config.hideSystemProcesses
            ) {
                withAnimation(.easeOut(duration: 0.14)) {
                    config.hideSystemProcesses.toggle()
                }
            }
        }
    }

    private var flatListHeight: CGFloat {
        let content = CGFloat(visiblePorts.count) * 33
        return min(content, PortsUI.listMaxHeight)
    }

    private var treeListHeight: CGFloat {
        let content = processGroups.reduce(CGFloat(0)) { partial, group in
            let chipRows = CGFloat((group.ports.count + 1) / 2)
            return partial + 26 + chipRows * 27 + 14
        }
        return min(content, PortsUI.listMaxHeight)
    }

    private var listHeight: CGFloat {
        isTreeView ? treeListHeight : flatListHeight
    }

    private var listScrolls: Bool {
        (isTreeView ? treeListHeight : flatListHeight) >= PortsUI.listMaxHeight
    }

    @ViewBuilder
    private var localList: some View {
        if controller.isScanningPorts && controller.localPorts.isEmpty {
            HStack(spacing: 7) {
                ProgressView()
                    .controlSize(.small)
                Text(lang.t("Scanning listening ports…", id: "Memindai port yang mendengarkan…"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else if controller.localPorts.isEmpty {
            portListEmptyState(
                symbol: "network.slash",
                message: lang.t("No listening ports found", id: "Tidak ada port yang mendengarkan")
            )
        } else if visiblePorts.isEmpty {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                portListEmptyState(
                    symbol: "eye.slash",
                    message: lang.t(
                        "All listening ports are hidden system processes",
                        id: "Semua port aktif adalah proses sistem tersembunyi"
                    )
                )
            } else {
                portListEmptyState(
                    symbol: "magnifyingglass",
                    message: lang.t(
                        "No ports match “\(trimmed)”",
                        id: "Tidak ada port yang cocok “\(trimmed)”"
                    )
                )
            }
        } else {
            let tunnels = quickTunnelsByPort
            let groups = isTreeView ? processGroups : []
            ScrollView(.vertical, showsIndicators: listScrolls) {
                if isTreeView {
                    VStack(spacing: 8) {
                        ForEach(groups) { group in
                            processGroupBlock(group, tunnels: tunnels)
                        }
                    }
                    .padding(.vertical, 2)
                } else {
                    VStack(spacing: 3) {
                        ForEach(visiblePorts) { port in
                            portRow(port, tunnels: tunnels)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .frame(height: listHeight)
        }
    }

    private func portListEmptyState(symbol: String, message: String) -> some View {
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

    // MARK: - Flat Row

    private func portRow(_ port: ListeningPort, tunnels: [Int: CloudflareQuickTunnel]) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(PortsUI.emerald)
                .frame(width: 6, height: 6)
                .shadow(color: PortsUI.emerald.opacity(0.5), radius: 2)

            Text(":\(port.port)")
                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(port.processName)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.86))
                .lineLimit(1)
                .truncationMode(.tail)

            if let tunnel = tunnels[port.port] {
                Image(systemName: "cloud.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(accent)
                    .help(
                        tunnel.publicURL
                            ?? lang.t("Cloudflare tunnel active", id: "Tunnel Cloudflare aktif")
                    )
            }

            Spacer(minLength: 2)

            Text("PID \(port.pid)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            portActions(port, tunnel: tunnels[port.port])
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }

    private func portActions(_ port: ListeningPort, tunnel: CloudflareQuickTunnel?) -> some View {
        let protected = isProtected(port)

        return HStack(spacing: 1) {
            PortsIconButton(
                symbol: "arrow.up.right.square",
                tint: .secondary,
                help: lang.t("Open in browser", id: "Buka di browser")
            ) {
                openInBrowser(port.localURLString)
            }

            PortsIconButton(
                symbol: tunnel == nil ? "cloud" : "cloud.fill",
                tint: tunnel == nil ? .secondary : accent,
                help: tunnel == nil
                    ? lang.t("Expose via Cloudflare tunnel", id: "Ekspos lewat tunnel Cloudflare")
                    : lang.t("Copy public tunnel URL", id: "Salin URL tunnel publik"),
                isActive: tunnel != nil
            ) {
                if let tunnel, let url = tunnel.publicURL {
                    copyToPasteboard(url, key: "tunnel:\(port.id)")
                    withAnimation(.easeOut(duration: 0.14)) { mode = .cloudflare }
                } else if tunnel != nil {
                    withAnimation(.easeOut(duration: 0.14)) { mode = .cloudflare }
                } else {
                    Task {
                        await controller.startQuickTunnel(port: port.port, scheme: config.defaultTunnelScheme)
                    }
                    withAnimation(.easeOut(duration: 0.14)) { mode = .cloudflare }
                }
            }

            PortsIconButton(
                symbol: "xmark.circle.fill",
                tint: PortsUI.coral,
                help: protected
                    ? lang.t("Protected", id: "Dilindungi")
                    : lang.t("Kill process \(port.processName)", id: "Hentikan proses \(port.processName)"),
                isDestructive: true,
                isBusy: controller.killingPIDs.contains(port.pid),
                isDisabled: protected
            ) {
                Task { await controller.killPort(port) }
            }
        }
    }

    // MARK: - Tree View

    private func processGroupBlock(_ group: PortProcessGroup, tunnels: [Int: CloudflareQuickTunnel]) -> some View {
        let protected = group.isSystemOrProtected || group.pid == ownProcessID

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                        .frame(width: 20, height: 20)
                    Image(systemName: "cpu")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }

                Text(group.processName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("PID \(group.pid)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)

                Text("\(group.ports.count)")
                    .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(0.08))
                    )

                Spacer(minLength: 2)

                PortsIconButton(
                    symbol: "xmark.circle.fill",
                    tint: PortsUI.coral,
                    help: protected
                        ? lang.t("Protected", id: "Dilindungi")
                        : lang.t("Kill process \(group.processName)", id: "Hentikan proses \(group.processName)"),
                    isDestructive: true,
                    isBusy: controller.killingPIDs.contains(group.pid),
                    isDisabled: protected
                ) {
                    Task { await controller.killProcess(pid: group.pid) }
                }
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6),
                ],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(group.ports) { port in
                    portChip(port, tunnel: tunnels[port.port])
                }
            }
            .padding(.leading, 8)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.75)
        )
    }

    private func portChip(_ port: ListeningPort, tunnel: CloudflareQuickTunnel?) -> some View {
        return HStack(spacing: 4) {
            Text(":\(port.port)")
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary.opacity(0.9))
                .lineLimit(1)

            Spacer(minLength: 1)

            Button {
                openInBrowser(port.localURLString)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lang.t("Open port \(port.port) in browser", id: "Buka port \(port.port) di browser"))
            .help(lang.t("Open in browser", id: "Buka di browser"))

            Button {
                if tunnel == nil {
                    Task {
                        await controller.startQuickTunnel(port: port.port, scheme: config.defaultTunnelScheme)
                    }
                    withAnimation(.easeOut(duration: 0.14)) { mode = .cloudflare }
                } else if let url = tunnel?.publicURL {
                    copyToPasteboard(url, key: "tunnel:\(port.id)")
                } else {
                    withAnimation(.easeOut(duration: 0.14)) { mode = .cloudflare }
                }
            } label: {
                let isCopied = copiedKey == "tunnel:\(port.id)"
                Image(systemName: isCopied ? "checkmark" : (tunnel == nil ? "cloud" : "cloud.fill"))
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(
                        isCopied
                            ? AnyShapeStyle(PortsUI.emerald)
                            : (tunnel == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(accent))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lang.t("Cloudflare tunnel for port \(port.port)", id: "Tunnel Cloudflare untuk port \(port.port)"))
            .help(
                tunnel == nil
                    ? lang.t("Expose via Cloudflare tunnel", id: "Ekspos lewat tunnel Cloudflare")
                    : lang.t("Copy public tunnel URL", id: "Salin URL tunnel publik")
            )
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4.5)
        .frame(height: 24)
        .background(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .stroke(
                    tunnel == nil ? Color.primary.opacity(0.08) : accent.opacity(0.34),
                    lineWidth: 0.75
                )
        )
    }

    // MARK: - Bottom Action Strip

    private var bottomActionStrip: some View {
        Group {
            if confirmingKillAll {
                HStack(spacing: 5) {
                    Text(
                        lang.t(
                            "Kill \(killablePIDCount) apps?",
                            id: "Hentikan \(killablePIDCount) aplikasi?"
                        )
                    )
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(PortsUI.coral)
                    .lineLimit(1)

                    Spacer(minLength: 2)

                    PortsActionButton(
                        title: lang.t("Cancel", id: "Batal"),
                        systemImage: nil,
                        hint: nil,
                        isActive: false,
                        isDestructive: false,
                        isBusy: false,
                        isDisabled: false
                    ) {
                        confirmKillAll(show: false)
                    }

                    PortsActionButton(
                        title: lang.t("Kill", id: "Hentikan"),
                        systemImage: "xmark.circle.fill",
                        hint: nil,
                        isActive: false,
                        isDestructive: true,
                        isBusy: controller.isKillingAll,
                        isDisabled: controller.isKillingAll
                    ) {
                        confirmKillAll(show: false)
                        Task { await controller.killAllUnprotected() }
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                HStack(spacing: 5) {
                    PortsActionButton(
                        title: lang.t("Refresh", id: "Muat ulang"),
                        systemImage: "arrow.clockwise",
                        hint: "⌘R",
                        isActive: false,
                        isDestructive: false,
                        isBusy: controller.isScanningPorts,
                        isDisabled: controller.isScanningPorts
                    ) {
                        Task { await controller.forceRefreshLocalPorts() }
                    }

                    PortsActionButton(
                        title: lang.t("Tree View", id: "Tampilan Pohon"),
                        systemImage: "list.bullet.indent",
                        hint: "⌘T",
                        isActive: isTreeView,
                        isDestructive: false,
                        isBusy: false,
                        isDisabled: false
                    ) {
                        withAnimation(.easeOut(duration: 0.14)) {
                            isTreeView.toggle()
                        }
                    }

                    PortsActionButton(
                        title: lang.t("Kill All", id: "Hentikan Semua"),
                        systemImage: "xmark.circle.fill",
                        hint: "⌘K",
                        isActive: false,
                        isDestructive: true,
                        isBusy: controller.isKillingAll,
                        isDisabled: killablePIDCount == 0 || controller.isKillingAll
                    ) {
                        attemptKillAll()
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.14), value: confirmingKillAll)
    }

    private func attemptKillAll() {
        guard killablePIDCount > 0, !controller.isKillingAll else { return }
        guard config.confirmKillAll else {
            Task { await controller.killAllUnprotected() }
            return
        }
        confirmKillAll(show: true)
    }

    private func confirmKillAll(show: Bool) {
        withAnimation(.easeOut(duration: 0.14)) {
            confirmingKillAll = show
        }
    }

    @ViewBuilder
    private var shortcutButtons: some View {
        if isVisibleTab && mode == .local {
            VStack(spacing: 0) {
                Button("") {
                    Task { await controller.forceRefreshLocalPorts() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("") {
                    withAnimation(.easeOut(duration: 0.14)) { isTreeView.toggle() }
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("") {
                    attemptKillAll()
                }
                .keyboardShortcut("k", modifiers: .command)
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    // MARK: - Cloudflare Tunnels

    @ViewBuilder
    private var cloudflareBody: some View {
        if !controller.cloudflaredStatus.isInstalled {
            cloudflaredSetupCard
        } else {
            let needsScroll = controller.quickTunnels.count + controller.namedTunnels.count > 4
            VStack(alignment: .leading, spacing: 9) {
                quickTunnelLauncher

                if needsScroll {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 9) {
                            quickTunnelsSection
                            namedTunnelsSection
                        }
                        .padding(.trailing, 2)
                    }
                    .frame(height: PortsUI.listMaxHeight)
                } else {
                    quickTunnelsSection
                    namedTunnelsSection
                }
            }
        }
    }

    private var copyBrewCommand: String { "brew install cloudflared" }

    private var cloudflaredSetupCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "cloud.slash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PortsUI.amber)

                Text(lang.t("cloudflared is required", id: "cloudflared diperlukan"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                PortsIconButton(
                    symbol: "arrow.clockwise",
                    tint: .secondary,
                    help: lang.t("Re-check cloudflared", id: "Periksa ulang cloudflared"),
                    isBusy: controller.isRefreshingCloudflare,
                    isDisabled: controller.isRefreshingCloudflare
                ) {
                    Task { await controller.forceRefreshCloudflare() }
                }
            }

            Text(
                lang.t(
                    "Cloudflare Tunnels need Cloudflare's lightweight tunnel client. Install it once with Homebrew.",
                    id: "Tunnel Cloudflare perlu klien tunnel ringan dari Cloudflare. Pasang sekali lewat Homebrew."
                )
            )
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                Text(copyBrewCommand)
                    .font(.system(size: 10.5, weight: .medium).monospaced())
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    copyToPasteboard(copyBrewCommand, key: "brew")
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: copiedKey == "brew" ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9, weight: .bold))
                        Text(
                            copiedKey == "brew"
                                ? lang.t("Copied!", id: "Tersalin!")
                                : lang.t("Copy", id: "Salin")
                        )
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                    }
                    .foregroundStyle(copiedKey == "brew" ? PortsUI.emerald : .primary.opacity(0.9))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(
                                copiedKey == "brew"
                                    ? PortsUI.emerald.opacity(0.14)
                                    : Color.primary.opacity(0.09)
                            )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(lang.t("Copy Homebrew install command", id: "Salin perintah instal Homebrew"))
            }

            HStack(spacing: 6) {
                Spacer(minLength: 0)
                Button {
                    Task { await controller.forceRefreshCloudflare() }
                } label: {
                    HStack(spacing: 4) {
                        if controller.isRefreshingCloudflare {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        Text(lang.t("Re-check", id: "Periksa ulang"))
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(.primary.opacity(0.9))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(Color.primary.opacity(0.09))
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(controller.isRefreshingCloudflare)
                .help(lang.t("Look for cloudflared again", id: "Cari cloudflared lagi"))
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
    }

    private var quickTunnelPortValue: Int? {
        guard let value = Int(quickPortText), (1...65535).contains(value) else { return nil }
        return value
    }

    private var quickTunnelLauncher: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Text(":")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.tertiary)
                TextField("3000", text: $quickPortText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .frame(width: 38)
                    .onChange(of: quickPortText) { _, newValue in
                        let digits = String(newValue.filter(\.isNumber).prefix(5))
                        if digits != newValue { quickPortText = digits }
                    }
                    .onSubmit {
                        guard let port = quickTunnelPortValue else { return }
                        let scheme = activeScheme
                        Task { await controller.startQuickTunnel(port: port, scheme: scheme) }
                    }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.primary.opacity(0.1), lineWidth: 0.75)
            )

            HStack(spacing: 2) {
                ForEach(TunnelOriginScheme.allCases) { scheme in
                    PortsSchemeChip(
                        label: scheme.label,
                        isSelected: activeScheme == scheme,
                        action: {
                            withAnimation(.easeOut(duration: 0.12)) { quickScheme = scheme }
                        }
                    )
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )

            Spacer(minLength: 0)

            Button {
                guard let port = quickTunnelPortValue else { return }
                let scheme = activeScheme
                Task { await controller.startQuickTunnel(port: port, scheme: scheme) }
            } label: {
                Text(lang.t("Start", id: "Mulai"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(quickTunnelPortValue == nil ? accent.opacity(0.35) : accent)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(quickTunnelPortValue == nil)
            .help(lang.t("Start a Quick Tunnel", id: "Mulai Quick Tunnel"))
        }
    }

    @ViewBuilder
    private var quickTunnelsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(lang.t("Quick tunnels", id: "Quick tunnel"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(.secondary)
                if !controller.quickTunnels.isEmpty {
                    Text("\(controller.quickTunnels.count)")
                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            if controller.quickTunnels.isEmpty {
                Text(
                    lang.t(
                        "No active tunnels. Start one for any local port.",
                        id: "Belum ada tunnel aktif. Mulai satu untuk port lokal mana pun."
                    )
                )
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 2)
            } else {
                ForEach(controller.quickTunnels) { tunnel in
                    quickTunnelRow(tunnel)
                }
            }
        }
    }

    private func quickTunnelRow(_ tunnel: CloudflareQuickTunnel) -> some View {
        let copyKey = "quick:\(tunnel.id.uuidString)"

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(":\(tunnel.port)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(accent.opacity(0.13))
                    )

                quickTunnelStatusPill(tunnel.status)

                Spacer(minLength: 2)

                PortsIconButton(
                    symbol: copiedKey == copyKey ? "checkmark" : "doc.on.doc",
                    tint: copiedKey == copyKey ? PortsUI.emerald : .secondary,
                    help: lang.t("Copy URL", id: "Salin URL"),
                    isActive: copiedKey == copyKey,
                    isDisabled: tunnel.publicURL == nil
                ) {
                    guard let url = tunnel.publicURL else { return }
                    copyToPasteboard(url, key: copyKey)
                }

                PortsIconButton(
                    symbol: "safari",
                    tint: .secondary,
                    help: lang.t("Open in browser", id: "Buka di browser"),
                    isDisabled: tunnel.publicURL == nil
                ) {
                    guard let url = tunnel.publicURL else { return }
                    openInBrowser(url)
                }

                PortsIconButton(
                    symbol: "stop.circle.fill",
                    tint: PortsUI.coral,
                    help: lang.t("Stop tunnel", id: "Hentikan tunnel"),
                    isDestructive: true
                ) {
                    controller.stopQuickTunnel(id: tunnel.id)
                }
            }

            HStack(spacing: 4) {
                if let url = tunnel.publicURL {
                    Text(url)
                        .font(.system(size: 10, weight: .medium).monospaced())
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .onTapGesture { openInBrowser(url) }
                        .help(lang.t("Open in browser", id: "Buka di browser"))
                } else if case .failed(let message) = tunnel.status {
                    Text(message)
                        .font(.system(size: 10))
                        .foregroundStyle(PortsUI.coral)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(
                        lang.t(
                            "Waiting for trycloudflare.com address…",
                            id: "Menunggu alamat trycloudflare.com…"
                        )
                    )
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.075), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private func quickTunnelStatusPill(_ status: QuickTunnelStatus) -> some View {
        switch status {
        case .starting:
            PortsStatusPill(
                text: lang.t("Starting…", id: "Memulai…"),
                tint: PortsUI.amber,
                showsSpinner: true,
                showsDot: false
            )
        case .live:
            PortsStatusPill(
                text: lang.t("Live", id: "Aktif"),
                tint: PortsUI.emerald,
                showsSpinner: false,
                showsDot: true
            )
        case .failed:
            PortsStatusPill(
                text: lang.t("Failed", id: "Gagal"),
                tint: PortsUI.coral,
                showsSpinner: false,
                showsDot: true
            )
        }
    }

    // MARK: - Named Tunnels

    private func edgeText(for tunnel: CloudflareNamedTunnel) -> String {
        if !tunnel.connections.isEmpty {
            return lang.t(
                "Connected · \(tunnel.connections.count) edges",
                id: "Terhubung · \(tunnel.connections.count) edge"
            )
        }
        if tunnel.isManagedLocally {
            return lang.t("Connected", id: "Terhubung")
        }
        return lang.t("Offline", id: "Offline")
    }

    private var namedTunnelsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(lang.t("Named tunnels", id: "Tunnel bernama"))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(.secondary)

                Spacer(minLength: 2)

                PortsStatusPill(
                    text: controller.cloudflaredStatus.isAuthenticated
                        ? lang.t("Logged in", id: "Sudah login")
                        : lang.t("Not logged in", id: "Belum login"),
                    tint: controller.cloudflaredStatus.isAuthenticated ? PortsUI.emerald : .secondary,
                    showsSpinner: controller.isRefreshingCloudflare,
                    showsDot: true
                )

                PortsIconButton(
                    symbol: "arrow.clockwise",
                    tint: .secondary,
                    help: lang.t("Refresh tunnels", id: "Muat ulang tunnel"),
                    isBusy: controller.isRefreshingCloudflare,
                    isDisabled: controller.isRefreshingCloudflare
                ) {
                    Task { await controller.forceRefreshCloudflare() }
                }
            }

            if !controller.cloudflaredStatus.isAuthenticated {
                loginHintRow
            }

            if controller.namedTunnels.isEmpty {
                Text(
                    controller.isRefreshingCloudflare
                        ? lang.t("Loading tunnels…", id: "Memuat tunnel…")
                        : lang.t("No named tunnels found", id: "Tidak ada tunnel bernama")
                )
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .padding(.vertical, 2)
            } else {
                ForEach(controller.namedTunnels) { tunnel in
                    namedTunnelRow(tunnel)
                }
            }
        }
    }

    private var loginHintRow: some View {
        HStack(spacing: 5) {
            Image(systemName: "terminal")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)

            Text(lang.t("Run: ", id: "Jalankan: ") + "cloudflared tunnel login")
                .font(.system(size: 10, weight: .medium).monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 2)

            PortsIconButton(
                symbol: copiedKey == "login" ? "checkmark" : "doc.on.doc",
                tint: copiedKey == "login" ? PortsUI.emerald : .secondary,
                help: lang.t("Copy login command", id: "Salin perintah login")
            ) {
                copyToPasteboard("cloudflared tunnel login", key: "login")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4.5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
    }

    private func namedTunnelRow(_ tunnel: CloudflareNamedTunnel) -> some View {
        let isStarting = controller.startingNamedTunnels.contains(tunnel.name)
        let isConnected = tunnel.isConnected

        return HStack(spacing: 7) {
            Image(systemName: isConnected ? "cloud.fill" : "cloud")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isConnected ? accent : .secondary)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(tunnel.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Circle()
                        .fill(isConnected ? PortsUI.emerald : Color.primary.opacity(0.16))
                        .frame(width: 5, height: 5)

                    Text(edgeText(for: tunnel))
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(isConnected ? .secondary : .tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 2)

            if isStarting {
                ProgressView()
                    .controlSize(.mini)
            }

            namedTunnelActionButton(tunnel, isConnected: isConnected)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.075), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private func namedTunnelActionButton(_ tunnel: CloudflareNamedTunnel, isConnected: Bool) -> some View {
        let isStarting = controller.startingNamedTunnels.contains(tunnel.name)

        if !tunnel.isManagedLocally && !tunnel.connections.isEmpty {
            // Connected externally (e.g., remote server or daemon); Floew does not own its PID.
            PortsStatusPill(
                text: lang.t("Remote", id: "Remote"),
                tint: PortsUI.emerald,
                showsSpinner: false,
                showsDot: true
            )
            .help(
                lang.t(
                    "Running externally on another host or daemon",
                    id: "Berjalan eksternal di server atau daemon lain"
                )
            )
        } else {
            let isLocal = tunnel.isManagedLocally
            Button {
                if isLocal {
                    controller.stopNamedTunnel(name: tunnel.name)
                } else {
                    Task { await controller.startNamedTunnel(name: tunnel.name) }
                }
            } label: {
                Text(
                    isLocal
                        ? lang.t("Stop", id: "Hentikan")
                        : lang.t("Run", id: "Jalankan")
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isLocal ? PortsUI.coral : accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(
                            isLocal
                                ? PortsUI.coral.opacity(0.12)
                                : accent.opacity(0.13)
                        )
                )
                .overlay(
                    Capsule()
                        .stroke(
                            isLocal
                                ? PortsUI.coral.opacity(0.28)
                                : accent.opacity(0.3),
                            lineWidth: 0.75
                        )
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isStarting)
            .opacity(isStarting ? 0.55 : 1)
            .help(
                isLocal
                    ? lang.t("Stop tunnel \(tunnel.name)", id: "Hentikan tunnel \(tunnel.name)")
                    : lang.t("Run tunnel \(tunnel.name)", id: "Jalankan tunnel \(tunnel.name)")
            )
        }
    }

    // MARK: - Error Banner & Footer

    private func errorBanner(message: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(PortsUI.coral)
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
                .fill(PortsUI.coral.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(PortsUI.coral.opacity(0.28), lineWidth: 0.75)
        )
    }

    private var settingsFooterButton: some View {
        Button(action: onOpenSettings) {
            HStack {
                Text(lang.t("Ports & Tunnels settings", id: "Pengaturan Port & Tunnel"))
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
        .accessibilityLabel(lang.t("Open Ports & Tunnels settings", id: "Buka Pengaturan Port & Tunnel"))
    }

    private var popoverDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.75)
    }

    // MARK: - Clipboard & Links

    private func copyToPasteboard(_ text: String, key: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        withAnimation(.easeOut(duration: 0.12)) { copiedKey = key }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            if copiedKey == key {
                withAnimation(.easeOut(duration: 0.16)) { copiedKey = nil }
            }
        }
    }

    private func openInBrowser(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}

// MARK: - Popover Subcomponents

private struct PortsModeSegment: View {
    let title: String
    let badgeText: String?
    let badgeTint: Color
    let showsDot: Bool
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)

                if let badgeText {
                    HStack(spacing: 3) {
                        if showsDot {
                            Circle()
                                .fill(isSelected ? Color.white.opacity(0.85) : badgeTint)
                                .frame(width: 5, height: 5)
                        }
                        Text(badgeText)
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Color.white.opacity(0.92) : badgeTint)
                    .padding(.horizontal, 5)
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
                            .fill(PortsUI.accent)
                            .matchedGeometryEffect(id: "portsModePill", in: namespace)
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

private struct PortsIconButton: View {
    let symbol: String
    let tint: Color
    let help: String
    var isDestructive: Bool = false
    var isActive: Bool = false
    var isBusy: Bool = false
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

                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(
                            isDisabled
                                ? AnyShapeStyle(Color.secondary.opacity(0.45))
                                : AnyShapeStyle(isActive ? tint : (isDestructive ? tint : Color.secondary))
                        )
                }
            }
            .frame(width: 22, height: 22)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || isBusy)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct PortsActionButton: View {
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
                    .minimumScaleFactor(0.85)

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
        if isDestructive { return PortsUI.coral }
        return .primary.opacity(0.88)
    }

    private var backgroundColor: Color {
        if isActive { return PortsUI.accent }
        if isDestructive {
            return PortsUI.coral.opacity(isHovering && !isDisabled ? 0.2 : 0.12)
        }
        return Color.primary.opacity(isHovering && !isDisabled ? 0.13 : 0.07)
    }

    private var borderColor: Color {
        if isActive { return Color.white.opacity(0.2) }
        if isDestructive { return PortsUI.coral.opacity(0.3) }
        return Color.primary.opacity(isHovering && !isDisabled ? 0.15 : 0.09)
    }
}

private struct PortsStatusPill: View {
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
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(tint.opacity(0.13))
        )
        .overlay(
            Capsule()
                .stroke(tint.opacity(0.26), lineWidth: 0.75)
        )
    }
}

private struct PortsSchemeChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(isSelected ? .white : .primary.opacity(0.78))
                .padding(.horizontal, 6)
                .padding(.vertical, 3.5)
                .background(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(
                            isSelected
                                ? PortsUI.accent
                                : Color.primary.opacity(isHovering ? 0.08 : 0)
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
    }
}
