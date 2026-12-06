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
            // Keep AppKit in control of this window's frame. On macOS 26 Tahoe,
            // combining `.preferredContentSize` with `.fullSizeContentView` +
            // `NSVisualEffectView().ignoresSafeArea()` triggers an infinite
            // `_postWindowNeedsUpdateConstraints` loop whenever SwiftUI text
            // changes height (e.g. toggling English <-> Indonesian).
            host.sizingOptions = []

            let w = NSWindow(contentViewController: host)
            w.title = "Floew"
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.setContentSize(NSSize(width: 500, height: 550))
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
        window = nil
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
