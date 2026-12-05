import SwiftUI
import FloewCore

@main
struct FloewAppEntry: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        // The status bar icon and anchored NSPopover are owned by
        // `AppDelegate.menuBarController`. Keep an empty Settings scene only
        // to satisfy SwiftUI's `App` lifecycle and route Cmd-, to our custom
        // `SettingsWindowController`.
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    delegate.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
