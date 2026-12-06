import XCTest
@testable import FloewCore

final class WindowPlacementSnapshotTests: XCTestCase {
    // MARK: - Normalization round-trip

    func testNormalizedFrameRoundTripsInsideVisibleFrame() {
        let visible = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        let window = CGRect(x: 100, y: 200, width: 400, height: 300)

        guard let snap = WindowPlacementSnapshot.normalized(
            bundleID: "com.example.app",
            windowIndex: 2,
            displayName: "Built-in Display",
            windowFrame: window,
            visibleFrame: visible
        ) else {
            return XCTFail("expected a snapshot")
        }

        XCTAssertEqual(snap.x, 0.1, accuracy: 0.0001)
        XCTAssertEqual(snap.y, 0.2, accuracy: 0.0001)
        XCTAssertEqual(snap.width, 0.4, accuracy: 0.0001)
        XCTAssertEqual(snap.height, 0.3, accuracy: 0.0001)
        XCTAssertEqual(snap.windowIndex, 2)
        XCTAssertEqual(snap.displayName, "Built-in Display")
        XCTAssertEqual(snap.resolvedFrame(in: visible), window)
    }

    func testNormalizedFrameOnSecondaryDisplayKeepsNegativeOrigin() {
        let visible = CGRect(x: 1500, y: -200, width: 1200, height: 900)
        let window = CGRect(x: 1800, y: 50, width: 600, height: 450)

        guard let snap = WindowPlacementSnapshot.normalized(
            bundleID: "com.example.app",
            displayName: "Studio Display",
            windowFrame: window,
            visibleFrame: visible
        ) else {
            return XCTFail("expected a snapshot")
        }

        XCTAssertEqual(snap.x, 0.25, accuracy: 0.0001)
        XCTAssertEqual(snap.y, 0.277777, accuracy: 0.0001)
        XCTAssertEqual(snap.width, 0.5, accuracy: 0.0001)
        XCTAssertEqual(snap.height, 0.5, accuracy: 0.0001)
        XCTAssertEqual(snap.resolvedFrame(in: visible), window)
    }

    // MARK: - Clamping

    func testInitializerClampsOutOfRangeValues() {
        let snap = WindowPlacementSnapshot(
            bundleID: "com.example.app",
            windowIndex: -3,
            x: -0.5,
            y: 1.5,
            width: 0.001,
            height: 4
        )

        XCTAssertEqual(snap.x, 0)
        XCTAssertEqual(snap.y, 1)
        XCTAssertEqual(snap.width, 0.05)
        XCTAssertEqual(snap.height, 1)
        XCTAssertEqual(snap.windowIndex, 0)
    }

    func testDecodingClampsOutOfRangeValues() throws {
        let json = """
        {
          "bundleID": "com.example.app",
          "windowIndex": -3,
          "displayName": "Built-in Display",
          "x": 50.0,
          "y": -2.5,
          "width": -1.0,
          "height": 9.0,
          "capturedAt": 0
        }
        """

        let decoded = try JSONDecoder().decode(WindowPlacementSnapshot.self, from: Data(json.utf8))

        XCTAssertEqual(decoded.windowIndex, 0)
        XCTAssertEqual(decoded.x, 1.0)
        XCTAssertEqual(decoded.y, 0.0)
        XCTAssertEqual(decoded.width, 0.05)
        XCTAssertEqual(decoded.height, 1.0)
    }

    func testResolvedFrameClampsInsideVisibleFrame() {
        let visible = CGRect(x: 100, y: 200, width: 800, height: 600)
        let snap = WindowPlacementSnapshot(
            bundleID: "com.example.app",
            x: 0.9,
            y: 0.9,
            width: 0.5,
            height: 0.5
        )

        let resolved = snap.resolvedFrame(in: visible)

        XCTAssertEqual(resolved, CGRect(x: 500, y: 500, width: 400, height: 300))
        XCTAssertTrue(visible.contains(resolved))
    }

    // MARK: - Rejection

    func testNormalizedRejectsTinyOrZeroWindow() {
        let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)

