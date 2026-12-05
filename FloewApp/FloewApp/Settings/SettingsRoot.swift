import Combine
import SwiftUI

/// Shared tab state so the menu bar popover can jump straight to a specific
/// Settings tab (e.g. "Manage layouts in Settings" → `.layouts`).
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var selectedTab: SettingsRoot.Tab = .workspaces
}

/// Root view of the Settings window. Grouped sidebar navigation with live search:
/// Essentials (Fast Launch, Layouts, Interaction) + App (Keyboard shortcuts, Advanced, About, What's New).
struct SettingsRoot: View {
    enum Tab: String, CaseIterable, Identifiable {
        case workspaces
        case layouts
        case interaction
        case hotkeys
        case advanced
        case about
        case whatsNew

        var id: String { rawValue }

        var title: String {
            switch self {
            case .workspaces:  return "Fast Launch"
            case .layouts:     return "Layouts"
            case .interaction: return "Interaction"
            case .hotkeys:     return "Keyboard shortcuts"
            case .advanced:    return "Advanced"
            case .about:       return "About"
            case .whatsNew:    return "What's New"
            }
        }

        var symbol: String {
            switch self {
            case .workspaces:  return "play.square.stack.fill"
            case .layouts:     return "rectangle.split.2x2"
            case .interaction: return "hand.draw"
            case .hotkeys:     return "command"
            case .advanced:    return "wrench.and.screwdriver"
            case .about:       return "info.circle"
            case .whatsNew:    return "sparkles"
            }
        }

        var searchKeywords: String {
            switch self {
            case .workspaces:  return "fastlaunch workspaces presets apps launch icons triggers pin star"
            case .layouts:     return "layouts tiling snap halves thirds quads custom split"
            case .interaction: return "interaction animation smooth duration easing drag swap dock space"
            case .hotkeys:     return "keyboard shortcuts hotkeys bindings record"
            case .advanced:    return "advanced backup export import permissions reset accessibility data"
            case .about:       return "about version updates github diagnostics welcome"
            case .whatsNew:    return "whats new changelog release notes summary added changed"
            }
        }
    }

    private static let essentialsTabs: [Tab] = [.workspaces, .layouts, .interaction]
    private static let appTabs: [Tab] = [.hotkeys, .advanced, .about, .whatsNew]

    @EnvironmentObject var layoutVM: LayoutStoreViewModel
    @EnvironmentObject var workspaceVM: WorkspaceStoreViewModel
    @ObservedObject var navigation: SettingsNavigation
    let calendarPermissionRequester: () async -> Bool
    let reopenWelcome: () -> Void
    let exportDiagnostics: () async -> Void

    @State private var searchQuery: String = ""

    private func matchesSearch(_ tab: Tab) -> Bool {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        return tab.title.lowercased().contains(q) || tab.searchKeywords.contains(q)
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
                        Section("Essentials") {
                            ForEach(essentials) { tab in
                                sidebarRow(tab).tag(tab)
                            }
                        }
                    }

                    let appSection = Self.appTabs.filter(matchesSearch)
                    if !appSection.isEmpty {
                        Section("App") {
                            ForEach(appSection) { tab in
                                sidebarRow(tab).tag(tab)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 218, max: 250)
        } detail: {
            Group {
                switch navigation.selectedTab {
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
                case .hotkeys:
                    HotkeysTab()
                case .advanced:
                    AdvancedTab()
                case .about:
                    AboutTab(
                        reopenWelcome: reopenWelcome,
                        exportDiagnostics: exportDiagnostics,
                        openWhatsNew: { navigation.selectedTab = .whatsNew }
                    )
                case .whatsNew:
                    WhatsNewTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .modifier(DetailTabChrome())
        }
    }

    private func sidebarRow(_ tab: Tab) -> some View {
        Label {
            Text(tab.title)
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
            TextField("Search settings", text: $searchQuery)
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
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .navigationTitle("settings.window.title")
                .scrollContentBackground(.hidden)
        } else {
            content
        }
    }
}
