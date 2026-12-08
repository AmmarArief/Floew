import AppKit
import Combine
import FloewCore
import SwiftUI

/// Hover state shared between the AppKit mouse monitors and the SwiftUI pill.
@MainActor
final class LyricsBarHoverModel: ObservableObject {
    /// Pointer position in pill-local SwiftUI coordinates, or `nil` when outside.
    @Published var cursorLocalPosition: CGPoint?
    @Published var isHovered = false

    func update(with point: CGPoint?) {
        if cursorLocalPosition != point {
            cursorLocalPosition = point
        }
        let hovered = point != nil
        if isHovered != hovered {
            isHovered = hovered
        }
    }

    func reset() {
        update(with: nil)
    }
}

/// Owns the borderless, click-through `NSPanel` that floats the lyrics pill on
/// the menu bar. The panel never activates and never receives mouse events, so
/// the underlying app menus stay clickable while the pill is visible.
@MainActor
final class LyricsBarPanelController<Controller: LyricsBarManaging> {
    private let controller: Controller
    private let hoverModel: LyricsBarHoverModel
    private let panel: NSPanel
    private var hostingView: NSHostingView<AnyView>?
    private var currentScreen: NSScreen?
    private var isShown = false

    nonisolated(unsafe) private var globalMouseMonitor: Any?
    nonisolated(unsafe) private var localMouseMonitor: Any?

    init(controller: Controller) {
        let hover = LyricsBarHoverModel()

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 24),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.animationBehavior = .none
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true

        let host = NSHostingView(
            rootView: AnyView(
                LyricsBarPanelHostView(controller: controller, hoverModel: hover)
            )
        )
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        panel.contentView = host

        self.controller = controller
        self.hoverModel = hover
        self.panel = panel
        self.hostingView = host
    }

    deinit {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
    }

    // MARK: - Presentation

    func show(on screen: NSScreen? = nil) {
        guard let target = screen ?? NSScreen.main else { return }
        currentScreen = target
        layout(on: target)
        panel.orderFrontRegardless()
        isShown = true
        startMouseTracking()
        refreshCursor()
    }

    func hide() {
        isShown = false
        stopMouseTracking()
        hoverModel.reset()
        panel.orderOut(nil)
    }

    func updateScreen(_ screen: NSScreen) {
        currentScreen = screen
        guard isShown else { return }
        layout(on: screen)
        refreshCursor()
    }

    // MARK: - Frame

    /// Positions the pill flush across the full menu bar height: past the Apple
    /// logo on notched MacBooks (respecting `notchTrailingMargin` for dynamic
    /// notch utilities), or a safe centered zone on external / non-notch displays.
    func frameForPill(on screen: NSScreen) -> NSRect {
        let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        let config = controller.config
        let topInset = CGFloat(config.marginTop)
        let bottomInset = CGFloat(config.marginBottom)
        let height = max(16, menuBarHeight - topInset - bottomInset)
        let y = screen.frame.maxY - topInset - height

        if let leftArea = screen.auxiliaryTopLeftArea {
            let startX = leftArea.minX + CGFloat(config.marginLeft)
            let endX = leftArea.maxX - CGFloat(config.notchTrailingMargin)
            let width = max(120, endX - startX)
            return NSRect(x: startX, y: y, width: width, height: height)
        }

        let baseWidth = min(460, screen.frame.width * 0.36)
        let horizontalTrim = CGFloat(config.marginLeft + config.notchTrailingMargin) * 0.5
        let width = max(160, baseWidth - horizontalTrim + 50)
        let x = screen.frame.midX - width / 2
        return NSRect(x: x, y: y, width: width, height: height)
    }

    func relayoutIfShown() {
        guard isShown, let screen = currentScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        layout(on: screen)
        refreshCursor()
    }

    private func layout(on screen: NSScreen) {
        let frame = frameForPill(on: screen)
        panel.setFrame(frame, display: true)
        hostingView?.frame = NSRect(origin: .zero, size: frame.size)
    }

    // MARK: - Cursor tracking (only while visible)

    private func startMouseTracking() {
        stopMouseTracking()
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshCursor()
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            MainActor.assumeIsolated {
                self?.refreshCursor()
            }
            return event
        }
    }

    private func stopMouseTracking() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    private func refreshCursor() {
        guard isShown else {
            hoverModel.reset()
            return
        }
        let mouse = NSEvent.mouseLocation
        let frame = panel.frame
        let local = CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
        let inside = local.x >= 0 && local.x <= frame.width
            && local.y >= 0 && local.y <= frame.height
        hoverModel.update(with: inside ? local : nil)
    }
}

/// Bridges the shared lyrics controller and hover model into `LyricsBarPillView`.
private struct LyricsBarPanelHostView<Controller: LyricsBarManaging>: View {
    @ObservedObject var controller: Controller
    @ObservedObject var hoverModel: LyricsBarHoverModel

    var body: some View {
        LyricsBarPillView(
            displayMode: controller.displayMode,
            trackTitle: controller.currentTrack?.title,
            artist: controller.currentTrack?.artist,
            trackProgress: controller.trackProgress,
            isPlaying: controller.currentTrack?.isPlaying ?? false,
            config: controller.config,
            cursorLocalPosition: hoverModel.cursorLocalPosition,
            isHovered: hoverModel.isHovered
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