        XCTAssertNil(WindowPlacementSnapshot.normalized(
            bundleID: "a",
            displayName: nil,
            windowFrame: CGRect(x: 10, y: 10, width: 1, height: 500),
            visibleFrame: visible
        ))
        XCTAssertNil(WindowPlacementSnapshot.normalized(
            bundleID: "a",
            displayName: nil,
            windowFrame: .zero,
            visibleFrame: visible
        ))
    }

    func testNormalizedRejectsTinyOrZeroVisibleFrame() {
        let window = CGRect(x: 10, y: 10, width: 500, height: 400)

        XCTAssertNil(WindowPlacementSnapshot.normalized(
            bundleID: "a",
            displayName: nil,
            windowFrame: window,
            visibleFrame: CGRect(x: 0, y: 0, width: 1, height: 800)
        ))
        XCTAssertNil(WindowPlacementSnapshot.normalized(
            bundleID: "a",
            displayName: nil,
            windowFrame: window,
            visibleFrame: .zero
        ))
    }

    // MARK: - Multi-display bounds

    func testMultiDisplayRoundTripPreservesPerDisplayOrigin() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let secondary = CGRect(x: 1440, y: -300, width: 1920, height: 1080)
        let primaryWindow = CGRect(x: 20, y: 40, width: 700, height: 600)
        let secondaryWindow = CGRect(x: 1500, y: 0, width: 1000, height: 700)

        let a = WindowPlacementSnapshot.normalized(
            bundleID: "com.example.app",
            windowIndex: 0,
            displayName: "Primary",
            windowFrame: primaryWindow,
            visibleFrame: primary
        )
        let b = WindowPlacementSnapshot.normalized(
            bundleID: "com.example.app",
            windowIndex: 1,
            displayName: "Secondary",
            windowFrame: secondaryWindow,
            visibleFrame: secondary
        )

        XCTAssertEqual(a?.resolvedFrame(in: primary), primaryWindow)
        XCTAssertEqual(b?.resolvedFrame(in: secondary), secondaryWindow)
        XCTAssertNotEqual(a?.resolvedFrame(in: primary).origin, b?.resolvedFrame(in: secondary).origin)
    }

    // MARK: - Merging

    func testMergingReplacesOnlyMatchingBundleIDsAndPreservesOrder() {
        let oldA = WindowPlacementSnapshot(
            bundleID: "com.example.a", windowIndex: 0,
            x: 0, y: 0, width: 0.5, height: 0.5,
            capturedAt: Date(timeIntervalSince1970: 1)
        )
        let oldA2 = WindowPlacementSnapshot(
            bundleID: "com.example.a", windowIndex: 1,
            x: 0.5, y: 0, width: 0.5, height: 0.5,
            capturedAt: Date(timeIntervalSince1970: 1)
        )
        let oldB = WindowPlacementSnapshot(
            bundleID: "com.example.b", windowIndex: 0,
            x: 0, y: 0.5, width: 0.5, height: 0.5,
            capturedAt: Date(timeIntervalSince1970: 1)
        )
        let newA = WindowPlacementSnapshot(
            bundleID: "com.example.a", windowIndex: 0,
            x: 0.1, y: 0.1, width: 0.8, height: 0.8,
            capturedAt: Date(timeIntervalSince1970: 2)
        )

        let merged = WindowPlacementSnapshot.merging(
            existing: [oldA, oldA2, oldB],
            updating: [newA]
        )

        XCTAssertEqual(merged, [oldB, newA])
    }

    func testMergingWithEmptyIncomingReturnsExisting() {
        let existing = [
            WindowPlacementSnapshot(bundleID: "a", x: 0, y: 0, width: 1, height: 1)
        ]

        XCTAssertEqual(
            WindowPlacementSnapshot.merging(existing: existing, updating: []),
            existing
        )
    }

    // MARK: - Capture policy

    func testCapturePolicyRejectsTinyHelperWindows() {
        XCTAssertFalse(WindowPlacementRules.isCapturable(
            windowFrame: CGRect(x: 0, y: 0, width: 119, height: 600)
        ))
        XCTAssertFalse(WindowPlacementRules.isCapturable(
            windowFrame: CGRect(x: 0, y: 0, width: 600, height: 119)
        ))
        XCTAssertFalse(WindowPlacementRules.isCapturable(windowFrame: .zero))
        XCTAssertTrue(WindowPlacementRules.isCapturable(
            windowFrame: CGRect(x: 0, y: 0, width: 120, height: 120)
        ))
    }

    func testCapturePolicyRejectsMinimizedAndFullscreenWindows() {
        let frame = CGRect(x: 0, y: 0, width: 800, height: 600)

        XCTAssertFalse(WindowPlacementRules.isCapturable(
            windowFrame: frame,
            isMinimized: true
        ))
        XCTAssertFalse(WindowPlacementRules.isCapturable(
            windowFrame: frame,
            isFullscreen: true
        ))
        XCTAssertTrue(WindowPlacementRules.isCapturable(windowFrame: frame))
    }

    func testCanonicalizedSortsByDisplayThenPositionAndReindexes() {
        let appB = WindowPlacementSnapshot(
            bundleID: "app.b", displayName: "A", x: 0.5, y: 0.5, width: 0.5, height: 0.5
        )
        let appBSecondary = WindowPlacementSnapshot(
            bundleID: "app.a", displayName: "B", x: 0.1, y: 0.1, width: 0.5, height: 0.5
        )
        let appALater = WindowPlacementSnapshot(
            bundleID: "app.a", displayName: "A", x: 0.4, y: 0.1, width: 0.5, height: 0.5
        )
        let appAFirst = WindowPlacementSnapshot(
            bundleID: "app.a", displayName: "A", x: 0.1, y: 0.1, width: 0.5, height: 0.5
        )

        let canonical = WindowPlacementRules.canonicalized(
            [appB, appBSecondary, appALater, appAFirst]
        )

        XCTAssertEqual(canonical.map(\.bundleID), ["app.a", "app.a", "app.a", "app.b"])
        XCTAssertEqual(canonical.map(\.displayName), ["A", "A", "B", "A"])
        XCTAssertEqual(canonical.map(\.x), [0.1, 0.4, 0.1, 0.5])
        XCTAssertEqual(canonical.map(\.windowIndex), [0, 1, 2, 0])
    }

    func testCanonicalizedCapsSnapshotsPerApp() {
        let snapshots = (0..<10).map { index in
            WindowPlacementSnapshot(
                bundleID: "app.a",
                displayName: "A",
                x: Double(index) / 10.0,
                y: 0.1,
                width: 0.1,
                height: 0.1
            )
        }

        let canonical = WindowPlacementRules.canonicalized(snapshots)

        XCTAssertEqual(canonical.count, WindowPlacementRules.maximumSnapshotsPerApp)
        XCTAssertEqual(canonical.map(\.windowIndex), Array(0..<canonical.count))
        XCTAssertEqual(canonical.map(\.x), [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7])
    }

    func testCanonicalizedIsDeterministicRegardlessOfInputOrder() {
        let first = WindowPlacementSnapshot(
            bundleID: "app.a", displayName: "A", x: 0.1, y: 0.1, width: 0.4, height: 0.4
        )
        let second = WindowPlacementSnapshot(
            bundleID: "app.a", displayName: "A", x: 0.5, y: 0.1, width: 0.4, height: 0.4
        )
        let third = WindowPlacementSnapshot(
            bundleID: "app.a", displayName: "B", x: 0.1, y: 0.1, width: 0.4, height: 0.4
        )

        let forward = WindowPlacementRules.canonicalized([first, second, third])
        let reversed = WindowPlacementRules.canonicalized([third, second, first])

        XCTAssertEqual(forward, reversed)
        XCTAssertEqual(forward.map(\.windowIndex), [0, 1, 2])
    }

    // MARK: - Workspace Codable compatibility

    func testLegacyWorkspaceWithoutWindowMemoryKeysDecodesWithDefaults() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Legacy",
          "layoutID": "22222222-2222-2222-2222-222222222222",
          "appsToLaunch": ["com.apple.Safari"],
          "appsToQuit": [],
          "isPresetSeed": false,
          "isModified": false
        }
        """

        let decoded = try JSONDecoder().decode(Workspace.self, from: Data(json.utf8))

        XCTAssertFalse(decoded.rememberWindowPositions)
        XCTAssertTrue(decoded.savedWindowPositions.isEmpty)
    }

    func testWorkspaceWithSavedWindowPositionsRoundTrips() throws {
        let snapshot = WindowPlacementSnapshot(
            bundleID: "com.apple.Safari",
            windowIndex: 1,
            displayName: "Studio Display",
            x: 0.1, y: 0.2, width: 0.6, height: 0.7,
            capturedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let original = Workspace(
            name: "Coding",
            layoutID: UUID(),
            pinnedApps: ["com.apple.Safari"],
            rememberWindowPositions: true,
            savedWindowPositions: [snapshot]
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Workspace.self, from: data)

        XCTAssertEqual(decoded, original)
        XCTAssertTrue(decoded.rememberWindowPositions)
        XCTAssertEqual(decoded.savedWindowPositions, [snapshot])
    }

    // MARK: - Auto-save classification

    func testTogglingRememberWindowPositionsIsImmediate() {
        let base = Workspace(name: "Coding", layoutID: UUID())
        var toggled = base
        toggled.rememberWindowPositions = true

        XCTAssertEqual(toggled.autoSaveMode(comparedTo: base), .immediate)
    }

    func testUpdatingSavedWindowPositionsIsImmediate() {
        let base = Workspace(name: "Coding", layoutID: UUID())
        var updated = base
        updated.savedWindowPositions = [
            WindowPlacementSnapshot(bundleID: "a", x: 0, y: 0, width: 0.5, height: 0.5)
        ]

        XCTAssertEqual(updated.autoSaveMode(comparedTo: base), .immediate)
    }

    func testRenamingWorkspaceStaysDebounced() {
        let base = Workspace(name: "Coding", layoutID: UUID())
        var renamed = base
        renamed.name = "Coding 2"

        XCTAssertEqual(renamed.autoSaveMode(comparedTo: base), .debounced)
    }
}
