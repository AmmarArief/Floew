import Combine
import SwiftUI
import FloewCore

/// Shared tab state with Back / Forward navigation history so the Settings
/// toolbar supports native `<` / `>` browsing and popover deep-links.
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var selectedTab: SettingsRoot.Tab = .general {
        didSet {
            guard !isNavigatingHistory, oldValue != selectedTab else { return }
            backStack.append(oldValue)
            forwardStack.removeAll()
        }
    }

    @Published private(set) var backStack: [SettingsRoot.Tab] = []
    @Published private(set) var forwardStack: [SettingsRoot.Tab] = []

    private var isNavigatingHistory = false

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(selectedTab)
        isNavigatingHistory = true
        selectedTab = previous
        isNavigatingHistory = false
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(selectedTab)
        isNavigatingHistory = true
        selectedTab = next
        isNavigatingHistory = false
    }
}

/// Root view of the Settings window. Grouped sidebar navigation with live search:
/// Essentials (General, Fast Launch, Layouts, Interaction) + Energy (Keep Awake)
/// + App (Keyboard shortcuts, Advanced, About, What's New).
struct SettingsRoot: View {
    enum Tab: String, CaseIterable, Identifiable {
        case general
        case menuBar
        case workspaces
        case layouts
        case interaction
        case sound
        case lyricsBar
        case keepAwake
        case ports
        case radar
        case hotkeys
        case advanced
        case about
        case whatsNew

        var id: String { rawValue }

        func title(in lang: AppLanguage) -> String {
            switch self {
            case .general:     return lang.t("General", id: "Umum")
            case .menuBar:     return lang.t("Menu bar", id: "Menu bar")
            case .workspaces:  return "Fast Launch"
            case .layouts:     return lang.t("Layouts", id: "Layout")
            case .interaction: return lang.t("Interaction", id: "Interaksi")
            case .sound:       return lang.t("Sound Studio", id: "Sound Studio")
            case .lyricsBar:   return lang.t("Lyrics Bar", id: "Lyrics Bar")
            case .keepAwake:   return "Keep Awake"
            case .ports:       return lang.t("Ports & Tunnels", id: "Port & Tunnel")
            case .radar:       return "Radar"
            case .hotkeys:     return lang.t("Keyboard shortcuts", id: "Pintasan keyboard")
            case .advanced:    return lang.t("Advanced", id: "Lanjutan")
            case .about:       return lang.t("About", id: "Tentang")
            case .whatsNew:    return lang.t("What's New", id: "Yang Baru")
            }
        }

        var symbol: String {
            switch self {
            case .general:     return "gearshape.fill"
            case .menuBar:     return "menubar.rectangle"
            case .workspaces:  return "play.square.stack.fill"
            case .layouts:     return "rectangle.split.2x2"
            case .interaction: return "hand.draw"
            case .sound:       return "speaker.wave.2.fill"
            case .lyricsBar:   return "music.note.list"
            case .keepAwake:   return "sun.max.fill"
            case .ports:       return "network"
            case .radar:       return "antenna.radiowaves.left.and.right"
            case .hotkeys:     return "command"
            case .advanced:    return "wrench.and.screwdriver"
            case .about:       return "info.circle"
            case .whatsNew:    return "sparkles"
            }
        }

        var searchKeywords: String {
            switch self {
            case .general:     return "general startup login language appearance dark light system glass translucent shortcut feedback update umum bahasa tema gelap terang kaca"
            case .menuBar:     return "menu bar tabs order reorder customize icon hide show status bar popover urutan ikon"
            case .workspaces:  return "fastlaunch workspaces presets apps launch icons triggers pin star preset aplikasi"
            case .layouts:     return "layouts tiling snap halves thirds quads custom split tata letak"
            case .interaction: return "interaction animation smooth duration easing drag swap dock space language bahasa inggris indonesia"
            case .sound:       return "sound volume mixer audio boost solo mute microphone output speaker bluetooth coreaudio suara"
            case .lyricsBar:   return "lyrics bar karaoke spotify apple music youtube music lrclib netease spotlight notch 3 finger tap romanization lirik lagu"
            case .keepAwake:   return "keep awake caffeinate sleep display battery lid power charger pointer timer energi layar baterai tidur"
            case .ports:       return "ports tunnels cloudflare cloudflared local kill lsof tree view dev server portkiller port tunnel lokal"
            case .radar:       return "radar agents builds projects git repo worktree cache cleaner deriveddata target node_modules herdr omp claude agy commandcode proyek agen"
            case .hotkeys:     return "keyboard shortcuts hotkeys bindings record pintasan"
            case .advanced:    return "advanced backup export import permissions reset accessibility data cadangan izin"
            case .about:       return "about version updates github diagnostics welcome tentang versi pembaruan"
            case .whatsNew:    return "whats new changelog release notes summary added changed baru"
            }
        }
    }

