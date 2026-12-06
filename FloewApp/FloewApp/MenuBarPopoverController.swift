import AppKit
import Combine
import FloewCore
import SwiftUI

/// Owns Floew's `NSStatusItem` and anchored `NSPopover`.
///
/// Replaces SwiftUI `MenuBarExtra(.window)` so macOS anchors the popover
/// centered directly beneath Floew's menu bar icon with the native top caret
/// arrow pointing at the status button.
@MainActor
final class MenuBarPopoverController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let settingsStore: SettingsStoreViewModel
    private let keepAwakeController: KeepAwakeController
    private var statusIconCancellables = Set<AnyCancellable>()
    nonisolated(unsafe) private var globalClickMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?

    private static let updateRed = NSColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0)
    private static let floewIconSize = NSSize(width: 26, height: 18)
    private static let symbolIconSize = NSSize(width: 18, height: 18)

    init(
        appDelegate: AppDelegate,
        coordinator: Coordinator,
        workspaceStore: WorkspaceStoreViewModel,
        layoutStore: LayoutStoreViewModel,
        settingsStore: SettingsStoreViewModel,
        keepAwakeController: KeepAwakeController,
        starPrompt: StarPromptTracker,
        updateChecker: UpdateChecker,
        updateInstaller: UpdateInstaller
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        self.settingsStore = settingsStore
        self.keepAwakeController = keepAwakeController
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        let contentView = MenuBarContentView(
            coordinator: coordinator,
            updateChecker: updateChecker,
            updateInstaller: updateInstaller,
            workspaceStore: workspaceStore,
            layoutStore: layoutStore,
            settingsStore: settingsStore,
            keepAwakeController: keepAwakeController,
            starPrompt: starPrompt,
            onClose: { [weak self] in
                self?.close()
            }
        )
        .environmentObject(coordinator)
        .environmentObject(appDelegate)
        .environmentObject(keepAwakeController)
        .environmentObject(updateChecker)
        .environmentObject(updateInstaller)

        let hostingController = NSHostingController(rootView: contentView)
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.toolTip = "Floew"
            button.setAccessibilityTitle("Floew")
        }

        let refreshStatus: @MainActor () -> Void = { [weak self, weak coordinator, weak updateChecker, weak updateInstaller] in
            guard let self, let coordinator, let updateChecker, let updateInstaller else { return }
            self.updateStatusIcon(
                freeMode: coordinator.freeMode,
                availableVersion: updateChecker.availableVersion,
                isInstalling: updateInstaller.isInstalling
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
        popover.appearance = settingsStore.general.appearance.nsAppearance
        // Refresh preferred size before presenting so the first frame matches content.
        if let hostingView = popover.contentViewController?.view {
            let fitting = hostingView.fittingSize
            if fitting.width > 0, fitting.height > 0 {
                popover.contentSize = fitting
            }
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installDismissMonitors()
    }

    func close() {
        popover.performClose(nil)
        removeDismissMonitors()
    }

    // MARK: - NSPopoverDelegate

    func popoverDidClose(_ notification: Notification) {
        removeDismissMonitors()
    }

    // MARK: - Private

    private func updateStatusIcon(freeMode: Bool, availableVersion: String?, isInstalling: Bool) {
        guard let button = statusItem.button else { return }

        let keepAwakeConfig = settingsStore.keepAwake
        let keepAwakeRunning = keepAwakeController.isActive && !keepAwakeController.isPausedForLock
        let badgeText = keepAwakeConfig.showRemainingTimeInMenuBar ? keepAwakeController.menuBarBadgeText : nil

        let hasBadge: Bool
        if let badgeText, !badgeText.isEmpty {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            button.attributedTitle = NSAttributedString(
                string: " \(badgeText)",
                attributes: [.font: font]
            )
            button.imagePosition = .imageLeading
            hasBadge = true
        } else {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            button.imagePosition = .imageOnly
            hasBadge = false
        }

        let activeStyle: KeepAwakeIconStyle
        if availableVersion != nil, !isInstalling {
            activeStyle = .floew
        } else if keepAwakeRunning {
            activeStyle = keepAwakeConfig.activeIconStyle
        } else {
            activeStyle = .floew
        }

        let targetSize = (activeStyle == .floew) ? Self.floewIconSize : Self.symbolIconSize
        statusItem.length = (hasBadge || activeStyle == .floew)
            ? NSStatusItem.variableLength
            : NSStatusItem.squareLength

        if let version = availableVersion, !isInstalling {
            let source = statusBaseImage(style: .floew)
            if let source {
                button.image = tintedStatusImage(source, size: targetSize, color: Self.updateRed)
            }
            button.toolTip = "Floew — Update v\(version) available"
        } else if keepAwakeRunning {
            let source = statusBaseImage(style: activeStyle)
            let rgb = keepAwakeConfig.activeIconColor.rgb
            let tint = NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)
            if let source {
                button.image = tintedStatusImage(source, size: targetSize, color: tint)
            }
            if let badge = keepAwakeController.menuBarBadgeText {
                button.toolTip = "Floew — Keep Awake (\(badge))"
            } else {
                button.toolTip = "Floew — Keep Awake"
            }
        } else if let source = statusBaseImage(style: .floew) {
            let copy = source.copy() as? NSImage ?? source
            copy.size = targetSize
            copy.isTemplate = true
            button.image = copy
            if isInstalling {
                button.toolTip = "Floew — Updating…"
            } else {
                button.toolTip = freeMode ? "Floew — Layouts paused" : "Floew"
            }
        }
    }

    private func statusBaseImage(style: KeepAwakeIconStyle) -> NSImage? {
        if let symbolName = style.symbolName,
           let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Floew Keep Awake") {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
            return symbol.withSymbolConfiguration(config) ?? symbol
        }
        return NSImage(named: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Floew")
    }

    private func tintedStatusImage(_ source: NSImage, size: NSSize, color: NSColor) -> NSImage {
        let tinted = NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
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
            return MainActor.assumeIsolated {
                guard let self, self.popover.isShown else { return event }
                self.close()
                return nil
            }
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
