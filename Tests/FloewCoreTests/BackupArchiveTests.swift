import XCTest
@testable import FloewCore

final class BackupArchiveTests: XCTestCase {
    func testRoundTripEncodesAndDecodesAllPreferences() throws {
        let layout = CustomLayout(
            id: UUID(),
            name: "Halves",
            template: .twoCol,
            slotProportions: LayoutTemplate.twoCol.defaultProportions,
            hotkey: HotkeyBinding(keyCode: 19, modifiers: [.control, .command]),
            isPresetSeed: true,
            isModified: false
        )
        let workspace = Workspace(
            name: "Coding",
            iconName: "terminal.fill",
            layoutID: layout.id,
            appsToLaunch: ["com.apple.Terminal"],
            isPinned: true
        )
        let archive = BackupArchive(
            exportedAt: Date(timeIntervalSince1970: 1_765_000_000),
            appVersion: "1.0.0",
            layouts: [layout],
            workspaces: [workspace],
            animation: AnimationConfig(enabled: true, durationMs: 300, easing: .spring),
            dragSwap: DragSwapConfig(enabled: false, distanceThresholdPt: 40),
            dockReserveAllDisplays: true,
            diagnosticsEnabled: false
        )

        let data = try archive.encodedJSON()
        let decoded = try BackupArchive.decode(from: data)

        XCTAssertEqual(decoded.schemaVersion, BackupArchive.currentSchemaVersion)
        XCTAssertEqual(decoded.appVersion, "1.0.0")
        XCTAssertEqual(decoded.layouts, [layout])
        XCTAssertEqual(decoded.workspaces, [workspace])
        XCTAssertEqual(decoded.animation, archive.animation)
        XCTAssertEqual(decoded.dragSwap, archive.dragSwap)
        XCTAssertTrue(decoded.dockReserveAllDisplays)
        XCTAssertFalse(decoded.diagnosticsEnabled)
    }

    func testRejectsFutureSchemaVersion() throws {
        let json = """
        {
          "schemaVersion": 999,
          "exportedAt": "2026-12-06T00:00:00Z",
          "appVersion": "9.0.0",
          "layouts": [],
          "workspaces": [],
          "animation": { "enabled": true, "durationMs": 250, "easing": "easeOut" },
          "dragSwap": { "enabled": true, "distanceThresholdPt": 30 },
          "dockReserveAllDisplays": false,
          "diagnosticsEnabled": true
        }
        """
        XCTAssertThrowsError(try BackupArchive.decode(from: Data(json.utf8))) { error in
            XCTAssertEqual(error as? BackupArchiveError, .unsupportedSchemaVersion(999))
        }
    }
}
