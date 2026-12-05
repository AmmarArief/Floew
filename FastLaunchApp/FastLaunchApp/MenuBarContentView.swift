import SwiftUI
import AppKit
import FastLaunchCore

struct MenuBarContentView: View {
    private static let repositoryURL = URL(string: "https://github.com/AmmarArief/FastLaunch")!

    private enum MenuTab: String, CaseIterable, Identifiable {
        case layouts
        case workspaces
        case triggers
        case controls

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .layouts:    return "rectangle.3.group"
            case .workspaces: return "bolt.fill"
            case .triggers:   return "calendar.badge.clock"
            case .controls:   return "slider.horizontal.3"
            }
        }

        var tooltip: String {
            switch self {
            case .layouts:    return "Layouts"
            case .workspaces: return "Workspaces"
            case .triggers:   return "Auto-Triggers"
            case .controls:   return "Controls"
            }
        }

        var sectionTitle: String {
            switch self {
            case .layouts:    return "LAYOUTS"
            case .workspaces: return "WORKSPACES"
            case .triggers:   return "AUTO-TRIGGERS"
            case .controls:   return "CONTROLS"
            }
        }
    }

    // Observe stores & coordinator directly rather than via @EnvironmentObject.
    // MenuBarExtra's window content does not reliably re-subscribe to @Published
    // changes from environment objects.
    @ObservedObject var coordinator: Coordinator
    @EnvironmentObject var appDelegate: AppDelegate
    @EnvironmentObject var updateChecker: UpdateChecker
    @EnvironmentObject var updateInstaller: UpdateInstaller
    @ObservedObject var workspaceStore: WorkspaceStoreViewModel
    @ObservedObject var layoutStore: LayoutStoreViewModel
    @ObservedObject var settingsStore: SettingsStoreViewModel
    @ObservedObject var starPrompt: StarPromptTracker

    @State private var selectedTab: MenuTab = .layouts
    @State private var showLayoutOptions: Bool = false
    @State private var panelWindow: NSWindow?
    @Namespace private var tabIndicatorNS

    var body: some View {
        Group {
            if coordinator.permissionGranted {
                grantedPanel
            } else {
                ungrantedPanel
            }
        }
        .frame(width: 344)
        .background(PanelWindowAccessor(window: $panelWindow))
        .onExitCommand { closePanel() }
    }

    // MARK: - Granted Panel

    @ViewBuilder
    private var grantedPanel: some View {
        let _ = coordinator.layoutListVersion

        VStack(alignment: .leading, spacing: 12) {
            brandHeader

            tabBar

            if let version = updateChecker.availableVersion,
               let releaseURL = updateChecker.releasePageURL {
                updateBanner(version: version, releaseURL: releaseURL)
            }

            if starPrompt.shouldPrompt {
                starPromptBanner
            }

            Text(selectedTab.sectionTitle)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
                .padding(.top, 2)

            Group {
                switch selectedTab {
                case .layouts:    layoutsCard
                case .workspaces: workspacesCard
                case .triggers:   triggersCard
                case .controls:   controlsCard
                }
            }

            bottomActionBar
        }
        .padding(14)
    }

    // MARK: - Brand Header & Segmented Tab Bar

    private var brandHeader: some View {
        HStack {
            Spacer()
            FastLaunchBrandMark()
                .frame(width: 30, height: 30)
                .foregroundStyle(.primary)
                .accessibilityLabel("FastLaunch")
            Spacer()
        }
        .padding(.top, 2)
        .padding(.bottom, 2)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(MenuTab.allCases) { tab in
                TabBarIconButton(
                    systemName: tab.icon,
                    tooltip: tab.tooltip,
                    isSelected: selectedTab == tab,
                    namespace: tabIndicatorNS
                ) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selectedTab = tab
                    }
                }
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    // MARK: - Tab 1: Layouts

    private var layoutsCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tilingStatusHeadline)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Toggle("", isOn: tilingActiveBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(.accentColor)
                }

                layoutChipsSection

                Text("Click a layout to tile windows. Press hotkeys anytime.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showLayoutOptions.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(showLayoutOptions ? 90 : 0))
                        Text("Options")
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(.primary.opacity(0.85))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showLayoutOptions {
                    VStack(spacing: 10) {
                        compactToggleRow(
                            title: "Smooth animations",
                            subtitle: "\(settingsStore.animation.durationMs) ms",
                            isOn: animationEnabledBinding
                        )
                        compactToggleRow(
                            title: "Reserve Dock space",
                            subtitle: "Keep bottom gap on all displays",
                            isOn: dockReserveBinding
                        )
                    }
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                CardDivider()

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Drag-to-swap windows")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("Drag tiled windows to swap slots or resize seams")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Toggle("", isOn: dragSwapEnabledBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(.accentColor)
                }
            }
        }
    }

    @ViewBuilder
    private var layoutChipsSection: some View {
        let columns = [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]

        let grid = LazyVGrid(columns: columns, spacing: 8) {
            ForEach(layoutStore.layouts) { layout in
                let isActive = !coordinator.freeMode && coordinator.activeLayoutID == layout.id
                LayoutChipButton(
                    layout: layout,
                    isSelected: isActive,
                    isDisabled: coordinator.freeMode
                ) {
                    coordinator.applyLayout(layout)
                }
            }
        }

        if layoutStore.layouts.count > 8 {
            ScrollView(.vertical, showsIndicators: false) {
                grid
                    .padding(.vertical, 1)
            }
            .frame(maxHeight: 196)
        } else {
            grid
        }
    }

    private var tilingStatusHeadline: String {
        if coordinator.freeMode {
            return "Paused (Free Mode)"
        }
        if let activeID = coordinator.activeLayoutID,
           let active = layoutStore.layouts.first(where: { $0.id == activeID }) {
            return "Active · \(active.name)"
        }
        return "Active until you turn it off"
    }

    // MARK: - Tab 2: Workspaces

    private var workspacesCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    Text(activeWorkspaceHeadline)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(workspaceStore.workspaces.count)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(Color.primary.opacity(0.08))
                        )
                }

                if workspaceStore.workspaces.isEmpty {
                    VStack(spacing: 8) {
                        Text("No workspaces yet")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Bundle pinned apps, a window layout, and Focus mode into one click.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                } else {
                    let list = VStack(spacing: 7) {
                        ForEach(workspaceStore.workspaces) { workspace in
                            let isActive = !coordinator.freeMode && workspaceStore.activeWorkspaceID == workspace.id
                            let layout = layoutStore.layouts.first(where: { $0.id == workspace.layoutID })
                            WorkspaceChipRow(
                                workspace: workspace,
                                layout: layout,
                                isSelected: isActive,
                                isDisabled: coordinator.freeMode
                            ) {
                                activate(workspace: workspace)
                            }
                        }
                    }

                    if workspaceStore.workspaces.count > 5 {
                        ScrollView(.vertical, showsIndicators: false) {
                            list
                        }
                        .frame(maxHeight: 224)
                    } else {
                        list
                    }
                }

                Text("Click a workspace to launch its apps, apply its layout & Focus mode.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                CardDivider()

                Button {
                    closePanel()
                    appDelegate.openSettings()
                } label: {
                    HStack {
                        Text("Manage workspaces in Settings")
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary.opacity(0.9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var activeWorkspaceHeadline: String {
        if coordinator.freeMode {
            return "Workspaces paused (Free Mode)"
        }
        if let activeID = workspaceStore.activeWorkspaceID,
           let ws = workspaceStore.workspaces.first(where: { $0.id == activeID }) {
            return "Active · \(ws.name)"
        }
        return "Select a workspace to launch"
    }

    // MARK: - Tab 3: Auto-Triggers

    private struct TriggerItem: Identifiable {
        let id: String
        let workspaceName: String
        let icon: String
        let title: String
        let detail: String
    }

    private var configuredTriggers: [TriggerItem] {
        var items: [TriggerItem] = []
        for ws in workspaceStore.workspaces {
            for (idx, trigger) in ws.triggers.enumerated() {
                switch trigger {
                case .manual:
                    continue
                case .monitorConnect(let display):
                    items.append(TriggerItem(
                        id: "\(ws.id)-mc-\(idx)",
                        workspaceName: ws.name,
                        icon: "display",
                        title: "Monitor connected",
                        detail: display.isEmpty ? "Any external display" : display
                    ))
                case .monitorDisconnect(let display):
                    items.append(TriggerItem(
                        id: "\(ws.id)-md-\(idx)",
                        workspaceName: ws.name,
                        icon: "laptopcomputer",
                        title: "Monitor disconnected",
                        detail: display.isEmpty ? "Any external display" : display
                    ))
                case .timeOfDay(_, let hour, let minute):
                    items.append(TriggerItem(
                        id: "\(ws.id)-t-\(idx)",
                        workspaceName: ws.name,
                        icon: "clock",
                        title: String(format: "%02d:%02d schedule", hour, minute),
                        detail: "Scheduled activation"
                    ))
                case .calendarEvent(let keyword):
                    items.append(TriggerItem(
                        id: "\(ws.id)-c-\(idx)",
                        workspaceName: ws.name,
                        icon: "calendar",
                        title: "Calendar event",
                        detail: keyword.isEmpty ? "Any event" : "Contains \"\(keyword)\""
                    ))
                }
            }
        }
        return items
    }

    private var triggersCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(coordinator.freeMode ? "Auto-triggers paused" : "Auto-triggers armed")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    Toggle("", isOn: tilingActiveBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(.accentColor)
                }

                let triggers = configuredTriggers
                if triggers.isEmpty {
                    VStack(spacing: 6) {
                        Text("No auto-triggers configured")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Automatically switch Workspaces when connecting a monitor, hitting a schedule, or starting a calendar event.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                } else {
                    VStack(spacing: 7) {
                        ForEach(triggers) { item in
                            HStack(spacing: 10) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                    Text(item.detail)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(item.workspaceName)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.primary.opacity(0.85))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(Color.primary.opacity(0.08))
                                    )
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                        }
                    }
                }

                CardDivider()

                Button {
                    closePanel()
                    appDelegate.openSettings()
                } label: {
                    HStack {
                        Text("Configure triggers in Settings")
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary.opacity(0.9))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab 4: Controls

    private var controlsCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 12) {
                compactToggleRow(
                    title: "Free Mode",
                    subtitle: "Pause hotkeys, tiling & auto-triggers",
                    isOn: $coordinator.freeMode
                )

                CardDivider()

                VStack(alignment: .leading, spacing: 8) {
                    compactToggleRow(
                        title: "Smooth animations",
                        subtitle: "Animate windows smoothly into slots",
                        isOn: animationEnabledBinding
                    )

                    if settingsStore.animation.enabled {
                        HStack(spacing: 6) {
                            ForEach([150, 250, 350, 450], id: \.self) { ms in
                                let selected = settingsStore.animation.durationMs == ms
                                Button {
                                    let current = settingsStore.animation
                                    try? settingsStore.store.setAnimation(
                                        AnimationConfig(enabled: true, durationMs: ms, easing: current.easing)
                                    )
                                } label: {
                                    Text("\(ms)ms")
                                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .foregroundStyle(selected ? .white : .primary.opacity(0.85))
                                        .background(
                                            Capsule()
                                                .fill(selected ? Color.accentColor : Color.primary.opacity(0.08))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                CardDivider()

                compactToggleRow(
                    title: "Drag-to-swap & seam resize",
                    subtitle: "Rearrange tiled windows with your mouse",
                    isOn: dragSwapEnabledBinding
                )

                CardDivider()

                compactToggleRow(
                    title: "Reserve Dock space",
                    subtitle: "Reserve Dock margin across all displays",
                    isOn: dockReserveBinding
                )
            }
        }
    }

    // MARK: - Bottom Bar & Banners

    private var bottomActionBar: some View {
        HStack(spacing: 8) {
            FooterPillButton(title: "Settings", systemName: "gearshape") {
                closePanel()
                appDelegate.openSettings()
            }
            .keyboardShortcut(",")

            FooterPillButton(title: "Quit", systemName: "power") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }

    private func updateBanner(version: String, releaseURL: URL) -> some View {
        Button {
            closePanel()
            handleUpdateClick(version: version, releaseURL: releaseURL)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white)
                Text(String(format: String(localized: "menu.update.available"), version))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor)
            )
        }
        .buttonStyle(.plain)
    }

    private var starPromptBanner: some View {
        HStack(spacing: 8) {
            Button {
                starPrompt.resolve(.starred)
                NSWorkspace.shared.open(Self.repositoryURL)
                closePanel()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.yellow)
                    Text("menu.star_prompt")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                starPrompt.resolve(.dismissed)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("menu.star_prompt.dismiss"))
            .help(Text("menu.star_prompt.dismiss"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    // MARK: - Ungranted Panel

    private var ungrantedPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            brandHeader

            Text("SETUP REQUIRED")
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            PanelCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Accessibility access required")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("FastLaunch needs macOS Accessibility permission to snap, resize, and organize your windows.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        closePanel()
                        coordinator.openOnboarding()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Grant Accessibility")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.accentColor)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            FooterPillButton(title: "Quit", systemName: "power") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(14)
    }

    // MARK: - Helpers & Bindings

    private func compactToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(.accentColor)
        }
    }

    private var tilingActiveBinding: Binding<Bool> {
        Binding(
            get: { !coordinator.freeMode },
            set: { coordinator.freeMode = !$0 }
        )
    }

    private var animationEnabledBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.animation.enabled },
            set: { enabled in
                let c = settingsStore.animation
                try? settingsStore.store.setAnimation(
                    AnimationConfig(enabled: enabled, durationMs: c.durationMs, easing: c.easing)
                )
            }
        )
    }

    private var dragSwapEnabledBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.dragSwap.enabled },
            set: { enabled in
                let c = settingsStore.dragSwap
                try? settingsStore.store.setDragSwap(
                    DragSwapConfig(enabled: enabled, distanceThresholdPt: c.distanceThresholdPt)
                )
            }
        )
    }

    private var dockReserveBinding: Binding<Bool> {
        Binding(
            get: { settingsStore.dockReserveAllDisplays },
            set: { try? settingsStore.store.setDockReserveAllDisplays($0) }
        )
    }

    private func closePanel() {
        panelWindow?.orderOut(nil)
    }

    private func handleUpdateClick(version: String, releaseURL: URL) {
        guard let dmgURL = updateChecker.dmgURL else {
            NSWorkspace.shared.open(releaseURL)
            return
        }
        let alert = NSAlert()
        alert.messageText = String(
            format: String(localized: "update.install.alert.title"),
            version
        )
        alert.informativeText = String(localized: "update.install.alert.body")
        alert.alertStyle = .informational
        alert.addButton(withTitle: String(localized: "update.install.alert.install_and_restart"))
        alert.addButton(withTitle: String(localized: "update.install.alert.release_notes"))
        alert.addButton(withTitle: String(localized: "update.install.alert.later"))
        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            Task { @MainActor in
                await updateInstaller.install(dmgURL: dmgURL, version: version)
            }
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(releaseURL)
        default:
            break
        }
    }

    private func activate(workspace: Workspace) {
        let id = workspace.id
        Task { @MainActor in
            await coordinator.applyWorkspace(id: id)
        }
    }
}

