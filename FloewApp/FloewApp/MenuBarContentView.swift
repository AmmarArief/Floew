import SwiftUI
import AppKit
import Combine
import FloewCore

struct MenuBarContentView: View {
    private static let repositoryURL = URL(string: "https://github.com/AmmarArief/Floew")!

    /// High-contrast cobalt accent for solid active pills (keeps WCAG AA >5.5:1 with white text).
    fileprivate static let activePillBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    fileprivate typealias MenuTab = MenuBarFeatureTab

    // Observe stores & coordinator directly rather than via @EnvironmentObject.
    // MenuBarExtra's window content does not reliably re-subscribe to @Published
    // changes from environment objects.
    @ObservedObject var coordinator: Coordinator
    @EnvironmentObject var appDelegate: AppDelegate
    @ObservedObject var updateChecker: UpdateChecker
    @ObservedObject var updateInstaller: UpdateInstaller
    @ObservedObject var workspaceStore: WorkspaceStoreViewModel
    @ObservedObject var layoutStore: LayoutStoreViewModel
    @ObservedObject var settingsStore: SettingsStoreViewModel
    @ObservedObject var keepAwakeController: KeepAwakeController
    @ObservedObject var soundStudioController: SoundStudioController
    @ObservedObject var portManager: PortManager
    @ObservedObject var radarManager: RadarManager
    @ObservedObject var lyricsBarManager: LyricsBarManager
    /// Sent by `MenuBarPopoverController` on every `show()`.
    let radarAutoOpenSignal: PassthroughSubject<Void, Never>
    @ObservedObject var starPrompt: StarPromptTracker
    var onClose: () -> Void
    var onPreferredHeightChange: (CGFloat) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: MenuTab
    @State private var hoveredTab: MenuTab?
    @State private var tabTransitionDirection: Double = 1
    @State private var tabHeights: [MenuTab: CGFloat] = [:]
    @State private var inspectedPresetID: UUID?
    @State private var expandedAppLists: Set<UUID> = []
    @State private var showLayoutOptions: Bool = false
    @Namespace private var tabIndicatorNS
    @Namespace private var tabHoverNS

    init(
        coordinator: Coordinator,
        updateChecker: UpdateChecker,
        updateInstaller: UpdateInstaller,
        workspaceStore: WorkspaceStoreViewModel,
        layoutStore: LayoutStoreViewModel,
        settingsStore: SettingsStoreViewModel,
        keepAwakeController: KeepAwakeController,
        soundStudioController: SoundStudioController,
        portManager: PortManager,
        radarManager: RadarManager,
        lyricsBarManager: LyricsBarManager,
        radarAutoOpenSignal: PassthroughSubject<Void, Never> = PassthroughSubject(),
        starPrompt: StarPromptTracker,
        onClose: @escaping () -> Void = {},
        onPreferredHeightChange: @escaping (CGFloat) -> Void = { _ in }
    ) {
        self.coordinator = coordinator
        self.updateChecker = updateChecker
        self.updateInstaller = updateInstaller
        self.workspaceStore = workspaceStore
        self.layoutStore = layoutStore
        self.settingsStore = settingsStore
        self.keepAwakeController = keepAwakeController
        self.soundStudioController = soundStudioController
        self.portManager = portManager
        self.radarManager = radarManager
        self.lyricsBarManager = lyricsBarManager
        self.radarAutoOpenSignal = radarAutoOpenSignal
        self.starPrompt = starPrompt
        self.onClose = onClose
        self.onPreferredHeightChange = onPreferredHeightChange
        let tabs = settingsStore.menuBar.visibleTabs
        let startsOnRadar = radarManager.readyAgentCount > 0 && tabs.contains(.radar)
        self._selectedTab = State(initialValue: startsOnRadar ? .radar : (tabs.first ?? .fastLaunch))
    }

    private var visibleTabs: [MenuTab] {
        settingsStore.menuBar.visibleTabs
    }

    private static let maxTabStageHeight: CGFloat = 560

    private var activeTabStageHeight: CGFloat {
        min(Self.maxTabStageHeight, max(120, tabHeights[selectedTab] ?? 360))
    }

    private var tabSpring: Animation {
        reduceMotion
            ? .easeOut(duration: 0.14)
            : .spring(response: 0.34, dampingFraction: 0.86, blendDuration: 0.08)
    }

    private var hoverSpring: Animation {
        reduceMotion
            ? .easeOut(duration: 0.10)
            : .spring(response: 0.24, dampingFraction: 0.84, blendDuration: 0.06)
    }

    private var selectedTabIndex: Int {
        visibleTabs.firstIndex(of: selectedTab) ?? 0
    }

    private var lang: AppLanguage { settingsStore.language }

    var body: some View {
        Group {
            if coordinator.permissionGranted {
                grantedPanel
            } else {
                ungrantedPanel
            }
        }
        .frame(width: 328)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: PopoverTotalHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(PopoverTotalHeightKey.self) { height in
            guard height > 0 else { return }
            onPreferredHeightChange(height)
        }
        .background(popoverBackdrop)
        .preferredColorScheme(settingsStore.general.appearance.swiftUIColorScheme)
        .onExitCommand { closePanel() }
        .onReceive(radarAutoOpenSignal) {
            guard radarManager.readyAgentCount > 0,
                  visibleTabs.contains(.radar),
                  selectedTab != .radar else { return }
            let oldIndex = visibleTabs.firstIndex(of: selectedTab) ?? 0
            let newIndex = visibleTabs.firstIndex(of: .radar) ?? 0
            tabTransitionDirection = newIndex >= oldIndex ? 1 : -1
            withAnimation(tabSpring) { selectedTab = .radar }
        }
    }

