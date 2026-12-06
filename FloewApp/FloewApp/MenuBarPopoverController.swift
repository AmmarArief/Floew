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
    private var statusIconCancellable: AnyCancellable?
    nonisolated(unsafe) private var globalClickMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?

    private static let updateBlue = NSColor(srgbRed: 0.22, green: 0.57, blue: 1.0, alpha: 1.0)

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
            updateChecker: updateChecker,
            updateInstaller: updateInstaller,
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

        updateStatusIcon(
            freeMode: coordinator.freeMode,
            availableVersion: updateChecker.availableVersion,
            isInstalling: updateInstaller.isInstalling
        )
        statusIconCancellable = Publishers.CombineLatest3(
            coordinator.$freeMode,
            updateChecker.$availableVersion,
            updateInstaller.$isInstalling
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] isFreeMode, version, isInstalling in
            self?.updateStatusIcon(freeMode: isFreeMode, availableVersion: version, isInstalling: isInstalling)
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

    private func updateStatusIcon(freeMode: Bool, availableVersion: String?, isInstalling: Bool) {
        guard let button = statusItem.button else { return }

        let baseImage: NSImage?
        if freeMode {
            baseImage = NSImage(systemSymbolName: "pause.rectangle", accessibilityDescription: "Floew paused")
        } else {
            baseImage = NSImage(named: "MenuBarIcon")
                ?? NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Floew")
        }

        guard let source = baseImage else { return }
        let targetSize = NSSize(width: 18, height: 18)

        if let version = availableVersion, !isInstalling {
            // Vivid cobalt-blue menu bar icon signals a ready update; returns
            // to monochrome once download/install is underway.
            button.image = tintedStatusImage(source, size: targetSize, color: Self.updateBlue)
            button.toolTip = "Floew — Update v\(version) available"
        } else {
            let copy = source.copy() as? NSImage ?? source
            copy.size = targetSize
            copy.isTemplate = true
            button.image = copy
            button.toolTip = isInstalling ? "Floew — Updating…" : "Floew"
        }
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
