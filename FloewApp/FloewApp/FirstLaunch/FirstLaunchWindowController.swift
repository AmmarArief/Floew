import AppKit
import SwiftUI

/// Owns the frameless-titlebar `NSWindow` for the Welcome screen.
///
/// Reuses a single window across `show()` calls so "Review welcome" in
/// Settings → About reopens cleanly without reallocating. `afterDismiss`
/// runs once per presentation regardless of whether the user clicks an action
/// button or closes the window via the traffic light.
@MainActor
final class FirstLaunchWindowController: NSObject, NSWindowDelegate {
    private let settingsVM: SettingsStoreViewModel
    private var window: NSWindow?
    private var didFireDismissForCurrentShow = false

    init(settingsVM: SettingsStoreViewModel) {
        self.settingsVM = settingsVM
        super.init()
    }

    /// Invoked when the user clicks "Open Settings". Wired by `AppDelegate`
    /// to open Settings on the Fast Launch tab.
    var onOpenSettings: () -> Void = {}

    /// Fires after dismissal so `AppDelegate` can chain the Accessibility
    /// prompt if permission is still missing.
    var afterDismiss: () -> Void = {}

    func show() {
        didFireDismissForCurrentShow = false
        if window == nil {
            let w = NSWindow(contentViewController: makeHostingController())
            w.title = String(localized: "welcome.title")
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.setContentSize(NSSize(width: 520, height: 540))
            w.center()
            w.isReleasedWhenClosed = false
            w.delegate = self
            window = w
        } else if let w = window, w.contentViewController == nil {
            // Rebuild the SwiftUI tree dropped by the previous close.
            let frame = w.frame
            w.contentViewController = makeHostingController()
            w.setFrame(frame, display: false)
        }
        window?.center()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func hide() {
        window?.orderOut(nil)
        scheduleContentTeardown()
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        fireDismissOnce()
        scheduleContentTeardown()
    }

    private func scheduleContentTeardown() {
        // Runs after close/orderOut completes: a hidden welcome window must not
        // keep its SwiftUI graph and translucent HUD backdrop alive.
        Task { @MainActor [weak self] in
            guard let window = self?.window, !window.isVisible else { return }
            window.contentViewController = nil
        }
    }

    // MARK: - Private

    private func makeHostingController() -> NSViewController {
        let view = AnyView(
            FirstLaunchView(
                onDismiss: { [weak self] in
                    self?.dismiss(openSettingsAfter: false)
                },
                onOpenSettings: { [weak self] in
                    self?.dismiss(openSettingsAfter: true)
                }
            )
            .environmentObject(settingsVM)
            .background(WelcomeBackdrop().ignoresSafeArea())
        )
        let host = NSHostingController(rootView: view)
        // macOS 26 Tahoe constraint-loop guard (see OnboardingWindowController).
        host.sizingOptions = []
        return host
    }

    private func dismiss(openSettingsAfter: Bool) {
        hide()
        if openSettingsAfter {
            onOpenSettings()
        }
        fireDismissOnce()
    }

    private func fireDismissOnce() {
        guard !didFireDismissForCurrentShow else { return }
        didFireDismissForCurrentShow = true
        afterDismiss()
    }
}

private struct WelcomeBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
