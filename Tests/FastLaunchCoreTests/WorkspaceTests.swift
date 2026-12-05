import XCTest
@testable import FastLaunchCore

final class WorkspaceTests: XCTestCase {
    func testFullRoundTrip() throws {
        let id = UUID()
        let layoutID = UUID()
        let hotkey = HotkeyBinding(keyCode: 18, modifiers: [.command, .option])
        let focus = FocusModeReference(shortcutNameOn: "Coding Focus On", shortcutNameOff: "Coding Focus Off")
        let trigger1: WorkspaceTrigger = .manual
        let trigger2: WorkspaceTrigger = .monitorConnect(displayName: "DELL U2723QE")

        let original = Workspace(
            id: id,
            name: "Coding",
            layoutID: layoutID,
            assignedDesktop: 2,
            pinnedApps: ["com.apple.dt.Xcode"],
            appsToLaunch: ["com.apple.Safari", "com.google.Chrome"],
            appsToQuit: ["com.tinyspeck.slackmacgap"],
            enforcementMode: .hideWhenInactive,
            focusMode: focus,
            hotkey: hotkey,
            triggers: [trigger1, trigger2],
            isPresetSeed: true,
            isModified: false
        )

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Workspace.self, from: encoded)
        XCTAssertEqual(decoded, original)
    }

    func testNilFocusAndHotkeyRoundTrip() throws {
        let original = Workspace(
            id: UUID(),
            name: "Reading",
            layoutID: UUID(),
            appsToLaunch: [],
            appsToQuit: [],
            focusMode: nil,
            hotkey: nil,
            triggers: [],
            isPresetSeed: false,
            isModified: false
        )
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Workspace.self, from: encoded)
        XCTAssertNil(decoded.focusMode)
        XCTAssertNil(decoded.hotkey)
        XCTAssertTrue(decoded.appsToLaunch.isEmpty)
        XCTAssertNil(decoded.assignedDesktop)
        XCTAssertTrue(decoded.pinnedApps.isEmpty)
        XCTAssertEqual(decoded.enforcementMode, .off)
    }

    func testLegacyWorkspaceDecodesWithPersistentWorkspaceDefaults() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Legacy",
          "layoutID": "22222222-2222-2222-2222-222222222222",
          "appsToLaunch": ["com.apple.Safari"],
          "appsToQuit": [],
          "focusMode": null,
          "hotkey": null,
          "triggers": [],
          "isPresetSeed": false,
          "isModified": false
        }
        """
        let decoded = try JSONDecoder().decode(Workspace.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.name, "Legacy")
        XCTAssertNil(decoded.iconName)
        XCTAssertEqual(decoded.resolvedIconName, "bolt.fill")
        XCTAssertNil(decoded.assignedDesktop)
        XCTAssertTrue(decoded.pinnedApps.isEmpty)
        XCTAssertEqual(decoded.enforcementMode, .off)
        XCTAssertEqual(decoded.appsToLaunch, ["com.apple.Safari"])
    }

    func testIconNameRoundTripAndSmartDefaults() throws {
        let withIcon = Workspace(
            name: "Coding",
            iconName: "terminal.fill",
            layoutID: UUID()
        )
        let data = try JSONEncoder().encode(withIcon)
        let decoded = try JSONDecoder().decode(Workspace.self, from: data)
        XCTAssertEqual(decoded.iconName, "terminal.fill")
        XCTAssertEqual(decoded.resolvedIconName, "terminal.fill")

        let musicDefault = Workspace(name: "Music", layoutID: UUID())
        XCTAssertNil(musicDefault.iconName)
        XCTAssertEqual(musicDefault.resolvedIconName, "music.note")

        let codingDefault = Workspace(name: "Coding", layoutID: UUID())
        XCTAssertEqual(codingDefault.resolvedIconName, "terminal.fill")
    }

    func testPinnedRoundTripAndStableSorting() throws {
        let layoutID = UUID()
        let unpinnedA = Workspace(name: "Alpha", layoutID: layoutID)
        let pinnedB = Workspace(name: "Beta", layoutID: layoutID, isPinned: true)
        let unpinnedC = Workspace(name: "Gamma", layoutID: layoutID)
        let pinnedD = Workspace(name: "Delta", layoutID: layoutID, isPinned: true)

        let data = try JSONEncoder().encode(pinnedB)
        let decoded = try JSONDecoder().decode(Workspace.self, from: data)
        XCTAssertTrue(decoded.isPinned)
        XCTAssertFalse(unpinnedA.isPinned)

        let sorted = Workspace.sortedWithPinnedFirst([unpinnedA, pinnedB, unpinnedC, pinnedD])
        XCTAssertEqual(sorted.map(\.name), ["Beta", "Delta", "Alpha", "Gamma"])
    }

    func testIdentifiableConformance() {
        let w = Workspace(id: UUID(), name: "X", layoutID: UUID(),
                          appsToLaunch: [], appsToQuit: [],
                          focusMode: nil, hotkey: nil, triggers: [],
                          isPresetSeed: false, isModified: false)
        XCTAssertEqual(w.id, w.id) // Identifiable compiles
    }
}
