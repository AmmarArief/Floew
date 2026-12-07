import AppKit
import Combine
import FloewCore
import SwiftUI

/// Owns Floew's `NSStatusItem` and anchored `NSPopover`.
///
/// Replaces SwiftUI `MenuBarExtra(.window)` so macOS anchors the popover
/// centered directly beneath Floew's menu bar icon with the native top caret
/// arrow pointing at the status button.
///
/// The SwiftUI hierarchy and its Metal-backed hosting view are created on the
/// first `open()` and released again in `popoverDidClose`, so a closed popover
/// costs no layer tree, no backing store and no SwiftUI observation graph.
@MainActor
final class MenuBarPopoverController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let appDelegate: AppDelegate
    private let coordinator: Coordinator
    private let workspaceStore: WorkspaceStoreViewModel
    private let layoutStore: LayoutStoreViewModel
    private let settingsStore: SettingsStoreViewModel
    private let keepAwakeController: KeepAwakeController
    private let soundStudioController: SoundStudioController
    private let portManager: PortManager
    private let starPrompt: StarPromptTracker
    private let updateChecker: UpdateChecker
    private let updateInstaller: UpdateInstaller

    private var hostingController: NSHostingController<AnyView>?
    private var statusIconCancellables = Set<AnyCancellable>()
    nonisolated(unsafe) private var globalClickMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?

    private var lastPresentation: StatusPresentation?
    private var cachedBaseImages: [StatusIconSource: NSImage] = [:]
    private var cachedTintedImages: [TintedImageKey: NSImage] = [:]

    private static let updateRed = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0)
    private static let floewIconSize = NSSize(width: 26, height: 18)
    private static let symbolIconSize = NSSize(width: 18, height: 18)

    private enum StatusIconSource: Hashable {
        case floew
        case sfSymbol(String)
    }

    /// Everything that decides how the status item looks. Recomputed on each
    /// publisher event and compared, so unchanged state never re-rasterizes
    /// the icon or rewrites the button title.
    private struct StatusPresentation: Equatable {
        let badgeText: String?
        let source: StatusIconSource
        let tint: NSColor?
        let toolTip: String
        let squareLength: Bool
    }

    private struct TintedImageKey: Hashable {
        let source: StatusIconSource
        let redComponent: Double
        let greenComponent: Double
        let blueComponent: Double
        let alphaComponent: Double
        let width: Double
        let height: Double
    }

    init(
        appDelegate: AppDelegate,
        coordinator: Coordinator,
        workspaceStore: WorkspaceStoreViewModel,
        layoutStore: LayoutStoreViewModel,
        settingsStore: SettingsStoreViewModel,
        keepAwakeController: KeepAwakeController,
        soundStudioController: SoundStudioController,
        portManager: PortManager,
        starPrompt: StarPromptTracker,
        updateChecker: UpdateChecker,
        updateInstaller: UpdateInstaller
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        self.appDelegate = appDelegate
        self.coordinator = coordinator
        self.workspaceStore = workspaceStore
        self.layoutStore = layoutStore
        self.settingsStore = settingsStore
        self.keepAwakeController = keepAwakeController
        self.soundStudioController = soundStudioController
        self.portManager = portManager
        self.starPrompt = starPrompt
        self.updateChecker = updateChecker
        self.updateInstaller = updateInstaller
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.toolTip = "Floew"
            button.setAccessibilityTitle("Floew")
        }

        let refreshStatus: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.updateStatusIcon(
                freeMode: self.coordinator.freeMode,
                availableVersion: self.updateChecker.availableVersion,
                isInstalling: self.updateInstaller.isInstalling
            )
        }

        refreshStatus()

        Publishers.CombineLatest3(
            coordinator.$freeMode,
            updateChecker.$availableVersion,
            updateInstaller.$isInstalling
        )
        .receive(on: DispatchQueue.main)
        .sink { _ in refreshStatus() }
        .store(in: &statusIconCancellables)

        Publishers.CombineLatest4(
            keepAwakeController.$isActive,
            keepAwakeController.$isPausedForLock,
            keepAwakeController.$remainingSeconds,
            settingsStore.$keepAwake
        )
        .receive(on: DispatchQueue.main)
        .sink { _ in refreshStatus() }
        .store(in: &statusIconCancellables)

        settingsStore.$menuBar
            .map(\.menuBarIconSymbol)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { _ in refreshStatus() }
            .store(in: &statusIconCancellables)

        popover.appearance = settingsStore.general.appearance.nsAppearance
        settingsStore.$general
            .map(\.appearance)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] appearance in
                self?.popover.appearance = appearance.nsAppearance
            }
            .store(in: &statusIconCancellables)
    }

    deinit {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp,
           settingsStore.keepAwake.rightClickMenuBarToToggle {
            if popover.isShown { close() }
            keepAwakeController.toggleDefault()
            return
        }
        if popover.isShown {
            close()
        } else {
            open()
        }
    }

    func toggle() {
        if popover.isShown {
            close()
        } else {
            open()
        }
    }

    func open() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.contentViewController?.view.window?.makeKey()
            return
        }
        popover.appearance = settingsStore.general.appearance.nsAppearance
        keepAwakeController.refreshEnvironment()
        updateChecker.checkIfStale()
        // Build the SwiftUI tree on demand; the previous `popoverDidClose`
        // released it so a closed popover holds no hosting view.
        let host = hostingController ?? makeHostingController()
        hostingController = host
        popover.contentViewController = host
        // Refresh preferred size before presenting so the first frame matches content.
        let fitting = host.view.fittingSize
        if fitting.width > 0, fitting.height > 0 {
            popover.contentSize = fitting
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        host.view.window?.makeKey()
        installDismissMonitors()
    }

    func close() {
        popover.performClose(nil)
        removeDismissMonitors()
    }

    // MARK: - NSPopoverDelegate

    func popoverDidClose(_ notification: Notification) {
        removeDismissMonitors()
        // A queued close notification can land after a fresh `open()`; only
        // tear down when the popover really is closed.
        guard !popover.isShown else { return }
        // Drop the hosting view, its SwiftUI graph, environment subscriptions
        // and the layer backing store until the popover is opened again.
        popover.contentViewController = nil
        hostingController = nil
    }

    // MARK: - Private

    private func makeHostingController() -> NSHostingController<AnyView> {
        let content = AnyView(
            MenuBarContentView(
                coordinator: coordinator,
                updateChecker: updateChecker,
                updateInstaller: updateInstaller,
                workspaceStore: workspaceStore,
                layoutStore: layoutStore,
                settingsStore: settingsStore,
                keepAwakeController: keepAwakeController,
                soundStudioController: soundStudioController,
                portManager: portManager,
                starPrompt: starPrompt,
                onClose: { [weak self] in
                    self?.close()
                },
                onPreferredHeightChange: { [weak self] height in
                    self?.updatePopoverHeight(height)
                }
            )
            .environmentObject(coordinator)
            .environmentObject(appDelegate)
            .environmentObject(keepAwakeController)
            .environmentObject(soundStudioController)
            .environmentObject(portManager)
            .environmentObject(updateChecker)
            .environmentObject(updateInstaller)
        )
        let hostingController = NSHostingController(rootView: content)
        // We drive `popover.contentSize` ourselves inside `NSAnimationContext` so
        // switching between tabs of different heights animates smoothly instead of snapping.
        hostingController.sizingOptions = []
        return hostingController
    }

    private func updatePopoverHeight(_ height: CGFloat) {
        let clamped = min(max(height.rounded(), 180), 760)
        let target = NSSize(width: 328, height: clamped)
        guard abs(popover.contentSize.height - target.height) > 0.5
            || abs(popover.contentSize.width - target.width) > 0.5 else { return }
        if popover.isShown {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.24
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                context.allowsImplicitAnimation = true
                popover.contentSize = target
            }
        } else {
            popover.contentSize = target
        }
    }

    private func updateStatusIcon(freeMode: Bool, availableVersion: String?, isInstalling: Bool) {
        guard let button = statusItem.button else { return }

        let keepAwakeConfig = settingsStore.keepAwake
        let keepAwakeRunning = keepAwakeController.isActive && !keepAwakeController.isPausedForLock
        let badgeText = keepAwakeConfig.showRemainingTimeInMenuBar ? keepAwakeController.menuBarBadgeText : nil
        let hasBadge = !(badgeText?.isEmpty ?? true)

        let idleSource: StatusIconSource = {
            if let customSymbol = settingsStore.menuBar.menuBarIconSymbol {
                return .sfSymbol(customSymbol)
            }
            return .floew
        }()

        let source: StatusIconSource
        let tint: NSColor?
        let toolTip: String
        if let version = availableVersion, !isInstalling {
            source = idleSource
            tint = Self.updateRed
            toolTip = "Floew — Update v\(version) available"
        } else if keepAwakeRunning {
            source = keepAwakeConfig.activeIconStyle.symbolName.map(StatusIconSource.sfSymbol) ?? .floew
            let rgb = keepAwakeConfig.activeIconColor.rgb
            tint = NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            if let badge = keepAwakeController.menuBarBadgeText {
                toolTip = "Floew — Keep Awake (\(badge))"
            } else {
                toolTip = "Floew — Keep Awake"
            }
        } else {
            source = idleSource
            tint = nil
            if isInstalling {
                toolTip = "Floew — Updating…"
            } else {
                toolTip = freeMode ? "Floew — Layouts paused" : "Floew"
            }
        }

        let presentation = StatusPresentation(
            badgeText: hasBadge ? badgeText : nil,
            source: source,
            tint: tint,
            toolTip: toolTip,
            squareLength: !(hasBadge || source == .floew)
        )
        guard presentation != lastPresentation else { return }
        lastPresentation = presentation

        if let badge = presentation.badgeText {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            button.attributedTitle = NSAttributedString(
                string: " \(badge)",
                attributes: [.font: font]
            )
            button.imagePosition = .imageLeading
        } else {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            button.imagePosition = .imageOnly
        }

        let base = statusBaseImage(source: source)
        let targetSize: NSSize
        if source == .floew {
            targetSize = Self.floewIconSize
        } else if let baseSize = base?.size, baseSize.width > 0, baseSize.height > 0 {
            let scale = min(Self.symbolIconSize.height / baseSize.height, 1.25)
            targetSize = NSSize(
                width: max(ceil(baseSize.width * scale), Self.symbolIconSize.width),
                height: Self.symbolIconSize.height
            )
        } else {
            targetSize = Self.symbolIconSize
        }
        let useSquareLength = presentation.squareLength && targetSize.width <= Self.symbolIconSize.width
        statusItem.length = useSquareLength ? NSStatusItem.squareLength : NSStatusItem.variableLength

        if let tint {
            if let tinted = tintedStatusImage(source: source, tint: tint, size: targetSize) {
                button.image = tinted
            }
        } else if let base {
            let copy = base.copy() as? NSImage ?? base
            if source == .floew {
                copy.size = Self.floewIconSize
            }
            copy.isTemplate = true
            button.image = copy
        }

        button.toolTip = presentation.toolTip
    }

    private func statusBaseImage(source: StatusIconSource) -> NSImage? {
        if let cached = cachedBaseImages[source] { return cached }
        let image: NSImage?
        switch source {
        case .floew:
            image = NSImage(named: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Floew")
        case .sfSymbol(let symbolName):
            if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Floew") {
                let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
                image = symbol.withSymbolConfiguration(config) ?? symbol
            } else {
                image = NSImage(named: "MenuBarIcon")
            }
        }
        if let image { cachedBaseImages[source] = image }
        return image
    }

    private func tintedStatusImage(source: StatusIconSource, tint: NSColor, size: NSSize) -> NSImage? {
        guard let base = statusBaseImage(source: source) else { return nil }
        let color = tint.usingColorSpace(.sRGB) ?? tint
        let key = TintedImageKey(
            source: source,
            redComponent: Double(color.redComponent),
            greenComponent: Double(color.greenComponent),
            blueComponent: Double(color.blueComponent),
            alphaComponent: Double(color.alphaComponent),
            width: Double(size.width),
            height: Double(size.height)
        )
        if let cached = cachedTintedImages[key] { return cached }
        let drawRect: NSRect
        if source == .floew || base.size.width <= 0 || base.size.height <= 0 {
            drawRect = NSRect(origin: .zero, size: size)
        } else {
            let scale = min(size.width / base.size.width, size.height / base.size.height)
            let drawSize = NSSize(width: base.size.width * scale, height: base.size.height * scale)
            drawRect = NSRect(
                x: (size.width - drawSize.width) / 2,
                y: (size.height - drawSize.height) / 2,
                width: drawSize.width,
                height: drawSize.height
            )
        }
        let tinted = NSImage(size: size, flipped: false) { rect in
            base.draw(in: drawRect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
        // Bounded by the handful of styles/sizes actually used; keeping the
        // bitmaps alive avoids re-rasterizing on every status change.
        cachedTintedImages[key] = tinted
        return tinted
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.popover.isShown else { return }
                self.close()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            let handled = MainActor.assumeIsolated {
                guard let self, self.popover.isShown else { return false }
                self.close()
                return true
            }
            return handled ? nil : event
        }
    }

    private func removeDismissMonitors() {
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
