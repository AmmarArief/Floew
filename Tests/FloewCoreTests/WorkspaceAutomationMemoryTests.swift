import XCTest
@testable import FloewCore

/// Covers the automation surface of Fast Launch window position memory:
/// `floew://workspace/<id>/stop|capture` routing, and `BackupArchive`
/// round-tripping the per-workspace window memory fields.
final class WorkspaceAutomationMemoryTests: XCTestCase {

    private func route(_ s: String) -> Result<AutomationCommand, URLRoutingError> {
        URLRouter.parse(URL(string: s)!)
    }

    // MARK: - Stop & Save route

    func testStopRoute_parsesNameIdentifier() {
        XCTAssertEqual(
            route("floew://workspace/VibeCoding/stop"),
            .success(.stopAndSaveWorkspace(.name("VibeCoding")))
        )
    }

    func testStopRoute_parsesUUIDIdentifier() {
        let id = UUID()
        XCTAssertEqual(
            route("floew://workspace/\(id.uuidString)/stop"),
            .success(.stopAndSaveWorkspace(.uuid(id)))
        )
    }

    func testStopRoute_decodesPercentEncodedName() {
        XCTAssertEqual(
            route("floew://workspace/Friday%20review/stop"),
            .success(.stopAndSaveWorkspace(.name("Friday review")))
        )
    }

    func testStopAction_isCaseInsensitive() {
        XCTAssertEqual(
            route("floew://workspace/VibeCoding/STOP"),
            .success(.stopAndSaveWorkspace(.name("VibeCoding")))
        )
    }

    // MARK: - Capture route

    func testCaptureRoute_parsesNameIdentifier() {
        XCTAssertEqual(
            route("floew://workspace/VibeCoding/capture"),
            .success(.captureWorkspacePositions(.name("VibeCoding")))
        )
    }

    func testCaptureRoute_parsesUUIDIdentifier() {
        let id = UUID()
        XCTAssertEqual(
            route("floew://workspace/\(id.uuidString)/capture"),
            .success(.captureWorkspacePositions(.uuid(id)))
        )
    }

    func testCaptureAction_isCaseInsensitive() {
        XCTAssertEqual(
            route("floew://workspace/VibeCoding/Capture"),
            .success(.captureWorkspacePositions(.name("VibeCoding")))
        )
    }

    // MARK: - Existing activation route stays unchanged

    func testWorkspaceRoute_withoutAction_stillActivates() {
        XCTAssertEqual(
            route("floew://workspace/VibeCoding"),
            .success(.activateWorkspace(id: .name("VibeCoding"), force: false))
        )
    }

    func testWorkspaceRoute_withoutAction_stillHonoursForceQuery() {
        XCTAssertEqual(
            route("floew://workspace/VibeCoding?force=1"),
            .success(.activateWorkspace(id: .name("VibeCoding"), force: true))
        )
    }

    // MARK: - Invalid routes

    func testWorkspaceRoute_unknownAction_isRejected() {
        XCTAssertEqual(route("floew://workspace/VibeCoding/explode"), .failure(.unknownRoute))
    }

    func testWorkspaceRoute_extraSegmentAfterAction_isRejected() {
        XCTAssertEqual(route("floew://workspace/VibeCoding/stop/extra"), .failure(.unknownRoute))
    }

    func testWorkspaceRoute_missingIdentifier_isUnchanged() {
        XCTAssertEqual(route("floew://workspace"), .failure(.missingIdentifier))
    }

    func testWorkspaceRoute_singleSegmentNamedStop_stillActivates() {
        // The grammar is `<identifier>/<action>`; a lone segment is always an
        // identifier, so a workspace literally named "stop" still activates.
        XCTAssertEqual(route("floew://workspace/stop"), .success(.activateWorkspace(id: .name("stop"), force: false)))
    }

    // MARK: - Command identity

    func testMemoryCommands_areDistinctFromActivation() {
        let name: WorkspaceIdentifier = .name("Coding")
        XCTAssertNotEqual(
            AutomationCommand.stopAndSaveWorkspace(name),
            .captureWorkspacePositions(name)
        )
        XCTAssertNotEqual(
            AutomationCommand.stopAndSaveWorkspace(name),
            .activateWorkspace(id: name, force: false)
        )
    }

    // MARK: - Backup round-trip

