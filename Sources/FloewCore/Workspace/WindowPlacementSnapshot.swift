import CoreGraphics
import Foundation

/// Normalized window frame snapshot for a single application window belonging
/// to a Fast Launch workspace preset.
///
/// Coordinates (`x`, `y`, `width`, `height`) are stored in `[0, 1]` relative to
/// the target display's visible tiling frame (NS coordinate system, bottom-left
/// origin) so restored frames adapt cleanly across Dock size or resolution shifts.
public struct WindowPlacementSnapshot: Codable, Equatable, Hashable, Sendable {
    public var bundleID: String
    /// Zero-based index among that app's visible windows (front-to-back order).
    public var windowIndex: Int
    /// Localized display name (matches `NSScreen.localizedName`), or `nil` for active screen fallback.
    public var displayName: String?
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var capturedAt: Date

    public init(
        bundleID: String,
        windowIndex: Int = 0,
        displayName: String? = nil,
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        capturedAt: Date = Date()
    ) {
        self.bundleID = bundleID
        self.windowIndex = max(0, windowIndex)
        self.displayName = displayName
        self.x = min(max(x, 0.0), 1.0)
        self.y = min(max(y, 0.0), 1.0)
        self.width = min(max(width, 0.05), 1.0)
        self.height = min(max(height, 0.05), 1.0)
        self.capturedAt = capturedAt
    }

    /// Creates a normalized snapshot from a concrete NS-coordinate window frame
    /// and its containing screen's visible tiling frame.
    public static func normalized(
        bundleID: String,
        windowIndex: Int = 0,
        displayName: String?,
        windowFrame: CGRect,
        visibleFrame: CGRect,
        capturedAt: Date = Date()
    ) -> WindowPlacementSnapshot? {
        guard visibleFrame.width > 1, visibleFrame.height > 1,
              windowFrame.width > 1, windowFrame.height > 1 else {
            return nil
        }
        let nx = Double((windowFrame.minX - visibleFrame.minX) / visibleFrame.width)
        let ny = Double((windowFrame.minY - visibleFrame.minY) / visibleFrame.height)
        let nw = Double(windowFrame.width / visibleFrame.width)
        let nh = Double(windowFrame.height / visibleFrame.height)
        return WindowPlacementSnapshot(
            bundleID: bundleID,
            windowIndex: windowIndex,
            displayName: displayName,
            x: nx,
            y: ny,
            width: nw,
            height: nh,
            capturedAt: capturedAt
        )
    }

    /// Converts this normalized snapshot back into a concrete NS-coordinate
    /// window frame clamped inside `visibleFrame`.
    public func resolvedFrame(in visibleFrame: CGRect) -> CGRect {
        let w = min(visibleFrame.width, max(80, visibleFrame.width * width))
        let h = min(visibleFrame.height, max(80, visibleFrame.height * height))
        let rawX = visibleFrame.minX + visibleFrame.width * x
        let rawY = visibleFrame.minY + visibleFrame.height * y
        let clampedX = min(max(rawX, visibleFrame.minX), visibleFrame.maxX - w)
        let clampedY = min(max(rawY, visibleFrame.minY), visibleFrame.maxY - h)
        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: w.rounded(), height: h.rounded())
    }

    /// Merges newly captured snapshots for one or more bundle IDs into an
    /// existing snapshot list, replacing prior entries for those bundle IDs
    /// while preserving entries for other apps in the workspace.
    public static func merging(
        existing: [WindowPlacementSnapshot],
        updating incoming: [WindowPlacementSnapshot]
    ) -> [WindowPlacementSnapshot] {
        guard !incoming.isEmpty else { return existing }
        let updatedBundleIDs = Set(incoming.map(\.bundleID))
        let kept = existing.filter { !updatedBundleIDs.contains($0.bundleID) }
        return kept + incoming
    }
}
