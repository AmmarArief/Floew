import AppKit
import Combine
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
    private var freeModeCancellable: AnyCancellable?
    nonisolated(unsafe) private var globalClickMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?

    init(
        appDelegate: AppDelegate,
        coordinator: Coordinator,
        workspaceStore: WorkspaceStoreViewModel,
        layoutStore: LayoutStoreViewModel,
        settingsStore: SettingsStoreViewModel,
        starPrompt: StarPromptTracker,
        updateChecker: UpdateChecker,
        updateInstaller: UpdateInstaller
    ) {
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.popover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        let contentView = MenuBarContentView(
            coordinator: coordinator,
            workspaceStore: workspaceStore,
            layoutStore: layoutStore,
            settingsStore: settingsStore,
            starPrompt: starPrompt,
            onClose: { [weak self] in
                self?.close()
            }
        )
        .environmentObject(coordinator)
        .environmentObject(appDelegate)
        .environmentObject(updateChecker)
        .environmentObject(updateInstaller)

        let hostingController = NSHostingController(rootView: contentView)
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Floew"
            button.setAccessibilityTitle("Floew")
        }

        updateStatusIcon(freeMode: coordinator.freeMode)
        freeModeCancellable = coordinator.$freeMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isFreeMode in
                self?.updateStatusIcon(freeMode: isFreeMode)
            }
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
        if popover.isShown {
            close()
        } else {
            open()
        }
    }

    func open() {
        guard let button = statusItem.button else { return }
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

    private func updateStatusIcon(freeMode: Bool) {
        guard let button = statusItem.button else { return }
        if freeMode {
            let image = NSImage(systemSymbolName: "pause.rectangle", accessibilityDescription: "Floew paused")
            image?.isTemplate = true
            button.image = image
        } else {
            let image = NSImage(named: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Floew")
            image?.size = NSSize(width: 18, height: 18)
            image?.isTemplate = true
            button.image = image
        }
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