    private func memoryWorkspace() -> Workspace {
        Workspace(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            name: "VibeCoding",
            layoutID: UUID(uuidString: "66666666-7777-8888-9999-AAAAAAAAAAAA")!,
            appsToLaunch: ["com.apple.Terminal", "com.apple.Safari"],
            rememberWindowPositions: true,
            savedWindowPositions: [
                WindowPlacementSnapshot(
                    bundleID: "com.apple.Terminal",
                    windowIndex: 0,
                    displayName: "Built-in Retina Display",
                    x: 0.0,
                    y: 0.5,
                    width: 0.5,
                    height: 0.5,
                    capturedAt: Date(timeIntervalSince1970: 1_765_000_000)
                ),
                WindowPlacementSnapshot(
                    bundleID: "com.apple.Safari",
                    windowIndex: 1,
                    displayName: nil,
                    x: 0.5,
                    y: 0.0,
                    width: 0.5,
                    height: 1.0,
                    capturedAt: Date(timeIntervalSince1970: 1_765_000_100)
                )
            ]
        )
    }

    func testBackupRoundTrip_preservesWindowPositionMemory() throws {
        let workspace = memoryWorkspace()
        let archive = BackupArchive(
            exportedAt: Date(timeIntervalSince1970: 1_765_000_000),
            appVersion: "1.2.0",
            layouts: [],
            workspaces: [workspace],
            animation: AnimationConfig(enabled: true, durationMs: 300, easing: .spring),
            dragSwap: DragSwapConfig(enabled: false, distanceThresholdPt: 40),
            dockReserveAllDisplays: false,
            diagnosticsEnabled: false
        )

        let decoded = try BackupArchive.decode(from: archive.encodedJSON())
        let restored = try XCTUnwrap(decoded.workspaces.first)

        XCTAssertTrue(restored.rememberWindowPositions)
        XCTAssertEqual(restored.savedWindowPositions, workspace.savedWindowPositions)
        XCTAssertEqual(restored, workspace)
    }

    func testBackupRoundTrip_preservesSnapshotFieldsExactly() throws {
        let workspace = memoryWorkspace()
        let archive = BackupArchive(
            appVersion: "1.2.0",
            layouts: [],
            workspaces: [workspace],
            animation: AnimationConfig(enabled: true, durationMs: 300, easing: .spring),
            dragSwap: DragSwapConfig(enabled: false, distanceThresholdPt: 40),
            dockReserveAllDisplays: false,
            diagnosticsEnabled: false
        )

        let restored = try XCTUnwrap(
            try BackupArchive.decode(from: archive.encodedJSON()).workspaces.first
        )
        let terminal = try XCTUnwrap(restored.savedWindowPositions.first)

        XCTAssertEqual(terminal.bundleID, "com.apple.Terminal")
        XCTAssertEqual(terminal.windowIndex, 0)
        XCTAssertEqual(terminal.displayName, "Built-in Retina Display")
        XCTAssertEqual(terminal.x, 0.0)
        XCTAssertEqual(terminal.y, 0.5)
        XCTAssertEqual(terminal.width, 0.5)
        XCTAssertEqual(terminal.height, 0.5)
        XCTAssertEqual(terminal.capturedAt, Date(timeIntervalSince1970: 1_765_000_000))
        XCTAssertEqual(restored.savedWindowPositions.map(\.bundleID), ["com.apple.Terminal", "com.apple.Safari"])
    }

    func testBackupDecode_legacyWorkspaceDefaultsToNoMemory() throws {
        let json = """
        {
          "schemaVersion": 1,
          "exportedAt": "2026-12-06T00:00:00Z",
          "appVersion": "1.1.5",
          "layouts": [],
          "workspaces": [
            {
              "id": "11111111-2222-3333-4444-555555555555",
              "name": "Legacy",
              "layoutID": "66666666-7777-8888-9999-AAAAAAAAAAAA"
            }
          ],
          "animation": { "enabled": true, "durationMs": 250, "easing": "easeOut" },
          "dragSwap": { "enabled": true, "distanceThresholdPt": 30 },
          "dockReserveAllDisplays": false,
          "diagnosticsEnabled": true
        }
        """

        let decoded = try BackupArchive.decode(from: Data(json.utf8))
        let restored = try XCTUnwrap(decoded.workspaces.first)

        XCTAssertFalse(restored.rememberWindowPositions)
        XCTAssertTrue(restored.savedWindowPositions.isEmpty)
    }

    func testBackupRoundTrip_workspaceWithoutMemoryStaysEmpty() throws {
        let workspace = Workspace(
            name: "Plain",
            layoutID: UUID()
        )
        let archive = BackupArchive(
            appVersion: "1.2.0",
            layouts: [],
            workspaces: [workspace],
            animation: AnimationConfig(enabled: true, durationMs: 300, easing: .spring),
            dragSwap: DragSwapConfig(enabled: false, distanceThresholdPt: 40),
            dockReserveAllDisplays: false,
            diagnosticsEnabled: false
        )

        let restored = try XCTUnwrap(
            try BackupArchive.decode(from: archive.encodedJSON()).workspaces.first
        )

        XCTAssertFalse(restored.rememberWindowPositions)
        XCTAssertTrue(restored.savedWindowPositions.isEmpty)
    }
}
