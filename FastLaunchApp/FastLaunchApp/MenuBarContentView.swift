import SwiftUI
import AppKit
import FastLaunchCore

struct MenuBarContentView: View {
    private static let repositoryURL = URL(string: "https://github.com/AmmarArief/FastLaunch")!

    /// High-contrast cobalt accent for solid active pills (keeps WCAG AA >5.5:1 with white text).
    fileprivate static let activePillBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    private enum MenuTab: String, CaseIterable, Identifiable {
        case fastLaunch
        case layouts
        case triggers
        case controls

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .fastLaunch: return "bolt.fill"
            case .layouts:    return "rectangle.3.group"
            case .triggers:   return "calendar.badge.clock"
            case .controls:   return "slider.horizontal.3"
            }
        }

        var tooltip: String {
            switch self {
            case .fastLaunch: return "FastLaunch"
            case .layouts:    return "Layouts"
            case .triggers:   return "Auto-Triggers"
            case .controls:   return "Controls"
            }
        }

        var sectionTitle: String {
            switch self {
            case .fastLaunch: return "FASTLAUNCH"
            case .layouts:    return "LAYOUTS"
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

    @State private var selectedTab: MenuTab = .fastLaunch
    @State private var inspectedPresetID: UUID?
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
        .frame(width: 296)
        .background(PanelWindowAccessor(window: $panelWindow))
        .onExitCommand { closePanel() }
    }

    // MARK: - Granted Panel

    @ViewBuilder
    private var grantedPanel: some View {
        let _ = coordinator.layoutListVersion

        VStack(alignment: .leading, spacing: 9) {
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
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
                .padding(.top, 1)

            Group {
                switch selectedTab {
                case .fastLaunch: fastLaunchCard
                case .layouts:    layoutsCard
                case .triggers:   triggersCard
                case .controls:   controlsCard
                }
            }

            bottomActionBar
        }
        .padding(11)
    }

    // MARK: - Brand Header & Segmented Tab Bar

    private var brandHeader: some View {
        HStack {
            Spacer()
            FastLaunchBrandMarkShape()
                .fill(Color.primary)
                .frame(width: 22, height: 22)
                .accessibilityLabel("FastLaunch")
            Spacer()
        }
        .padding(.top, 2)
        .padding(.bottom, 1)
    }

    private var tabBar: some View {
        HStack(spacing: 3) {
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
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    // MARK: - Tab 1 (Default): FastLaunch

    private var sortedPresets: [Workspace] {
        Workspace.sortedWithPinnedFirst(workspaceStore.workspaces)
    }

    private var focusedPreset: Workspace? {
        if let id = inspectedPresetID,
           let match = sortedPresets.first(where: { $0.id == id }) {
            return match
        }
        if let activeID = workspaceStore.activeWorkspaceID,
           let active = sortedPresets.first(where: { $0.id == activeID }) {
            return active
        }
        return sortedPresets.first
    }

    private var fastLaunchCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text(fastLaunchHeadline)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Toggle("", isOn: tilingActiveBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(Self.activePillBlue)
                }

                if workspaceStore.workspaces.isEmpty {
                    VStack(spacing: 6) {
                        Text("No FastLaunch presets yet")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Bundle apps, a window layout, and Focus mode into one click.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                } else {
                    let presets = sortedPresets
                    let presetList = VStack(spacing: 6) {
                        ForEach(presets) { preset in
                            let isInspected = focusedPreset?.id == preset.id
                            let isRunningPreset = !coordinator.freeMode && workspaceStore.activeWorkspaceID == preset.id
                            let layout = layoutStore.layouts.first(where: { $0.id == preset.layoutID })
                            let apps = AppBundleResolver.resolvedApps(for: preset)
                            FastLaunchPresetRow(
                                preset: preset,
                                layoutName: layout?.name,
                                appCount: apps.count,
                                isSelected: isInspected,
                                isActiveWorkspace: isRunningPreset,
                                isRunDisabled: coordinator.freeMode,
                                onSelect: {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        inspectedPresetID = preset.id
                                    }
                                },
                                onTogglePin: {
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        try? workspaceStore.togglePinned(id: preset.id)
                                    }
                                },
                                onRun: {
                                    inspectedPresetID = preset.id
                                    activate(workspace: preset)
                                }
                            )
                        }
                    }

                    if presets.count > 4 {
                        ScrollView(.vertical, showsIndicators: true) {
                            presetList
                                .padding(.trailing, 2)
                        }
                        .frame(height: 184)
                    } else {
                        presetList
                    }

                    if let preset = focusedPreset {
                        let apps = AppBundleResolver.resolvedApps(for: preset)
                        CardDivider()
                        launchAppsSection(for: preset, apps: apps)
                    }
                }

                CardDivider()

                Button {
                    closePanel()
                    appDelegate.openSettings(tab: .workspaces)
                } label: {
                    HStack {
                        Text("Manage presets in Settings")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary.opacity(0.88))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func launchAppsSection(for preset: Workspace, apps: [ResolvedAppInfo]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("Launch Apps · \(preset.name)")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if !apps.isEmpty {
                    let runningCount = apps.filter(\.isRunning).count
                    Text(runningCount > 0 ? "\(runningCount)/\(apps.count) running" : "\(apps.count) apps")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            if apps.isEmpty {
                Text("No apps assigned to \(preset.name) yet.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 2)
            } else {
                let appRows = VStack(spacing: 2) {
                    ForEach(apps) { app in
                        InstalledAppLaunchRow(app: app) {
                            launchSingleApp(bundleID: app.bundleID)
                        }
                    }
                }

                if apps.count > 5 {
                    ScrollView(.vertical, showsIndicators: true) {
                        appRows
                            .padding(.trailing, 2)
                    }
                    .frame(height: 145)
                } else {
                    appRows
                }
            }
        }
    }

    private var fastLaunchHeadline: String {
        if coordinator.freeMode {
            return "Paused (Free Mode)"
        }
        if let activeID = workspaceStore.activeWorkspaceID,
           let ws = workspaceStore.workspaces.first(where: { $0.id == activeID }) {
            return "Active · \(ws.name)"
        }
        return "Ready to launch"
    }

    // MARK: - Tab 2: Layouts

    private var layoutsCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text(tilingStatusHeadline)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Toggle("", isOn: tilingActiveBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(Self.activePillBlue)
                }

                layoutChipsSection

                Text("Click a layout to arrange windows, or press its hotkey anytime.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showLayoutOptions.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .rotationEffect(.degrees(showLayoutOptions ? 90 : 0))
                        Text("Quick options")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                    }
                    .foregroundStyle(.primary.opacity(0.85))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showLayoutOptions {
                    VStack(spacing: 8) {
                        compactToggleRow(
                            title: "Smooth animations",
                            subtitle: "\(settingsStore.animation.durationMs) ms · Change speed in Controls",
                            isOn: animationEnabledBinding
                        )
                        compactToggleRow(
                            title: "Drag-to-swap windows",
                            subtitle: "Drag tiled windows to swap or resize",
                            isOn: dragSwapEnabledBinding
                        )
                        compactToggleRow(
                            title: "Reserve Dock space",
                            subtitle: "Keep bottom gap on all displays",
                            isOn: dockReserveBinding
                        )
                    }
                    .padding(.top, 1)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                CardDivider()

                Button {
                    closePanel()
                    appDelegate.openSettings(tab: .layouts)
                } label: {
                    HStack {
                        Text("Manage layouts in Settings")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary.opacity(0.88))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var layoutChipsSection: some View {
        let list = VStack(spacing: 5) {
            ForEach(layoutStore.layouts) { layout in
                let isActive = !coordinator.freeMode && coordinator.activeLayoutID == layout.id
                LayoutOptionRow(
                    layout: layout,
                    isSelected: isActive,
                    isDisabled: coordinator.freeMode
                ) {
                    coordinator.applyLayout(layout)
                }
            }
        }

        // MenuBarExtra(.window) collapses ScrollViews that only specify `maxHeight`
        // to 0pt, so give scrollable lists an explicit `height`.
        if layoutStore.layouts.count > 6 {
            ScrollView(.vertical, showsIndicators: true) {
                list
                    .padding(.vertical, 1)
                    .padding(.trailing, 2)
            }
            .frame(height: 214)
        } else {
            list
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

    // MARK: - Tab 3: Auto-Triggers

    private struct TriggerItem: Identifiable {
        let id: String
        let presetName: String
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
                        presetName: ws.name,
                        icon: "display",
                        title: "Monitor connected",
                        detail: display.isEmpty ? "Any external display" : display
                    ))
                case .monitorDisconnect(let display):
                    items.append(TriggerItem(
                        id: "\(ws.id)-md-\(idx)",
                        presetName: ws.name,
                        icon: "laptopcomputer",
                        title: "Monitor disconnected",
                        detail: display.isEmpty ? "Any external display" : display
                    ))
                case .timeOfDay(_, let hour, let minute):
                    items.append(TriggerItem(
                        id: "\(ws.id)-t-\(idx)",
                        presetName: ws.name,
                        icon: "clock",
                        title: String(format: "%02d:%02d schedule", hour, minute),
                        detail: "Scheduled launch"
                    ))
                case .calendarEvent(let keyword):
                    items.append(TriggerItem(
                        id: "\(ws.id)-c-\(idx)",
                        presetName: ws.name,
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
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(coordinator.freeMode ? "Auto-triggers paused" : "Auto-triggers armed")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Toggle("", isOn: tilingActiveBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(Self.activePillBlue)
                }

                let triggers = configuredTriggers
                if triggers.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Run presets automatically")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.9))
                        VStack(alignment: .leading, spacing: 5) {
                            triggerExplainRow(icon: "display", text: "Monitor — when a display connects or disconnects")
                            triggerExplainRow(icon: "clock", text: "Schedule — at a chosen time & weekday")
                            triggerExplainRow(icon: "calendar", text: "Calendar — when a matching event starts")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                } else {
                    VStack(spacing: 6) {
                        ForEach(triggers) { item in
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Self.activePillBlue)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(item.detail)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(item.presetName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.primary.opacity(0.85))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule().fill(Color.primary.opacity(0.08))
                                    )
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                        }
                    }
                }

                CardDivider()

                Button {
                    closePanel()
                    appDelegate.openSettings(tab: .workspaces)
                } label: {
                    HStack {
                        Text("Configure triggers in Settings")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary.opacity(0.88))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab 4: Controls

    private var controlsCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 10) {
                compactToggleRow(
                    title: "Free Mode",
                    subtitle: "Pause hotkeys, tiling & triggers",
                    isOn: $coordinator.freeMode
                )

                CardDivider()

                VStack(alignment: .leading, spacing: 7) {
                    compactToggleRow(
                        title: "Smooth animations",
                        subtitle: "Animate windows into layout slots",
                        isOn: animationEnabledBinding
                    )

                    if settingsStore.animation.enabled {
                        HStack(spacing: 5) {
                            ForEach([150, 250, 350, 450], id: \.self) { ms in
                                let selected = settingsStore.animation.durationMs == ms
                                Button {
                                    let current = settingsStore.animation
                                    try? settingsStore.store.setAnimation(
                                        AnimationConfig(enabled: true, durationMs: ms, easing: current.easing)
                                    )
                                } label: {
                                    Text("\(ms)ms")
                                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .foregroundStyle(selected ? .white : .primary.opacity(0.85))
                                        .background(
                                            Capsule()
                                                .fill(selected ? Self.activePillBlue : Color.primary.opacity(0.08))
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
                    subtitle: "Rearrange tiled windows with mouse",
                    isOn: dragSwapEnabledBinding
                )

                CardDivider()

                compactToggleRow(
                    title: "Reserve Dock space",
                    subtitle: "Keep bottom margin so Dock never covers windows",
                    isOn: dockReserveBinding
                )

                CardDivider()

                Button {
                    closePanel()
                    appDelegate.openSettings(tab: .interaction)
                } label: {
                    HStack {
                        Text("Animation & interaction settings")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary.opacity(0.88))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Bottom Bar & Banners

    private var bottomActionBar: some View {
        HStack(spacing: 7) {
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
            HStack(spacing: 7) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                Text(String(format: String(localized: "menu.update.available"), version))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Self.activePillBlue)
            )
        }
        .buttonStyle(.plain)
    }

    private var starPromptBanner: some View {
        HStack(spacing: 6) {
            Button {
                starPrompt.resolve(.starred)
                NSWorkspace.shared.open(Self.repositoryURL)
                closePanel()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.yellow)
                    Text("menu.star_prompt")
                        .font(.system(size: 11, weight: .medium))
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
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("menu.star_prompt.dismiss"))
            .help(Text("menu.star_prompt.dismiss"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    // MARK: - Ungranted Panel

    private var ungrantedPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            brandHeader

            Text("SETUP REQUIRED")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            PanelCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Accessibility access required")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("FastLaunch needs macOS Accessibility permission to launch presets and organize your windows.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        closePanel()
                        coordinator.openOnboarding()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Grant Accessibility")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Self.activePillBlue)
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
        .padding(11)
    }

    // MARK: - Helpers & Bindings

    private func triggerExplainRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Self.activePillBlue)
                .frame(width: 14, height: 14)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func compactToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(Self.activePillBlue)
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

    private func launchSingleApp(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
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

// MARK: - App Icon & Metadata Resolver

private struct ResolvedAppInfo: Identifiable {
    let bundleID: String
    let name: String
    let icon: NSImage?
    let isRunning: Bool

    var id: String { bundleID }
}

private enum AppBundleResolver {
    @MainActor
    static func resolvedApps(for preset: Workspace) -> [ResolvedAppInfo] {
        // Preserve configured order while deduplicating pinnedApps + appsToLaunch.
        var seen = Set<String>()
        var orderedIDs: [String] = []
        for id in preset.pinnedApps + preset.appsToLaunch {
            if seen.insert(id).inserted {
                orderedIDs.append(id)
            }
        }

        let runningIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        )

        return orderedIDs.map { id in
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let rawName = FileManager.default.displayName(atPath: url.path)
                let cleanName = rawName.hasSuffix(".app")
                    ? String(rawName.dropLast(4))
                    : rawName
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                return ResolvedAppInfo(
                    bundleID: id,
                    name: cleanName,
                    icon: icon,
                    isRunning: runningIDs.contains(id)
                )
            }
            return ResolvedAppInfo(
                bundleID: id,
                name: id.components(separatedBy: ".").last ?? id,
                icon: nil,
                isRunning: runningIDs.contains(id)
            )
        }
    }
}

// MARK: - Subcomponents

private struct PanelCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(MenuBarContentView.activePillBlue.opacity(0.24))
                        .matchedGeometryEffect(id: "activeTab", in: namespace)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                }

                Image(systemName: systemName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isSelected ? Color(red: 0.32, green: 0.64, blue: 1.0) : Color.primary.opacity(0.62))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(tooltip)
        .accessibilityLabel(tooltip)
        .onHover { hovering = $0 }
    }
}

/// Clean monochrome SF Symbol tile shown on each FastLaunch preset card.
private struct PresetLogoBadge: View {
    let iconName: String
    let isSelected: Bool

    private var safeSymbol: String {
        NSImage(systemSymbolName: iconName, accessibilityDescription: nil) != nil
            ? iconName
            : "bolt.fill"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.10))
                .frame(width: 28, height: 28)
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .stroke(isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.08), lineWidth: 0.75)
                .frame(width: 28, height: 28)
            Image(systemName: safeSymbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? .white : .primary.opacity(0.92))
        }
    }
}

private struct FastLaunchPresetRow: View {
    let preset: Workspace
    let layoutName: String?
    let appCount: Int
    let isSelected: Bool
    let isActiveWorkspace: Bool
    let isRunDisabled: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onRun: () -> Void

    @State private var hoveringCard = false
    @State private var hoveringStar = false
    @State private var hoveringRun = false

    private static let starGold = Color(red: 1.0, green: 0.80, blue: 0.24)

    var body: some View {
        HStack(spacing: 6) {
            // Tapping the card body selects/inspects this preset's Launch Apps
            // list below without immediately launching apps or tiling windows.
            Button(action: onSelect) {
                HStack(spacing: 9) {
                    PresetLogoBadge(iconName: preset.resolvedIconName, isSelected: isSelected)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(preset.name)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isSelected ? .white : .primary)
                                .lineLimit(1)

                            if isActiveWorkspace {
                                Circle()
                                    .fill(isSelected ? Color(red: 0.45, green: 0.98, blue: 0.62) : Color.green.opacity(0.9))
                                    .frame(width: 5.5, height: 5.5)
                                    .help("Active preset")
                            }
                        }

                        if let subtitle = metadataLine {
                            Text(subtitle)
                                .font(.system(size: 10))
                                .foregroundStyle(isSelected ? .white.opacity(0.84) : .secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 2)

                    if let chord = preset.hotkey {
                        Text(chord.displayString)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(isSelected ? .white.opacity(0.82) : .secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Star / pin toggle — keeps favorite presets pinned to the top.
            Button(action: onTogglePin) {
                Image(systemName: preset.isPinned ? "star.fill" : "star")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(starColor)
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(preset.isPinned ? "Unpin \(preset.name)" : "Pin \(preset.name) to top")
            .accessibilityLabel(preset.isPinned ? "Unpin \(preset.name)" : "Pin \(preset.name) to top")
            .onHover { hoveringStar = $0 }

            // Explicit Run button so launching apps/layout is always intentional.
            Button(action: onRun) {
                Image(systemName: "play.fill")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(isSelected ? .white : .primary.opacity(0.9))
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(runButtonBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(
                                isSelected ? Color.white.opacity(0.22) : Color.primary.opacity(0.08),
                                lineWidth: 0.75
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isRunDisabled)
            .opacity(isRunDisabled ? 0.35 : 1.0)
            .help("Launch \(preset.name)")
            .accessibilityLabel("Launch \(preset.name)")
            .onHover { hoveringRun = $0 }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.06),
                    lineWidth: 0.75
                )
        )
        .onHover { hoveringCard = $0 }
    }

    private var starColor: Color {
        if preset.isPinned {
            return Self.starGold
        }
        if isSelected {
            return hoveringStar ? .white : .white.opacity(hoveringCard ? 0.65 : 0.35)
        }
        return hoveringStar
            ? Color.primary.opacity(0.85)
            : Color.primary.opacity(hoveringCard ? 0.45 : 0.22)
    }

    private var metadataLine: String? {
        var parts: [String] = []
        if appCount > 0 {
            parts.append("\(appCount) \(appCount == 1 ? "app" : "apps")")
        }
        if let layoutName {
            parts.append(layoutName)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var backgroundColor: Color {
        if isSelected {
            return MenuBarContentView.activePillBlue
        }
        return hoveringCard
            ? Color.primary.opacity(0.13)
            : Color.primary.opacity(0.075)
    }

    private var runButtonBackground: Color {
        if isSelected {
            return hoveringRun && !isRunDisabled
                ? Color.white.opacity(0.36)
                : Color.white.opacity(0.22)
        }
        return hoveringRun && !isRunDisabled
            ? Color.primary.opacity(0.22)
            : Color.primary.opacity(0.11)
    }
}

private struct InstalledAppLaunchRow: View {
    let app: ResolvedAppInfo
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon = app.icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 17, height: 17)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } else {
                    Image(systemName: "app.dashed")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 17, height: 17)
                }

                Text(app.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if hovering {
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                } else if app.isRunning {
                    Circle()
                        .fill(Color.green.opacity(0.85))
                        .frame(width: 5.5, height: 5.5)
                        .help("Running")
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.09) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct LayoutOptionRow: View {
    let layout: CustomLayout
    let isSelected: Bool
    let isDisabled: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                LayoutThumbnail(
                    layout: layout,
                    size: CGSize(width: 22, height: 14),
                    tint: isSelected ? .white : MenuBarContentView.activePillBlue.opacity(0.9)
                )

                Text(layout.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if let hotkey = layout.hotkey {
                    Text(hotkey.displayString)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                }

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.06),
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering = $0 }
    }

    private var backgroundColor: Color {
        if isSelected {
            return MenuBarContentView.activePillBlue
        }
        return hovering && !isDisabled
            ? Color.primary.opacity(0.14)
            : Color.primary.opacity(0.075)
    }
}

private struct FooterPillButton: View {
    let title: String
    let systemName: String
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemName)
                    .font(.system(size: 11.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(.primary.opacity(0.9))
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Pure SwiftUI Shape for the FastLaunch F-Tiles vector mark (reliably tinted with
/// `.fill(Color.primary)` inside MenuBarExtra window vibrancy).
private struct FastLaunchBrandMarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 256.0
        let tx = rect.minX + (rect.width - 256.0 * s) / 2.0
        let ty = rect.minY + (rect.height - 256.0 * s) / 2.0

        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: tx + x * s, y: ty + y * s)
        }

        var path = Path()

        // Left vertical pane (spine of F)
        path.addRoundedRect(
            in: CGRect(x: tx + 44 * s, y: ty + 42 * s, width: 58 * s, height: 172 * s),
            cornerSize: CGSize(width: 14 * s, height: 14 * s),
            style: .continuous
        )

        // Slanted 60-deg velocity blade helper
        func addBlade(xL: CGFloat, y0: CGFloat, y1: CGFloat, xTR: CGFloat) {
            let tan60: CGFloat = 1.7320508
            let xBR = xTR - (y1 - y0) / tan60
            let rL: CGFloat = 14 * s
            let rTR: CGFloat = 9 * s
            let rBR: CGFloat = 14 * s

            var blade = Path()
            blade.move(to: pt(xL + 14, y0))
            blade.addArc(tangent1End: pt(xTR, y0), tangent2End: pt(xBR, y1), radius: rTR)
            blade.addArc(tangent1End: pt(xBR, y1), tangent2End: pt(xL, y1), radius: rBR)
            blade.addArc(tangent1End: pt(xL, y1), tangent2End: pt(xL, y0), radius: rL)
            blade.addArc(tangent1End: pt(xL, y0), tangent2End: pt(xTR, y0), radius: rL)
            blade.closeSubpath()
            path.addPath(blade)
        }

        addBlade(xL: 120, y0: 42, y1: 98, xTR: 218)
        addBlade(xL: 120, y0: 116, y1: 168, xTR: 192)
        return path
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
