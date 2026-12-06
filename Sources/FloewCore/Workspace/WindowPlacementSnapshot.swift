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

    private enum CodingKeys: String, CodingKey {
        case bundleID, windowIndex, displayName, x, y, width, height, capturedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            bundleID: try container.decode(String.self, forKey: .bundleID),
            windowIndex: try container.decodeIfPresent(Int.self, forKey: .windowIndex) ?? 0,
            displayName: try container.decodeIfPresent(String.self, forKey: .displayName),
            x: try container.decode(Double.self, forKey: .x),
            y: try container.decode(Double.self, forKey: .y),
            width: try container.decode(Double.self, forKey: .width),
            height: try container.decode(Double.self, forKey: .height),
            capturedAt: try container.decodeIfPresent(Date.self, forKey: .capturedAt) ?? Date()
        )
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

/// Eligibility and ordering rules for capturing app windows.
///
/// Auto-snapshot runs when an app deactivates — exactly when alert sheets,
/// save panels, and other helper windows are on screen. Capturing those would
/// overwrite the app's real main-window frame, so tiny and transient windows
/// are rejected before they become snapshots.
public enum WindowPlacementRules {
    /// Windows smaller than this on either side are helper panels, dialogs,
    /// popovers, or sheets rather than user-arranged windows.
    public static let minimumCaptureSide: CGFloat = 120
    /// Bounds disk churn and restore work for apps that open many windows.
    public static let maximumSnapshotsPerApp: Int = 8

    /// `true` when the window should be recorded as part of a preset.
    public static func isCapturable(
        windowFrame: CGRect,
        isMinimized: Bool = false,
        isFullscreen: Bool = false
    ) -> Bool {
        guard !isMinimized, !isFullscreen else { return false }
        return windowFrame.width >= minimumCaptureSide
            && windowFrame.height >= minimumCaptureSide
    }

    /// Sorts snapshots deterministically (display name, then frame origin and
    /// size), assigns stable zero-based `windowIndex` values per app, and caps
    /// each app at `maximumSnapshotsPerApp`.
    ///
    /// `CGWindowListCopyWindowInfo` order is not a contract, so without this
    /// the same two Chrome windows could swap indices between captures.
    public static func canonicalized(
        _ snapshots: [WindowPlacementSnapshot],
        maxPerApp: Int = maximumSnapshotsPerApp
    ) -> [WindowPlacementSnapshot] {
        guard !snapshots.isEmpty, maxPerApp > 0 else { return [] }
        let grouped = Dictionary(grouping: snapshots, by: \.bundleID)
        var result: [WindowPlacementSnapshot] = []
        for bundleID in grouped.keys.sorted() {
            guard let group = grouped[bundleID] else { continue }
            let sorted = group.sorted(by: isOrderedBefore)
            for (index, snapshot) in sorted.prefix(maxPerApp).enumerated() {
                var canonical = snapshot
                canonical.windowIndex = index
                result.append(canonical)
            }
        }
        return result
    }

    private static func isOrderedBefore(
        _ lhs: WindowPlacementSnapshot,
        _ rhs: WindowPlacementSnapshot
    ) -> Bool {
        let lhsDisplay = lhs.displayName ?? ""
        let rhsDisplay = rhs.displayName ?? ""
        if lhsDisplay != rhsDisplay { return lhsDisplay < rhsDisplay }
        if lhs.x != rhs.x { return lhs.x < rhs.x }
        if lhs.y != rhs.y { return lhs.y < rhs.y }
        if lhs.width != rhs.width { return lhs.width < rhs.width }
        return lhs.height < rhs.height
    }
}
