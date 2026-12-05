import SwiftUI
import FloewCore

@main
struct FloewAppEntry: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(
                coordinator: delegate.coordinator,
                workspaceStore: delegate.workspaceVM,
                layoutStore: delegate.layoutVM,
                settingsStore: delegate.settingsVM,
                starPrompt: delegate.starPrompt
            )
            .environmentObject(delegate.coordinator)
            .environmentObject(delegate)
            .environmentObject(delegate.updateChecker)
            .environmentObject(delegate.updateInstaller)
        } label: {
            MenuBarLabel(coordinator: delegate.coordinator)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Wraps the menu bar icon so it can observe `Coordinator.freeMode`
/// and swap to a "paused" glyph when Free Mode is active.
private struct MenuBarLabel: View {
    @ObservedObject var coordinator: Coordinator

    var body: some View {
        if coordinator.freeMode {
            Image(systemName: "pause.rectangle")
        } else {
            Image("MenuBarIcon")
                .renderingMode(.template)
        }
    }
}
