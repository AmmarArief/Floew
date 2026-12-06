import AppKit
import SwiftUI
import FloewCore

/// Hosts `OnboardingView` (Accessibility permission setup) in a frameless
/// translucent macOS 26 window matching Floew's Welcome and What's New chrome.
@MainActor
final class OnboardingWindowController {
    private let settingsVM: SettingsStoreViewModel
    private var window: NSWindow?
    var onCheck: () -> Void = {}

    init(settingsStore: SettingsStore) {
        self.settingsVM = SettingsStoreViewModel(store: settingsStore)
    }

    func show() {
        if window == nil {
            let view = OnboardingView(
                settingsVM: settingsVM,
                onGrant: { [weak self] in self?.onCheck() }
            )
            .background(OnboardingBackdrop().ignoresSafeArea())

            let host = NSHostingController(rootView: view)
            host.sizingOptions = [.preferredContentSize]

            let w = NSWindow(contentViewController: host)
            w.title = "Floew"
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.center()
            w.isReleasedWhenClosed = false
            window = w
        }
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func hide() {
        window?.orderOut(nil)
    }
}

private struct OnboardingBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