// MARK: - Subcomponents

private struct PanelCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
    }
}

private struct CardDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.75)
    }
}

private struct TabBarIconButton: View {
    let systemName: String
    let tooltip: String
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.opacity(0.24))
                        .matchedGeometryEffect(id: "activeTab", in: namespace)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                }

                Image(systemName: systemName)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.65))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(tooltip)
        .accessibilityLabel(tooltip)
        .onHover { hovering = $0 }
    }
}

private struct LayoutChipButton: View {
    let layout: CustomLayout
    let isSelected: Bool
    let isDisabled: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                LayoutThumbnail(
                    layout: layout,
                    size: CGSize(width: 20, height: 13),
                    tint: isSelected ? .white : Color.accentColor.opacity(0.85)
                )

                Text(layout.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 2)

                if let hotkey = layout.hotkey {
                    Text(hotkey.displayString)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(isSelected ? .white.opacity(0.82) : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        isSelected ? Color.white.opacity(0.15) : Color.primary.opacity(0.06),
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering = $0 }
    }

    private var backgroundColor: Color {
        if isSelected {
            return Color.accentColor
        }
        return hovering && !isDisabled
            ? Color.primary.opacity(0.14)
            : Color.primary.opacity(0.08)
    }
}

private struct WorkspaceChipRow: View {
    let workspace: Workspace
    let layout: CustomLayout?
    let isSelected: Bool
    let isDisabled: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let layout {
                    LayoutThumbnail(
                        layout: layout,
                        size: CGSize(width: 24, height: 16),
                        tint: isSelected ? .white : Color.accentColor.opacity(0.85)
                    )
                } else {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.red.opacity(0.35))
                        .frame(width: 24, height: 16)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(workspace.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : .primary)
                        .lineLimit(1)