    private static let essentialsTabs: [Tab] = [.general, .menuBar, .workspaces, .layouts, .interaction]
    private static let utilityTabs: [Tab] = [.sound, .lyricsBar, .keepAwake, .ports, .radar]
    private static let appTabs: [Tab] = [.hotkeys, .advanced, .about, .whatsNew]

    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @EnvironmentObject var workspaceVM: WorkspaceStoreViewModel
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @EnvironmentObject var keepAwakeController: KeepAwakeController
    @EnvironmentObject var soundStudioController: SoundStudioController
    @EnvironmentObject var portManager: PortManager
    @EnvironmentObject var radarManager: RadarManager
    @EnvironmentObject var lyricsBarManager: LyricsBarManager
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
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                    .padding(.bottom, 2)

                List(selection: $navigation.selectedTab) {
                    let essentials = Self.essentialsTabs.filter(matchesSearch)
                    if !essentials.isEmpty {
                        Section(lang.t("Essentials", id: "Utama")) {
                            ForEach(essentials) { tab in
                                sidebarRow(tab).tag(tab)
                            }
                        }
                    }

                    let utilities = Self.utilityTabs.filter(matchesSearch)
                    if !utilities.isEmpty {
                        Section(lang.t("Utilities", id: "Utilitas")) {
                            ForEach(utilities) { tab in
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
            .frame(minWidth: 224)
            .navigationSplitViewColumnWidth(min: 228, ideal: 244, max: 280)
        } detail: {
            Group {
                switch navigation.selectedTab {
                case .general:
                    GeneralTab(
                        openUpdateModal: openUpdateModal,
                        onSelectKeepAwakeTab: { navigation.selectedTab = .keepAwake }
                    )
                case .menuBar:
                    MenuBarSettingsTab(settingsVM: settingsVM)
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
                case .sound:
                    SoundSettingsTab(
                        controller: soundStudioController,
                        settingsVM: settingsVM
                    )
                case .lyricsBar:
                    LyricsBarSettingsTab(
                        settingsVM: settingsVM,
                        controller: lyricsBarManager
                    )
                case .keepAwake:
                    KeepAwakeSettingsTab(
                        controller: keepAwakeController,
                        config: Binding(
                            get: { settingsVM.keepAwake },
                            set: { settingsVM.setKeepAwake($0) }
                        ),
                        language: lang
                    )
                case .ports:
                    PortsSettingsTab(
                        controller: portManager,
                        settingsVM: settingsVM
                    )
                case .radar:
                    RadarSettingsTab(
                        settingsVM: settingsVM,
                        controller: radarManager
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
                navigation: navigation,
                lang: lang
            ))
        }
        .navigationSplitViewStyle(.balanced)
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
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(lang.t("Search settings", id: "Cari pengaturan"), text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .frame(maxWidth: .infinity, alignment: .leading)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(Color.primary.opacity(0.075))
        )
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
        )
    }
}

private struct DetailTabChrome: ViewModifier {
    let title: String
    @ObservedObject var navigation: SettingsNavigation
    let lang: AppLanguage

    func body(content: Content) -> some View {
        let base = content
            .navigationTitle(title)
            .toolbar {
                ToolbarItemGroup(placement: .navigation) {
                    Button {
                        navigation.goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(!navigation.canGoBack)
                    .help(lang.t("Back", id: "Kembali"))

                    Button {
                        navigation.goForward()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(!navigation.canGoForward)
                    .help(lang.t("Forward", id: "Maju"))
                }
            }

        if #available(macOS 26.0, *) {
            base.scrollContentBackground(.hidden)
        } else {
            base
        }
    }
}
