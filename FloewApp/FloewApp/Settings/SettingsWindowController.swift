import AppKit
import Combine
import FloewCore
import SwiftUI

/// Hosts `SettingsRoot` in a real `NSWindow` (rather than a `Settings { }` Scene)
/// so the menu-bar app stays in `.accessory` activation policy by default and
/// only flips to `.regular` while the Settings window is on screen — avoiding a
/// permanent Dock icon for a menu-bar utility.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let coordinator: Coordinator
    private let layoutVM: LayoutStoreViewModel
    private let settingsVM: SettingsStoreViewModel
    private let workspaceVM: WorkspaceStoreViewModel
    private let keepAwakeController: KeepAwakeController
    private let soundStudioController: SoundStudioController
    private let portManager: PortManager
    private let radarManager: RadarManager
    private let lyricsBarManager: LyricsBarManager
    private let launchAtLogin: LaunchAtLoginController
    private let updateChecker: UpdateChecker
    private let navigation: SettingsNavigation
    private var appearanceCancellable: AnyCancellable?
    /// Rebuilds the SwiftUI host on demand. The host is dropped when the window
    /// closes (see `windowWillClose`) so a closed Settings window keeps no view
    /// tree, no `NSVisualEffectView` backing store and no layer memory.
    private var makeContent: () -> NSViewController

    init(
        coordinator: Coordinator,
        layoutVM: LayoutStoreViewModel,
        settingsVM: SettingsStoreViewModel,
        workspaceVM: WorkspaceStoreViewModel,
        keepAwakeController: KeepAwakeController,
        soundStudioController: SoundStudioController,
        portManager: PortManager,
        radarManager: RadarManager,
        lyricsBarManager: LyricsBarManager,
        launchAtLogin: LaunchAtLoginController,
        updateChecker: UpdateChecker,
        calendarPermissionRequester: @escaping () async -> Bool,
        reopenWelcome: @escaping () -> Void,
        openUpdateModal: @escaping () -> Void,
        exportDiagnostics: @escaping () async -> Void
    ) {
        self.coordinator = coordinator
        self.layoutVM = layoutVM
        self.settingsVM = settingsVM
        self.workspaceVM = workspaceVM
        self.keepAwakeController = keepAwakeController
        self.soundStudioController = soundStudioController
        self.portManager = portManager
        self.radarManager = radarManager
        self.lyricsBarManager = lyricsBarManager
        self.launchAtLogin = launchAtLogin
        self.updateChecker = updateChecker
        let navigation = SettingsNavigation()
        self.navigation = navigation
        self.makeContent = {
            let host = NSHostingController(
                rootView: SettingsRoot(
                    navigation: navigation,
                    calendarPermissionRequester: calendarPermissionRequester,
                    reopenWelcome: reopenWelcome,
                    openUpdateModal: openUpdateModal,
                    exportDiagnostics: exportDiagnostics
                )
                    .modifier(WindowBackdrop())
                    .environmentObject(coordinator)
                    .environmentObject(layoutVM)
                    .environmentObject(settingsVM)
                    .environmentObject(workspaceVM)
                    .environmentObject(keepAwakeController)
                    .environmentObject(soundStudioController)
                    .environmentObject(portManager)
                    .environmentObject(radarManager)
                    .environmentObject(lyricsBarManager)
                    .environmentObject(launchAtLogin)
                    .environmentObject(updateChecker)
            )
            // AppKit owns this resizable window's frame (`setContentSize` / `minSize`).
            // Disabling SwiftUI->NSWindow intrinsic sizing constraints prevents a
            // macOS 26 Tahoe `_postWindowNeedsUpdateConstraints` display-cycle crash
            // when live text lengths change (e.g. switching English <-> Indonesian).
            host.sizingOptions = []
            return host
        }
        let host = self.makeContent()
        // The hosting controller MUST be the window's root `contentViewController`.
        // `NSHostingController` only bridges its SwiftUI `.toolbar` content into
        // `view.window.toolbar` when it owns the window's content; as a *child*
        // view controller the bridge never happens and every toolbar button
        // silently disappears (issue #4 — regressed v0.7.2 through v0.7.4, when
        // the macOS 26 translucency backdrop was an NSVisualEffectView container
        // VC wrapping this host). The backdrop is now a SwiftUI background layer
        // instead, which keeps the toolbar bridge intact.
        let window = NSWindow(contentViewController: host)
        window.setContentSize(NSSize(width: 900, height: 650))
        window.minSize = NSSize(width: 780, height: 540)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = String(localized: "settings.window.title")
        window.isReleasedWhenClosed = false
        if #available(macOS 26.0, *) {
            // Tahoe-style chrome: unified glass toolbar with native sidebar toggle,
            // Back/Forward history buttons, and floating sidebar card below.
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .visible
            window.toolbarStyle = .unified
        }
        super.init(window: window)
        window.delegate = self
        window.appearance = settingsVM.general.appearance.nsAppearance
        appearanceCancellable = settingsVM.$general
            .map(\.appearance)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] appearance in
                self?.window?.appearance = appearance.nsAppearance
            }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported for SettingsWindowController")
    }

    func show(tab: SettingsRoot.Tab? = nil) {
        if let tab {
            navigation.selectedTab = tab
        }
        keepAwakeController.refreshEnvironment()
        reattachContentIfNeeded()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Teardown happens after the close finishes; doing it inside
        // `windowWillClose` would detach the view the window is still using.
        Task { @MainActor [weak self] in
            self?.detachContentIfClosed()
        }
    }

    // MARK: - Content lifecycle

    private func reattachContentIfNeeded() {
        guard let window, window.contentViewController == nil else { return }
        let frame = window.frame
        window.contentViewController = makeContent()
        // `contentViewController` re-lays out the content view; restore the
        // user's window frame so reopening never resizes or jumps.
        window.setFrame(frame, display: false)
    }

    private func detachContentIfClosed() {
        guard let window, !window.isVisible, window.contentViewController != nil else { return }
        window.toolbar = nil
        window.contentViewController = nil
    }
}

/// Whole-window translucency on macOS 26, applied as a SwiftUI background rather
/// than an AppKit container view controller — see the toolbar-bridge note in
/// `SettingsWindowController.init`. `SwiftUI.containerBackground(for: .window)`
/// still does not bridge into a manually hosted `NSWindow`, so the material is
/// an `NSVisualEffectView` behind the SwiftUI hierarchy, whose own backgrounds
/// stay clear (see `DetailTabChrome` in `SettingsRoot`). No-op on macOS 14/15.
private struct WindowBackdrop: ViewModifier {
    @EnvironmentObject var settingsVM: SettingsStoreViewModel
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isLight = settingsVM.general.appearance == .light
            || (settingsVM.general.appearance == .system && colorScheme == .light)

        content
            .preferredColorScheme(settingsVM.general.appearance.swiftUIColorScheme)
            .background {
                if #available(macOS 26.0, *), settingsVM.general.translucentWindows {
                    ZStack {
                        VisualEffectBackdrop()
                        if isLight {
                            Color.white.opacity(0.42)
                        }
                    }
                    .ignoresSafeArea()
                } else {
                    (isLight
                        ? Color(red: 0.955, green: 0.96, blue: 0.975)
                        : Color(nsColor: .windowBackgroundColor))
                        .ignoresSafeArea()
                }
            }
    }
}

private struct VisualEffectBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