                    if let subtitle = metadataLine {
                        Text(subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(isSelected ? .white.opacity(0.82) : .secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if let chord = workspace.hotkey {
                    Text(chord.displayString)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        isSelected ? Color.white.opacity(0.15) : Color.primary.opacity(0.06),
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering = $0 }
    }

    private var metadataLine: String? {
        var parts: [String] = []
        let appCount = Set(workspace.pinnedApps + workspace.appsToLaunch).count
        if appCount > 0 {
            parts.append("\(appCount) \(appCount == 1 ? "app" : "apps")")
        }
        if let layout {
            parts.append(layout.name)
        }
        let autoTriggers = workspace.triggers.filter { $0 != .manual }.count
        if autoTriggers > 0 {
            parts.append("\(autoTriggers) \(autoTriggers == 1 ? "trigger" : "triggers")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var backgroundColor: Color {
        if isSelected {
            return Color.accentColor
        }
        return hovering && !isDisabled
            ? Color.primary.opacity(0.14)
            : Color.primary.opacity(0.08)
    }
}

private struct FooterPillButton: View {
    let title: String
    let systemName: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemName)
                    .font(.system(size: 12.5, weight: .medium))
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(.primary.opacity(0.9))
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Crisp geometric FastLaunch F-Tiles vector mark matching the app icon.
private struct FastLaunchBrandMark: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 256.0
            let tx = (size.width - 256.0 * s) / 2.0
            let ty = (size.height - 256.0 * s) / 2.0

            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: tx + x * s, y: ty + y * s)
            }

            // Left vertical pane (spine of F)
            let spine = Path(
                roundedRect: CGRect(x: tx + 44 * s, y: ty + 42 * s, width: 58 * s, height: 172 * s),
                cornerRadius: 14 * s,
                style: .continuous
            )
            ctx.fill(spine, with: .foreground)

            // Slanted 60-deg velocity blade helper
            func bladePath(xL: CGFloat, y0: CGFloat, y1: CGFloat, xTR: CGFloat) -> Path {
                let tan60: CGFloat = 1.7320508
                let xBR = xTR - (y1 - y0) / tan60
                let rL: CGFloat = 14 * s
                let rTR: CGFloat = 9 * s
                let rBR: CGFloat = 14 * s

                var p = Path()
                p.move(to: pt(xL + 14, y0))
                p.addArc(tangent1End: pt(xTR, y0), tangent2End: pt(xBR, y1), radius: rTR)
                p.addArc(tangent1End: pt(xBR, y1), tangent2End: pt(xL, y1), radius: rBR)
                p.addArc(tangent1End: pt(xL, y1), tangent2End: pt(xL, y0), radius: rL)
                p.addArc(tangent1End: pt(xL, y0), tangent2End: pt(xTR, y0), radius: rL)
                p.closeSubpath()
                return p
            }

            ctx.fill(bladePath(xL: 120, y0: 42, y1: 98, xTR: 218), with: .foreground)
            ctx.fill(bladePath(xL: 120, y0: 116, y1: 168, xTR: 192), with: .foreground)
        }
    }
}

/// Grabs the NSWindow hosting the panel content so actions can dismiss it.
private struct PanelWindowAccessor: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { window = view.window }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { window = nsView.window }
    }
}