    @ViewBuilder
    private var popoverBackdrop: some View {
        let isLight = settingsStore.general.appearance == .light
            || (settingsStore.general.appearance == .system && colorScheme == .light)
        if settingsStore.general.translucentPopover {
            if isLight {
                Color.white.opacity(0.36)
            } else {
                Color.clear
            }
        } else {
            isLight
                ? Color(red: 0.955, green: 0.96, blue: 0.975)
                : Color(red: 0.115, green: 0.125, blue: 0.155)
        }
    }

    // MARK: - Granted Panel

    @ViewBuilder
    private var grantedPanel: some View {
        let _ = coordinator.layoutListVersion

        VStack(alignment: .leading, spacing: 9) {
            if updateInstaller.isInstalling {
                updateProgressBanner
            } else if let version = updateChecker.availableVersion {
                updateBanner(version: version)
            }

            brandHeader

            tabBar

            if starPrompt.shouldPrompt {
                starPromptBanner
            }

            Text(selectedTab.sectionTitle(in: lang))
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
                .padding(.top, 1)
                .id("section-title-\(selectedTab.rawValue)")
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .offset(x: tabTransitionDirection * 8))
                )

            // GPU-composited horizontal carousel that hugs each tab's exact natural
            // height (zero empty space) while sliding smoothly in lockstep with NSPopover.
            GeometryReader { geo in
                let pageWidth = geo.size.width
                HStack(alignment: .top, spacing: 0) {
                    ForEach(visibleTabs) { tab in
                        tabView(for: tab, width: pageWidth)
                    }
                }
                .offset(x: -CGFloat(selectedTabIndex) * pageWidth)
                .animation(reduceMotion ? nil : tabSpring, value: selectedTab)
                .animation(reduceMotion ? nil : tabSpring, value: visibleTabs)
            }
            .frame(height: activeTabStageHeight)
            .clipped()
            .onPreferenceChange(TabHeightsPreferenceKey.self) { heights in
                if heights != tabHeights {
                    tabHeights = heights
                }
            }
            .onChange(of: visibleTabs) { _, tabs in
                if !tabs.contains(selectedTab) {
                    selectedTab = tabs.first ?? .fastLaunch
                }
            }
            .animation(reduceMotion ? nil : tabSpring, value: activeTabStageHeight)

