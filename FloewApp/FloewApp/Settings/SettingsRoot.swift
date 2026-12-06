import Combine
import SwiftUI
import FloewCore

/// Shared tab state so the menu bar popover can jump straight to a specific
/// Settings tab (e.g. "Manage layouts in Settings" → `.layouts`).
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var selectedTab: SettingsRoot.Tab = .general
}

/// Root view of the Settings window. Grouped sidebar navigation with live search:
/// Essentials (General, Fast Launch, Layouts, Interaction) + Energy (Keep Awake)
/// + App (Keyboard shortcuts, Advanced, About, What's New).
struct SettingsRoot: View {
    enum Tab: String, CaseIterable, Identifiable {
        case general
        case workspaces
        case layouts
        case interaction
        case keepAwake
        case hotkeys
        case advanced
        case about
        case whatsNew

        var id: String { rawValue }

        func title(in lang: AppLanguage) -> String {
            switch self {
            case .general:     return lang.t("General", id: "Umum")
            case .workspaces:  return "Fast Launch"
            case .layouts:     return lang.t("Layouts", id: "Layout")
            case .interaction: return lang.t("Interaction", id: "Interaksi")
            case .keepAwake:   return "Keep Awake"
            case .hotkeys:     return lang.t("Keyboard shortcuts", id: "Pintasan keyboard")
            case .advanced:    return lang.t("Advanced", id: "Lanjutan")
            case .about:       return lang.t("About", id: "Tentang")
            case .whatsNew:    return lang.t("What's New", id: "Yang Baru")
            }
        }

        var symbol: String {
            switch self {
            case .general:     return "gearshape.fill"
            case .workspaces:  return "play.square.stack.fill"
            case .layouts:     return "rectangle.split.2x2"
            case .interaction: return "hand.draw"
            case .keepAwake:   return "sun.max.fill"
            case .hotkeys:     return "command"
            case .advanced:    return "wrench.and.screwdriver"
            case .about:       return "info.circle"
            case .whatsNew:    return "sparkles"
            }
        }

        var searchKeywords: String {
            switch self {
            case .general:     return "general startup login language appearance dark light system glass translucent shortcut feedback update umum bahasa tema gelap terang kaca"
            case .workspaces:  return "fastlaunch workspaces presets apps launch icons triggers pin star preset aplikasi"
            case .layouts:     return "layouts tiling snap halves thirds quads custom split tata letak"
            case .interaction: return "interaction animation smooth duration easing drag swap dock space language bahasa inggris indonesia"
            case .keepAwake:   return "keep awake caffeinate sleep display battery lid power charger pointer timer energi layar baterai tidur"
            case .hotkeys:     return "keyboard shortcuts hotkeys bindings record pintasan"
            case .advanced:    return "advanced backup export import permissions reset accessibility data cadangan izin"
            case .about:       return "about version updates github diagnostics welcome tentang versi pembaruan"
            case .whatsNew:    return "whats new changelog release notes summary added changed baru"
            }
        }
    }

    private static let essentialsTabs: [Tab] = [.general, .workspaces, .layouts, .interaction]
    private static let energyTabs: [Tab] = [.keepAwake]
    private static let appTabs: [Tab] = [.hotkeys, .advanced, .about, .whatsNew]

    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @EnvironmentObject var workspaceVM: WorkspaceStoreViewModel
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @EnvironmentObject var keepAwakeController: KeepAwakeController
    @ObservedObject var navigation: SettingsNavigation
    let calendarPermissionRequester: () async -> Bool
    let reopenWelcome: () -> Void
    let openUpdateModal: () -> Void
    let exportDiagnostics: () async -> Void

    @State private var searchQuery: String = ""

    private var lang: AppLanguage { settingsVM.language }

