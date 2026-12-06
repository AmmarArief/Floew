import AppKit
import CoreGraphics

public enum ScreenResolver {
    public static func activeScreen() -> NSScreen {
        if let screen = screenContaining(point: NSEvent.mouseLocation) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    public static func screenContaining(point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }
}