            bottomActionBar
        }
        .padding(11)
    }

    @ViewBuilder
    private func tabView(for tab: MenuTab, width: CGFloat) -> some View {
        switch tab {
        case .fastLaunch:
            tabPage(tab: .fastLaunch, width: width) {
                fastLaunchCard
            }
        case .layouts:
            tabPage(tab: .layouts, width: width) {
                layoutsCard
            }
        case .awake:
            tabPage(tab: .awake, width: width) {
                KeepAwakePopoverCard(
                    controller: keepAwakeController,
                    config: keepAwakeBinding,
                    language: lang,
                    onOpenSettings: {
                        closePanel()
                        appDelegate.openSettings(tab: .keepAwake)
                    }
                )
            }
        case .sound:
            tabPage(tab: .sound, width: width) {
                VStack(spacing: 10) {
                    LyricsPopoverSection(
                        controller: lyricsBarManager,
                        language: lang
                    )
                    SoundPopoverCard(
                        controller: soundStudioController,
                        config: soundBinding,
                        language: lang,
                        isVisibleTab: selectedTab == .sound,
                        onOpenSettings: {
                            closePanel()
                            appDelegate.openSettings(tab: .sound)
                        }
                    )
                }
            }
        case .ports:
            tabPage(tab: .ports, width: width) {
                PortsPopoverCard(
                    controller: portManager,
                    config: portsBinding,
                    language: lang,
                    isVisibleTab: selectedTab == .ports,
                    onOpenSettings: {
                        closePanel()
                        appDelegate.openSettings(tab: .ports)
                    }
                )
            }
        case .radar:
            tabPage(tab: .radar, width: width) {
                RadarPopoverCard(
                    controller: radarManager,
                    config: radarBinding,
                    language: lang,
                    isVisibleTab: selectedTab == .radar,
                    onOpenSettings: {
                        closePanel()
                        appDelegate.openSettings(tab: .radar)
                    }
                )
            }
        case .controls:
            tabPage(tab: .controls, width: width) {
                controlsCard
            }
        }
    }

    @ViewBuilder
    private func tabPage<Content: View>(
        tab: MenuTab,
        width: CGFloat,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isActive = selectedTab == tab
        let measured = tabHeights[tab] ?? 0
        let needsScroll = measured > Self.maxTabStageHeight
        Group {
            if needsScroll {
                ScrollView(.vertical, showsIndicators: false) {
                    content()
                        .frame(width: width, alignment: .topLeading)
                        .background(
                            GeometryReader { inner in
                                Color.clear.preference(
                                    key: TabHeightsPreferenceKey.self,
                                    value: [tab: inner.size.height]
                                )
                            }
                        )
                }
                .frame(width: width, height: Self.maxTabStageHeight, alignment: .top)
            } else {
                content()
                    .frame(width: width, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(
                        GeometryReader { inner in
                            Color.clear.preference(
                                key: TabHeightsPreferenceKey.self,
                                value: [tab: inner.size.height]
                            )
                        }
                    )
            }
        }
        .frame(width: width, alignment: .top)
        .compositingGroup()
        .opacity(isActive ? 1.0 : (reduceMotion ? 0.0 : 0.20))
        .scaleEffect(isActive || reduceMotion ? 1.0 : 0.975, anchor: .top)
        .allowsHitTesting(isActive)
    }

    // MARK: - Brand Header & Segmented Tab Bar

    private var brandHeader: some View {
        HStack {
            Spacer()
            Image("FloewBrandMark")
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 36, height: 25)
                .foregroundStyle(.primary)
                .opacity(hoveredTab == nil ? 1.0 : 0.14)
                .accessibilityLabel("Floew")
            Spacer()
        }
        .padding(.top, 2)
        .padding(.bottom, 1)
    }

    private var tabBar: some View {
        let allTabs = visibleTabs
        return HStack(spacing: 3) {
            ForEach(Array(allTabs.enumerated()), id: \.element.id) { index, tab in
                let align: Alignment = allTabs.count == 1
                    ? .center
                    : (index == 0 ? .leading : (index == allTabs.count - 1 ? .trailing : .center))
                TabBarSegmentButton(
                    systemName: tab.symbolName,
                    label: tab.shortLabel(in: lang),
                    tooltip: tab.title(in: lang),
                    tooltipAlignment: align,
                    isSelected: selectedTab == tab,
                    isHovered: hoveredTab == tab,
                    activeDotColor: activeDotColor(for: tab),
                    activeCheckmark: tab == .radar && radarManager.readyAgentCount > 0,
                    namespace: tabIndicatorNS,
                    hoverNamespace: tabHoverNS,
                    onHoverChanged: { isOver in
                        withAnimation(hoverSpring) {
                            if isOver {
                                hoveredTab = tab
                            } else if hoveredTab == tab {
                                hoveredTab = nil
                            }
                        }
                    }
                ) {
                    guard tab != selectedTab else { return }
                    let oldIndex = allTabs.firstIndex(of: selectedTab) ?? 0
                    tabTransitionDirection = index >= oldIndex ? 1 : -1
                    withAnimation(tabSpring) {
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
        .zIndex(20)
    }

    private func activeDotColor(for tab: MenuTab) -> Color? {
        switch tab {
        case .awake where keepAwakeController.isActive:
            return settingsStore.keepAwake.activeIconColor.swiftUIColor
        case .sound where soundStudioController.hasActiveAudioActivity:
            return soundStudioController.soloedBundleID != nil
                ? Color(red: 0.96, green: 0.62, blue: 0.16)
                : Self.activePillBlue
        case .ports where portManager.activeTunnelCount > 0:
            return Color(red: 0.20, green: 0.80, blue: 0.48)
        case .radar where radarManager.armedBellCount > 0:
            return Color(red: 0.96, green: 0.62, blue: 0.16)
        default:
            return nil
        }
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
                    if !workspaceStore.workspaces.isEmpty {
                        Text("\(workspaceStore.workspaces.count)")
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                    }
                }

                if workspaceStore.workspaces.isEmpty {
                    VStack(spacing: 6) {
                        Text(lang.t("No Fast Launch presets yet", id: "Belum ada preset Fast Launch"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(lang.t(
                            "Bundle apps, a window layout, and Focus mode into one click.",
                            id: "Gabungkan aplikasi, tata letak jendela, dan mode Fokus dalam satu klik."
                        ))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                } else {
                    let presets = sortedPresets
                    let runningIDs = AppBundleResolver.runningBundleIDs()
                    let presetList = VStack(spacing: 6) {
                        ForEach(presets) { preset in
                            let isInspected = focusedPreset?.id == preset.id
                            let isRunningPreset = workspaceStore.activeWorkspaceID == preset.id
                            let layout = layoutStore.layouts.first(where: { $0.id == preset.layoutID })
                            let apps = AppBundleResolver.resolvedApps(for: preset, runningIDs: runningIDs)
                            FastLaunchPresetRow(
                                preset: preset,
                                layoutName: layout?.name,
                                appCount: apps.count,
                                lang: lang,
                                isSelected: isInspected,
                                isActiveWorkspace: isRunningPreset,
                                isRunDisabled: false,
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
                        let apps = AppBundleResolver.resolvedApps(for: preset, runningIDs: runningIDs)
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
                        Text(lang.t("Manage presets in Settings", id: "Kelola preset di Pengaturan"))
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
        let runningCount = apps.filter(\.isRunning).count
        VStack(alignment: .leading, spacing: 8) {
            FastLaunchActionBar(
                preset: preset,
                appCount: apps.count,
                runningCount: runningCount,
                lang: lang,
                onLaunch: {
                    inspectedPresetID = preset.id
                    activate(workspace: preset)
                },
                onSaveAndClose: {
                    await coordinator.stopAndSaveWorkspace(id: preset.id)
                }
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("\(lang.t("Launch Apps", id: "Aplikasi")) · \(preset.name)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    if !apps.isEmpty {
                        Text(
                            runningCount > 0
                                ? "\(runningCount)/\(apps.count) \(lang.t("running", id: "aktif"))"
                                : "\(apps.count) \(lang.t("apps", id: "aplikasi"))"
                        )
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }

                if apps.isEmpty {
                    Text(lang.t(
                        "No apps assigned to \(preset.name) yet.",
                        id: "Belum ada aplikasi untuk \(preset.name)."
                    ))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 2)
                } else {
                    let maxCollapsed = 5
                    let isExpanded = expandedAppLists.contains(preset.id)
                    let hiddenCount = max(0, apps.count - maxCollapsed)
                    let displayedApps = (isExpanded || hiddenCount == 0) ? apps : Array(apps.prefix(maxCollapsed))

                    let appRows = VStack(spacing: 2) {
                        ForEach(displayedApps) { app in
                            InstalledAppLaunchRow(app: app) {
                                launchSingleApp(bundleID: app.bundleID)
                            }
                        }
                    }

                    if isExpanded && apps.count > 9 {
                        ScrollView(.vertical, showsIndicators: true) {
                            appRows
                                .padding(.trailing, 2)
                        }
                        .frame(height: 224)
                    } else {
                        appRows
                    }

                    if hiddenCount > 0 {
                        Button {
                            withAnimation(tabSpring) {
                                if isExpanded {
                                    expandedAppLists.remove(preset.id)
                                } else {
                                    expandedAppLists.insert(preset.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(
                                    isExpanded
                                        ? lang.t("Show less", id: "Tampilkan lebih sedikit")
                                        : lang.t("Show \(hiddenCount) more", id: "Tampilkan \(hiddenCount) lainnya")
                                )
                                .font(.system(size: 10.5, weight: .semibold))
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                            }
                            .foregroundStyle(Self.activePillBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Self.activePillBlue.opacity(0.10))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(Self.activePillBlue.opacity(0.20), lineWidth: 0.75)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                }
            }
        }
    }

    private var fastLaunchHeadline: String {
        if let activeID = workspaceStore.activeWorkspaceID,
           let ws = workspaceStore.workspaces.first(where: { $0.id == activeID }) {
            return "\(lang.t("Active", id: "Aktif")) · \(ws.name)"
        }
        return lang.t("Ready to launch", id: "Siap dijalankan")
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

                Text(lang.t(
                    "Click a layout to arrange windows, or press its hotkey anytime.",
                    id: "Klik layout untuk merapikan jendela, atau tekan pintasan kapan saja."
                ))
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
                        Text(lang.t("Quick options", id: "Opsi cepat"))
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
                            title: lang.t("Window animation", id: "Animasi jendela"),
                            subtitle: lang.t(
                                "\(settingsStore.animation.durationMs) ms · Change speed in Controls",
                                id: "\(settingsStore.animation.durationMs) ms · Ubah kecepatan di Kontrol"
                            ),
                            isOn: animationEnabledBinding
                        )
                        compactToggleRow(
                            title: lang.t("Drag to swap & resize", id: "Geser untuk tukar & ubah ukuran"),
                            subtitle: lang.t("Drag tiled windows to swap or resize", id: "Geser jendela untuk menukar atau ubah ukuran"),
                            isOn: dragSwapEnabledBinding
                        )
                        compactToggleRow(
                            title: lang.t("Keep gap for Dock", id: "Beri ruang untuk Dock"),
                            subtitle: lang.t("Keep bottom gap on all displays", id: "Sisakan celah bawah di semua layar"),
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
                        Text(lang.t("Manage layouts in Settings", id: "Kelola layout di Pengaturan"))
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
            return lang.t("Paused", id: "Dijeda")
        }
        if let activeID = coordinator.activeLayoutID,
           let active = layoutStore.layouts.first(where: { $0.id == activeID }) {
            return "\(lang.t("Active", id: "Aktif")) · \(active.name)"
        }
        return lang.t("Active until turned off", id: "Aktif sampai dimatikan")
    }

    // MARK: - Tab 3: Quick Controls

    private struct AnimationSpeedPreset: Identifiable {
        let ms: Int
        let enLabel: String
        let idLabel: String
        var id: Int { ms }
    }

    private static let animationSpeedPresets: [AnimationSpeedPreset] = [
        AnimationSpeedPreset(ms: 150, enLabel: "Fast", idLabel: "Cepat"),
        AnimationSpeedPreset(ms: 250, enLabel: "Normal", idLabel: "Normal"),
        AnimationSpeedPreset(ms: 350, enLabel: "Smooth", idLabel: "Halus"),
        AnimationSpeedPreset(ms: 450, enLabel: "Slow", idLabel: "Pelan"),
    ]

    private var controlsCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 8) {
                    controlToggleRow(
                        icon: coordinator.freeMode ? "pause.circle.fill" : "rectangle.split.2x2",
                        iconTint: coordinator.freeMode
                            ? Color(red: 0.96, green: 0.62, blue: 0.16)
                            : Self.activePillBlue,
                        title: lang.t("Window layouts", id: "Tata letak jendela"),
                        statusPill: coordinator.freeMode
                            ? lang.t("Paused", id: "Dijeda")
                            : lang.t("On", id: "Aktif"),
                        statusTint: coordinator.freeMode
                            ? Color(red: 0.96, green: 0.62, blue: 0.16)
                            : Color(red: 0.22, green: 0.78, blue: 0.44),
                        subtitle: lang.t(
                            "Controlled only by you. Turn off to pause layout shortcuts, snapping, and drag-swap. Fast Launch and Keep Awake keep working.",
                            id: "Hanya nyala atau mati sesuai pilihanmu. Matikan untuk menjeda pintasan layout dan drag-swap. Fast Launch dan Keep Awake tetap jalan."
                        ),
                        isOn: tilingActiveBinding
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        Text(lang.t("Default when Floew opens", id: "Default saat Floew dibuka"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 5) {
                            layoutStartupChoiceButton(
                                title: lang.t("Paused (Off)", id: "Mati (Dijeda)"),
                                icon: "pause.circle.fill",
                                selected: !settingsStore.general.startWithLayoutsActive,
                                activeTint: Color(red: 0.96, green: 0.62, blue: 0.16)
                            ) {
                                var updated = settingsStore.general
                                updated.startWithLayoutsActive = false
                                settingsStore.setGeneral(updated)
                            }

                            layoutStartupChoiceButton(
                                title: lang.t("Active (On)", id: "Nyala (Aktif)"),
                                icon: "rectangle.split.2x2",
                                selected: settingsStore.general.startWithLayoutsActive,
                                activeTint: Self.activePillBlue
                            ) {
                                var updated = settingsStore.general
                                updated.startWithLayoutsActive = true
                                settingsStore.setGeneral(updated)
                            }
                        }
                    }
                }

                CardDivider()

                VStack(alignment: .leading, spacing: 8) {
                    controlToggleRow(
                        icon: "wand.and.stars",
                        iconTint: Self.activePillBlue,
                        title: lang.t("Window animation", id: "Animasi jendela"),
                        subtitle: lang.t(
                            "Glide windows smoothly into slots instead of jumping instantly.",
                            id: "Gerakkan jendela secara halus ke posisinya agar tidak langsung lompat."
                        ),
                        isOn: animationEnabledBinding
                    )

                    if settingsStore.animation.enabled {
                        HStack(spacing: 5) {
                            ForEach(Self.animationSpeedPresets) { preset in
                                let selected = settingsStore.animation.durationMs == preset.ms
                                Button {
                                    let current = settingsStore.animation
                                    try? settingsStore.store.setAnimation(
                                        AnimationConfig(enabled: true, durationMs: preset.ms, easing: current.easing)
                                    )
                                } label: {
                                    VStack(spacing: 1) {
                                        Text(lang.t(preset.enLabel, id: preset.idLabel))
                                            .font(.system(size: 10.5, weight: .semibold))
                                        Text("\(preset.ms)ms")
                                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                                            .opacity(selected ? 0.85 : 0.6)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(selected ? .white : .primary.opacity(0.85))
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? Self.activePillBlue : Color.primary.opacity(0.075))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(
                                                selected ? Color.white.opacity(0.18) : Color.primary.opacity(0.08),
                                                lineWidth: 0.75
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                CardDivider()

                controlToggleRow(
                    icon: "arrow.left.arrow.right.square",
                    iconTint: Self.activePillBlue,
                    title: lang.t("Drag to swap & resize", id: "Geser untuk tukar & ubah ukuran"),
                    subtitle: lang.t(
                        "Drop a window onto another to swap slots, or drag the edge between them.",
                        id: "Tarik satu jendela ke jendela lain untuk menukar posisi, atau tarik batas di tengahnya."
                    ),
                    isOn: dragSwapEnabledBinding
                )

                CardDivider()

                controlToggleRow(
                    icon: "dock.rectangle",
                    iconTint: Self.activePillBlue,
                    title: lang.t("Keep gap for Dock", id: "Beri ruang untuk Dock"),
                    subtitle: lang.t(
                        "Leave bottom clearance on all screens so the Dock never covers windows.",
                        id: "Sisakan jarak di bawah semua layar agar Dock tidak menutupi jendela."
                    ),
                    isOn: dockReserveBinding
                )

                CardDivider()

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Self.activePillBlue.opacity(0.16))
                                .frame(width: 26, height: 26)
                            Image(systemName: "globe")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color(red: 0.36, green: 0.66, blue: 1.0))
                        }

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(lang.t("Language", id: "Bahasa"))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(lang.t(
                                "Switch interface language immediately.",
                                id: "Ubah bahasa tampilan secara langsung."
                            ))
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                    }

                    LanguageSegmentedControl(selection: lang, style: .compact) { selected in
                        settingsStore.setLanguage(selected)
                    }
                }

                CardDivider()

                Button {
                    closePanel()
                    appDelegate.openSettings(tab: .interaction)
                } label: {
                    HStack {
                        Text(lang.t("More interaction settings", id: "Pengaturan interaksi lainnya"))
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

    private func layoutStartupChoiceButton(
        title: String,
        icon: String,
        selected: Bool,
        activeTint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .padding(.horizontal, 6)
            .foregroundStyle(selected ? .white : .primary.opacity(0.82))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? activeTint : Color.primary.opacity(0.075))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        selected ? Color.white.opacity(0.18) : Color.primary.opacity(0.08),
                        lineWidth: 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom Bar & Banners

    private var bottomActionBar: some View {
        HStack(spacing: 7) {
            FooterPillButton(title: lang.t("Settings", id: "Pengaturan"), systemName: "gearshape") {
                closePanel()
                appDelegate.openSettings()
            }
            .keyboardShortcut(",")

            FooterPillButton(title: lang.t("Quit", id: "Keluar"), systemName: "power") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }

    private var updateProgressBanner: some View {
        let labelText: String
        let fraction: Double?
        switch updateInstaller.phase {
        case .downloading(let progress):
            labelText = lang.t("Downloading\nupdate…", id: "Mengunduh\npembaruan…")
            fraction = progress
        case .verifying:
            labelText = lang.t("Verifying\nupdate…", id: "Memverifikasi\npembaruan…")
            fraction = 1.0
        case .installing:
            labelText = lang.t("Installing\nupdate…", id: "Memasang\npembaruan…")
            fraction = 1.0
        case .idle:
            labelText = lang.t("Updating…", id: "Memperbarui…")
            fraction = nil
        }

        return HStack(alignment: .center, spacing: 10) {
            Text(labelText)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineSpacing(1)
                .fixedSize(horizontal: true, vertical: true)

            GeometryReader { geo in
                let fillWidth = fraction.map { max(6, geo.size.width * CGFloat(min(max($0, 0), 1))) }
                    ?? geo.size.width * 0.45
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .frame(height: 4.5)
                    Capsule()
                        .fill(Color(red: 0.96, green: 0.27, blue: 0.23))
                        .frame(width: fillWidth, height: 4.5)
                        .animation(.easeOut(duration: 0.16), value: fraction)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .frame(height: 14)

            if let fraction {
                Text("\(Int(round(fraction * 100)))%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 32, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
        )
    }

    private func updateBanner(version: String) -> some View {
        Button {
            closePanel()
            appDelegate.presentUpdateFlow()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 1) {
                    Text(lang.t("Update available", id: "Pembaruan tersedia"))
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(lang.t("Version", id: "Versi")) \(version)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                }

                Spacer(minLength: 6)

                Text(lang.t("Update", id: "Perbarui"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color(red: 0.90, green: 0.23, blue: 0.21))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.white))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.90, green: 0.23, blue: 0.21))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

            Text(lang.t("SETUP REQUIRED", id: "IZIN DIPERLUKAN"))
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)

            PanelCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(lang.t("Accessibility access required", id: "Akses Aksesibilitas diperlukan"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(lang.t(
                        "Floew needs macOS Accessibility permission to launch presets and organize your windows.",
                        id: "Floew memerlukan izin Aksesibilitas macOS untuk menjalankan preset dan menata jendela kamu."
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        closePanel()
                        coordinator.openOnboarding()
                    } label: {
                        HStack {
                            Spacer()
                            Text(lang.t("Grant Accessibility", id: "Beri Izin Aksesibilitas"))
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

            FooterPillButton(title: lang.t("Quit", id: "Keluar"), systemName: "power") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(11)
    }

    // MARK: - Helpers & Bindings

    private func controlToggleRow(
        icon: String,
        iconTint: Color,
        title: String,
        statusPill: String? = nil,
        statusTint: Color = .secondary,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(alignment: .top, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(iconTint.opacity(0.16))
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(iconTint == Self.activePillBlue ? Color(red: 0.36, green: 0.66, blue: 1.0) : iconTint)
            }
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    if let statusPill {
                        Text(statusPill)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(statusTint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(statusTint.opacity(0.16))
                            )
                    }
                }
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 6)

            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .tint(Self.activePillBlue)
                .padding(.top, 3)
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

    private var keepAwakeBinding: Binding<KeepAwakeConfig> {
        Binding(
            get: { settingsStore.keepAwake },
            set: { settingsStore.setKeepAwake($0) }
        )
    }

    private var portsBinding: Binding<PortsConfig> {
        Binding(
            get: { settingsStore.ports },
            set: { settingsStore.setPorts($0) }
        )
    }

    private var radarBinding: Binding<RadarConfig> {
        Binding(
            get: { settingsStore.radar },
            set: { settingsStore.setRadar($0) }
        )
    }

    private var soundBinding: Binding<SoundConfig> {
        Binding(
            get: { settingsStore.sound },
            set: { settingsStore.setSound($0) }
        )
    }

    private func closePanel() {
        onClose()
    }

    private func launchSingleApp(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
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
    private struct CachedMetadata {
        let name: String
        let icon: NSImage?
    }

    /// Cached per-bundle display name & app icon so tab transitions never block
    /// the main thread on repeated `NSWorkspace.icon(forFile:)` disk reads.
    /// `NSCache` bounds the memory (full-size app icons are expensive) and drops
    /// entries under pressure instead of growing for every bundle ID ever seen.
    /// Icons are re-rendered at the row's 17 pt size so the cache never holds a
    /// 512 px bitmap for a 17 px tile.
    @MainActor private static let metadataCache: NSCache<NSString, MetadataBox> = {
        let cache = NSCache<NSString, MetadataBox>()
        cache.countLimit = 64
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()

    /// `NSCache` needs a class payload; this box keeps the cache `@MainActor`-safe.
    private final class MetadataBox {
        let metadata: CachedMetadata

        init(_ metadata: CachedMetadata) {
            self.metadata = metadata
        }
    }

    /// Snapshot of bundle IDs with a running app. `NSWorkspace.runningApplications`
    /// copies and filters every process on the system, and the Fast Launch rows
    /// re-evaluate on each 1 Hz Keep Awake countdown tick, so the snapshot is
    /// taken once per render pass instead of once per preset row.
    @MainActor
    static func runningBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    @MainActor
    static func resolvedApps(for preset: Workspace) -> [ResolvedAppInfo] {
        resolvedApps(for: preset, runningIDs: runningBundleIDs())
    }

    @MainActor
    static func resolvedApps(for preset: Workspace, runningIDs: Set<String>) -> [ResolvedAppInfo] {
        // Preserve configured order while deduplicating pinnedApps + appsToLaunch.
        var seen = Set<String>()
        var orderedIDs: [String] = []
        for id in preset.pinnedApps + preset.appsToLaunch {
            if seen.insert(id).inserted {
                orderedIDs.append(id)
            }
        }

        return orderedIDs.map { id in
            let key = id as NSString
            let meta: CachedMetadata
            if let cached = metadataCache.object(forKey: key)?.metadata {
                meta = cached
            } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let rawName = FileManager.default.displayName(atPath: url.path)
                let cleanName = rawName.hasSuffix(".app")
                    ? String(rawName.dropLast(4))
                    : rawName
                let icon = Self.rowSizedIcon(forFile: url.path)
                meta = CachedMetadata(name: cleanName, icon: icon)
                // Cost is dominated by the bitmap, so charge the rendered icon.
                let cost = icon.map { Int($0.size.width * $0.size.height * 4) } ?? 512
                metadataCache.setObject(MetadataBox(meta), forKey: key, cost: cost)
            } else {
                meta = CachedMetadata(name: id.components(separatedBy: ".").last ?? id, icon: nil)
                metadataCache.setObject(MetadataBox(meta), forKey: key, cost: 512)
            }
            return ResolvedAppInfo(
                bundleID: id,
                name: meta.name,
                icon: meta.icon,
                isRunning: runningIDs.contains(id)
            )
        }
    }

    /// Rasterizes an app icon once at the size the launch rows draw it (17 pt),
    /// keeping Retina crispness without retaining the full-size icon artwork.
    @MainActor
    private static func rowSizedIcon(forFile path: String) -> NSImage? {
        let source = NSWorkspace.shared.icon(forFile: path)
        let side: CGFloat = 17
        let target = NSSize(width: side, height: side)
        guard source.size != target else { return source }
        let resized = NSImage(size: target, flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .copy, fraction: 1.0)
            return true
        }
        return resized
    }
}

// MARK: - Subcomponents

private struct PanelCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content()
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
    }
}

private struct CardDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.09))
            .frame(height: 0.75)
    }
}

private struct TabBarSegmentButton: View {
    let systemName: String
    let label: String
    let tooltip: String
    var tooltipAlignment: Alignment = .center
    let isSelected: Bool
    let isHovered: Bool
    var activeDotColor: Color? = nil
    var activeCheckmark: Bool = false
    let namespace: Namespace.ID
    let hoverNamespace: Namespace.ID
    let onHoverChanged: (Bool) -> Void
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            ZStack {
                if isHovered && !isSelected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.085))
                        .matchedGeometryEffect(id: "hoverTab", in: hoverNamespace)
                }

                if isSelected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            colorScheme == .light
                                ? Color.white
                                : MenuBarContentView.activePillBlue.opacity(0.26)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(
                                    colorScheme == .light
                                        ? Color.black.opacity(0.06)
                                        : MenuBarContentView.activePillBlue.opacity(0.35),
                                    lineWidth: 0.75
                                )
                        )
                        .shadow(
                            color: colorScheme == .light
                                ? Color.black.opacity(0.09)
                                : MenuBarContentView.activePillBlue.opacity(0.18),
                            radius: colorScheme == .light ? 3.5 : 5,
                            y: 1
                        )
                        .matchedGeometryEffect(id: "activeTab", in: namespace)
                }

                ZStack(alignment: .topTrailing) {
                    Image(systemName: systemName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .symbolEffect(.bounce.up.byLayer, options: .speed(1.3), value: isSelected && !reduceMotion)
                    if activeCheckmark {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .heavy))
                            .foregroundStyle(RadarUI.emerald)
                            .offset(x: 3.5, y: -2.5)
                    } else if let dotColor = activeDotColor {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 5.5, height: 5.5)
                            .offset(x: 3.5, y: -2)
                    }
                }
                .scaleEffect(isSelected ? 1.07 : (isHovered ? 1.05 : 1.0))
                .foregroundStyle(
                    isSelected
                        ? (colorScheme == .light
                            ? MenuBarContentView.activePillBlue
                            : Color(red: 0.38, green: 0.68, blue: 1.0))
                        : Color.primary.opacity(isHovered ? 0.94 : 0.66)
                )
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(TactileTabButtonStyle())
        .accessibilityLabel(tooltip)
        .overlay(alignment: tooltipAlignment) {
            if isHovered {
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(colorScheme == .light ? Color.primary : Color.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                colorScheme == .light
                                    ? Color.white
                                    : Color(red: 0.16, green: 0.18, blue: 0.24)
                            )
                            .shadow(
                                color: Color.black.opacity(colorScheme == .light ? 0.14 : 0.44),
                                radius: 7,
                                y: 2
                            )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(
                                colorScheme == .light
                                    ? Color.black.opacity(0.10)
                                    : Color.white.opacity(0.16),
                                lineWidth: 0.75
                            )
                    )
                    .matchedGeometryEffect(id: "hoverLabel", in: hoverNamespace)
                    .offset(y: -28)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
            }
        }
        .zIndex(isHovered ? 30 : (isSelected ? 10 : 0))
        .onHover { onHoverChanged($0) }
    }
}

private struct TactileTabButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.20, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// Clean monochrome SF Symbol tile shown on each FastLaunch preset card.
private struct PresetLogoBadge: View {
    let iconName: String
    let isSelected: Bool

    /// `NSImage(systemSymbolName:)` builds a symbol image just to answer "does
    /// this name exist?" and it ran on every preset row of every render. Memoize
    /// the answer per symbol name; the set of preset icons is tiny and stable.
    @MainActor private static var knownSymbols: [String: Bool] = [:]

    private var safeSymbol: String {
        if let known = Self.knownSymbols[iconName] {
            return known ? iconName : "bolt.fill"
        }
        let exists = NSImage(systemSymbolName: iconName, accessibilityDescription: nil) != nil
        Self.knownSymbols[iconName] = exists
        return exists ? iconName : "bolt.fill"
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
    let lang: AppLanguage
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
            // Tapping the card body selects/inspects this preset's actions and
            // Launch Apps list below without immediately launching apps.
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
                                    .help(lang.t("Active preset", id: "Preset aktif"))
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
            .help(preset.isPinned ? lang.t("Unpin \(preset.name)", id: "Lepas sematan \(preset.name)") : lang.t("Pin \(preset.name) to top", id: "Sematkan \(preset.name) di atas"))
            .accessibilityLabel(preset.isPinned ? lang.t("Unpin \(preset.name)", id: "Lepas sematan \(preset.name)") : lang.t("Pin \(preset.name) to top", id: "Sematkan \(preset.name) di atas"))
            .onHover { hoveringStar = $0 }

            // Quick-launch button on unselected rows; the selected preset exposes
            // full labeled Launch/Restore + Save & Close buttons right below.
            if !isSelected {
                Button(action: onRun) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.primary.opacity(0.9))
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(runButtonBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isRunDisabled)
                .opacity(isRunDisabled ? 0.35 : 1.0)
                .help(lang.t("Launch \(preset.name)", id: "Jalankan \(preset.name)"))
                .accessibilityLabel(lang.t("Launch \(preset.name)", id: "Jalankan \(preset.name)"))
                .onHover { hoveringRun = $0 }
            }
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
            let unit = lang.t(appCount == 1 ? "app" : "apps", id: "aplikasi")
            parts.append("\(appCount) \(unit)")
        }
        if hasSavedPositions {
            parts.append(lang.t("Saved", id: "Tersimpan"))
        } else if let layoutName {
            parts.append(layoutName)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var hasSavedPositions: Bool {
        preset.rememberWindowPositions && !preset.savedWindowPositions.isEmpty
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
        hoveringRun && !isRunDisabled
            ? Color.primary.opacity(0.22)
            : Color.primary.opacity(0.11)
    }
}

/// Clear, labeled action buttons for the currently selected Fast Launch preset
/// so users immediately distinguish Launch/Restore (blue) from Save & Close (red).
private struct FastLaunchActionBar: View {
    let preset: Workspace
    let appCount: Int
    let runningCount: Int
    let lang: AppLanguage
    let onLaunch: () -> Void
    let onSaveAndClose: () async -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveringLaunch = false
    @State private var hoveringStop = false
    @State private var isStopping = false

    private var hasSavedPositions: Bool {
        preset.rememberWindowPositions && !preset.savedWindowPositions.isEmpty
    }

    private var allRunning: Bool {
        appCount > 0 && runningCount >= appCount
    }

    private var launchIcon: String {
        (allRunning && hasSavedPositions) ? "arrow.counterclockwise" : "play.fill"
    }

    private var launchTitle: String {
        if allRunning && hasSavedPositions {
            return lang.t("Restore Windows", id: "Pulihkan Posisi")
        }
        if hasSavedPositions {
            return lang.t("Launch & Restore", id: "Buka & Pulihkan")
        }
        return lang.t("Launch Preset", id: "Jalankan Preset")
    }

    private var launchTooltip: String {
        if hasSavedPositions {
            return lang.t(
                "Open apps and restore their saved window positions",
                id: "Buka aplikasi dan pulihkan posisi jendela yang tersimpan"
            )
        }
        return lang.t(
            "Launch apps and arrange windows for \(preset.name)",
            id: "Buka aplikasi dan atur jendela untuk \(preset.name)"
        )
    }

    private var stopTitle: String {
        isStopping
            ? lang.t("Saving…", id: "Menyimpan…")
            : lang.t("Save & Close", id: "Simpan & Tutup")
    }

    private var stopForeground: Color {
        if colorScheme == .dark {
            return Color(red: 1.0, green: 0.46, blue: 0.43)
        }
        return Color(red: 0.78, green: 0.13, blue: 0.15)
    }

    private var stopBackground: Color {
        if colorScheme == .dark {
            return Color(red: 1.0, green: 0.27, blue: 0.23)
                .opacity(hoveringStop && !isStopping ? 0.28 : 0.16)
        }
        return Color(red: 0.88, green: 0.18, blue: 0.18)
            .opacity(hoveringStop && !isStopping ? 0.18 : 0.10)
    }

    private var stopBorder: Color {
        if colorScheme == .dark {
            return Color(red: 1.0, green: 0.36, blue: 0.32).opacity(0.38)
        }
        return Color(red: 0.88, green: 0.18, blue: 0.18).opacity(0.28)
    }

    private var statusHint: String? {
        if hasSavedPositions {
            let count = preset.savedWindowPositions.count
            return lang.t(
                "\(count) \(count == 1 ? "window" : "windows") saved · Restores automatically",
                id: "\(count) posisi jendela tersimpan · Otomatis pulih"
            )
        }
        if runningCount > 0 {
            return lang.t(
                "Click Save & Close to remember each window's position",
                id: "Klik Simpan & Tutup agar posisi tiap jendela diingat"
            )
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Button(action: onLaunch) {
                    HStack(spacing: 5) {
                        Image(systemName: launchIcon)
                            .font(.system(size: 10, weight: .bold))
                        Text(launchTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                MenuBarContentView.activePillBlue
                                    .opacity(hoveringLaunch ? 0.88 : 1.0)
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(launchTooltip)
                .accessibilityLabel(launchTitle)
                .onHover { hoveringLaunch = $0 }

                if runningCount > 0 {
                    Button(action: triggerSaveAndClose) {
                        HStack(spacing: 5) {
                            if isStopping {
                                ProgressView()
                                    .controlSize(.mini)
                                    .scaleEffect(0.65)
                                    .tint(stopForeground)
                            } else {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            Text(stopTitle)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(stopForeground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(stopBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(stopBorder, lineWidth: 0.8)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isStopping)
                    .help(lang.t(
                        "Save current window positions, then close running apps in \(preset.name)",
                        id: "Simpan posisi jendela sekarang, lalu tutup aplikasi yang berjalan di \(preset.name)"
                    ))
                    .accessibilityLabel(stopTitle)
                    .onHover { hoveringStop = $0 }
                }
            }

            if let hint = statusHint {
                HStack(spacing: 4) {
                    Image(systemName: hasSavedPositions ? "bookmark.fill" : "info.circle")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(hasSavedPositions ? MenuBarContentView.activePillBlue : .secondary)
                    Text(hint)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func triggerSaveAndClose() {
        guard !isStopping else { return }
        isStopping = true
        Task { @MainActor in
            await onSaveAndClose()
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.easeOut(duration: 0.15)) { isStopping = false }
        }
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

    @Environment(\.colorScheme) private var colorScheme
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
                    .fill(
                        colorScheme == .light
                            ? (hovering ? Color.white : Color.white.opacity(0.84))
                            : (hovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06))
                    )
                    .shadow(
                        color: colorScheme == .light ? Color.black.opacity(0.045) : Color.clear,
                        radius: 4,
                        y: 1
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(SettingsTheme.surfaceStroke(for: colorScheme), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct TabHeightsPreferenceKey: PreferenceKey {
    static let defaultValue: [MenuBarContentView.MenuTab: CGFloat] = [:]
    static func reduce(
        value: inout [MenuBarContentView.MenuTab: CGFloat],
        nextValue: () -> [MenuBarContentView.MenuTab: CGFloat]
    ) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct PopoverTotalHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}