    private func matchesSearch(_ tab: Tab) -> Bool {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        return tab.title(in: lang).lowercased().contains(q) || tab.searchKeywords.contains(q)
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 6) {
                sidebarSearchField
                    .padding(.horizontal, 12)
                    .padding(.top, 8)

                List(selection: $navigation.selectedTab) {
                    let essentials = Self.essentialsTabs.filter(matchesSearch)
                    if !essentials.isEmpty {
                        Section(lang.t("Essentials", id: "Utama")) {
                            ForEach(essentials) { tab in
                                sidebarRow(tab).tag(tab)
                            }
                        }
                    }

                    let energy = Self.energyTabs.filter(matchesSearch)
                    if !energy.isEmpty {
                        Section(lang.t("Energy", id: "Energi")) {
                            ForEach(energy) { tab in
                                sidebarRow(tab).tag(tab)
                            }
                        }
                    }

                    let appSection = Self.appTabs.filter(matchesSearch)
                    if !appSection.isEmpty {
                        Section(lang.t("App", id: "Aplikasi")) {
                            ForEach(appSection) { tab in
                                sidebarRow(tab).tag(tab)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)

                Divider()
                    .opacity(0.35)
                    .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "globe")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text(lang.t("Language", id: "Bahasa"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    LanguageSegmentedControl(selection: lang, style: .compact) { selected in
                        settingsVM.setLanguage(selected)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 12)
            }
            .navigationSplitViewColumnWidth(min: 222, ideal: 236, max: 272)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch navigation.selectedTab {
                case .general:
                    GeneralTab(
                        openUpdateModal: openUpdateModal,
                        onSelectKeepAwakeTab: { navigation.selectedTab = .keepAwake }
                    )
                case .workspaces:
                    WorkspacesTab(
                        workspaceStore: workspaceVM,
                        layoutStore: layoutVM,
                        calendarPermissionRequester: calendarPermissionRequester
                    )
                case .layouts:
                    LayoutsTab()
                case .interaction:
                    InteractionTab()
                case .keepAwake:
                    KeepAwakeSettingsTab(
                        controller: keepAwakeController,
                        config: Binding(
                            get: { settingsVM.keepAwake },
                            set: { settingsVM.setKeepAwake($0) }
                        ),
                        language: lang
                    )
                case .hotkeys:
                    HotkeysTab()
                case .advanced:
                    AdvancedTab()
                case .about:
                    AboutTab(
                        reopenWelcome: reopenWelcome,
                        openUpdateModal: openUpdateModal,
                        exportDiagnostics: exportDiagnostics,
                        openWhatsNew: { navigation.selectedTab = .whatsNew }
                    )
                case .whatsNew:
                    WhatsNewTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .modifier(DetailTabChrome(
                title: lang.t("Floew Settings", id: "Pengaturan Floew"),
                needsUnifiedToolbarPlaceholder: !tabHasOwnToolbar(navigation.selectedTab)
            ))
        }
        .navigationSplitViewStyle(.balanced)
    }

    private func tabHasOwnToolbar(_ tab: Tab) -> Bool {
        switch tab {
        case .workspaces, .layouts:
            return true
        case .general, .interaction, .keepAwake, .hotkeys, .advanced, .about, .whatsNew:
            return false
        }
    }

    private func sidebarRow(_ tab: Tab) -> some View {
        Label {
            Text(tab.title(in: lang))
                .font(.system(size: 13))
        } icon: {
            Image(systemName: tab.symbol)
                .foregroundStyle(navigation.selectedTab == tab ? .white : Color(red: 0.32, green: 0.62, blue: 1.0))
        }
    }

    private var sidebarSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            TextField(lang.t("Search settings", id: "Cari pengaturan"), text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }
}

private struct DetailTabChrome: ViewModifier {
    let title: String
    let needsUnifiedToolbarPlaceholder: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .navigationTitle(title)
                .scrollContentBackground(.hidden)
                .toolbar {
                    if needsUnifiedToolbarPlaceholder {
                        // Keep the unified NSToolbar mounted on tabs without
                        // toolbar buttons so macOS 26 keeps the sidebar merged
                        // seamlessly behind the close/minimize/zoom controls.
                        ToolbarItem(placement: .primaryAction) {
                            Color.clear
                                .frame(width: 1, height: 1)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                        .sharedBackgroundVisibility(.hidden)
                    }
                }
        } else {
            content
                .navigationTitle(title)
                .toolbar {
                    if needsUnifiedToolbarPlaceholder {
                        ToolbarItem(placement: .automatic) {
                            Color.clear
                                .frame(width: 1, height: 1)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                }
        }
    }
}
