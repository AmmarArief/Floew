import AppKit
import SwiftUI

/// Hosts `UpdateReleaseView` in a frameless translucent macOS window matching
/// Floew's Welcome and Settings chrome.
@MainActor
final class UpdateReleaseWindowController: NSObject, NSWindowDelegate {
    private let updateChecker: UpdateChecker
    private let updateInstaller: UpdateInstaller
    private let settingsVM: SettingsStoreViewModel
    private var window: NSWindow?

    var onInstallRequested: () -> Void = {}

    init(
        updateChecker: UpdateChecker,
        updateInstaller: UpdateInstaller,
        settingsVM: SettingsStoreViewModel
    ) {
        self.updateChecker = updateChecker
        self.updateInstaller = updateInstaller
        self.settingsVM = settingsVM
        super.init()
    }

    func show() {
        if window == nil {
            let root = UpdateReleaseView(
                updateChecker: updateChecker,
                updateInstaller: updateInstaller,
                settingsVM: settingsVM,
                onCancel: { [weak self] in
                    self?.hide()
                },
                onInstall: { [weak self] in
                    self?.onInstallRequested()
                }
            )
            .background(UpdateModalBackdrop().ignoresSafeArea())

            let host = NSHostingController(rootView: root)
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.title = "What's New"
            w.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.setContentSize(NSSize(width: 520, height: 520))
            w.center()
            w.isReleasedWhenClosed = false
            w.delegate = self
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

private struct UpdateModalBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
