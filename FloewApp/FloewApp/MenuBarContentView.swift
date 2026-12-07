import SwiftUI
import AppKit
import FloewCore

struct MenuBarContentView: View {
    private static let repositoryURL = URL(string: "https://github.com/AmmarArief/Floew")!

    /// High-contrast cobalt accent for solid active pills (keeps WCAG AA >5.5:1 with white text).
    fileprivate static let activePillBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    private enum MenuTab: String, CaseIterable, Identifiable {
        case fastLaunch
        case layouts
        case awake
        case ports
        case controls

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .fastLaunch: return "play.square.stack.fill"
            case .layouts:    return "rectangle.split.2x2"
            case .awake:      return "sun.max.fill"
            case .ports:      return "network"
            case .controls:   return "switch.2"
            }
        }

        func label(in lang: AppLanguage) -> String {
            switch self {
            case .fastLaunch: return lang.t("Launch", id: "Launch")
            case .layouts:    return lang.t("Layouts", id: "Layout")
            case .awake:      return lang.t("Awake", id: "Awake")
            case .ports:      return lang.t("Ports", id: "Port")
            case .controls:   return lang.t("Controls", id: "Kontrol")
            }
        }

        func tooltip(in lang: AppLanguage) -> String {
            switch self {
            case .fastLaunch: return lang.t("Fast Launch presets", id: "Preset Fast Launch")
            case .layouts:    return lang.t("Window Layouts", id: "Tata Letak Jendela")
            case .awake:      return lang.t("Keep Awake", id: "Keep Awake")
            case .ports:      return lang.t("Local Ports & Cloudflare Tunnels", id: "Port Lokal & Cloudflare Tunnels")
            case .controls:   return lang.t("Quick Controls", id: "Kontrol Cepat")
            }
        }

        func sectionTitle(in lang: AppLanguage) -> String {
            switch self {
            case .fastLaunch: return lang.t("FAST LAUNCH", id: "FAST LAUNCH")
            case .layouts:    return lang.t("WINDOW LAYOUTS", id: "TATA LETAK JENDELA")
            case .awake:      return lang.t("KEEP AWAKE", id: "KEEP AWAKE")
            case .ports:      return lang.t("PORTS & TUNNELS", id: "PORT & TUNNEL")
            case .controls:   return lang.t("QUICK CONTROLS", id: "KONTROL CEPAT")
            }
        }
    }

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
    @ObservedObject var portManager: PortManager
    @ObservedObject var starPrompt: StarPromptTracker
    var onClose: () -> Void = {}

    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab: MenuTab = .fastLaunch
    @State private var inspectedPresetID: UUID?
    @State private var showLayoutOptions: Bool = false
    @Namespace private var tabIndicatorNS

    private var lang: AppLanguage { settingsStore.language }

    var body: some View {
        Group {
            if coordinator.permissionGranted {
                grantedPanel
            } else {
                ungrantedPanel
            }
        }
        .frame(width: 368)
        .fixedSize(horizontal: false, vertical: true)
        .background(popoverBackdrop)
        .preferredColorScheme(settingsStore.general.appearance.swiftUIColorScheme)
        .onExitCommand { closePanel() }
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

            Group {
                switch selectedTab {
                case .fastLaunch: fastLaunchCard
                case .layouts:    layoutsCard
                case .awake:
                    KeepAwakePopoverCard(
                        controller: keepAwakeController,
                        config: keepAwakeBinding,
                        language: lang,
                        onOpenSettings: {
                            closePanel()
                            appDelegate.openSettings(tab: .keepAwake)
                        }
                    )
                case .ports:
                    PortsPopoverCard(
                        controller: portManager,
                        config: portsBinding,
                        language: lang,
                        onOpenSettings: {
                            closePanel()
                            appDelegate.openSettings(tab: .ports)
                        }
                    )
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
            Image("FloewBrandMark")
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 36, height: 25)
                .foregroundStyle(.primary)
                .accessibilityLabel("Floew")
            Spacer()
        }
        .padding(.top, 2)
        .padding(.bottom, 1)
    }

    private var tabBar: some View {
        HStack(spacing: 3) {
            ForEach(MenuTab.allCases) { tab in
                TabBarSegmentButton(
                    systemName: tab.icon,
                    label: tab.label(in: lang),
                    tooltip: tab.tooltip(in: lang),
                    isSelected: selectedTab == tab,
                    activeDotColor: tab == .awake && keepAwakeController.isActive
                        ? settingsStore.keepAwake.activeIconColor.swiftUIColor
                        : (tab == .ports && portManager.activeTunnelCount > 0
                            ? Color(red: 0.20, green: 0.80, blue: 0.48)
                            : nil),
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
                    let presetList = VStack(spacing: 6) {
                        ForEach(presets) { preset in
                            let isInspected = focusedPreset?.id == preset.id
                            let isRunningPreset = workspaceStore.activeWorkspaceID == preset.id
                            let layout = layoutStore.layouts.first(where: { $0.id == preset.layoutID })
                            let apps = AppBundleResolver.resolvedApps(for: preset)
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
    let isSelected: Bool
    var activeDotColor: Color? = nil
    let namespace: Namespace.ID
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isSelected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            colorScheme == .light
                                ? Color.white
                                : MenuBarContentView.activePillBlue.opacity(0.24)
                        )
                        .shadow(
                            color: colorScheme == .light ? Color.black.opacity(0.08) : Color.clear,
                            radius: 3,
                            y: 1
                        )
                        .matchedGeometryEffect(id: "activeTab", in: namespace)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                }

                HStack(spacing: 4) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: systemName)
                            .font(.system(size: 10.5, weight: .semibold))
                        if let dotColor = activeDotColor {
                            Circle()
                                .fill(dotColor)
                                .frame(width: 5, height: 5)
                                .offset(x: 2.5, y: -1.5)
                        }
                    }
                    Text(label)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(
                    isSelected
                        ? (colorScheme == .light
                            ? MenuBarContentView.activePillBlue
                            : Color(red: 0.36, green: 0.66, blue: 1.0))
                        : Color.primary.opacity(0.68)
                )
            }
            .frame(maxWidth: .infinity)
            .frame(height: 27)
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
