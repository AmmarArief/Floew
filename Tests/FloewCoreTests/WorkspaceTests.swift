import XCTest
@testable import FloewCore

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

    func testAutoSaveModeClassifiesTextVsDiscreteEdits() {
        let layoutA = UUID()
        let layoutB = UUID()
        let base = Workspace(
            name: "Coding",
            iconName: "terminal.fill",
            layoutID: layoutA,
            appsToLaunch: ["com.apple.Safari"],
            focusMode: FocusModeReference(shortcutNameOn: "Work On", shortcutNameOff: nil),
            triggers: [
                .calendarEvent(keywordContains: "Standup"),
                .monitorConnect(displayName: "Studio Display"),
            ],
            isPinned: false
        )

        // Identical workspace -> no-op
        XCTAssertEqual(base.autoSaveMode(comparedTo: base), .none)

        // Text-only edits -> debounced
        var renamed = base
        renamed.name = "Coding 2"
        XCTAssertEqual(renamed.autoSaveMode(comparedTo: base), .debounced)

        var focusEdited = base
        focusEdited.focusMode = FocusModeReference(shortcutNameOn: "Deep Work", shortcutNameOff: "Work Off")
        XCTAssertEqual(focusEdited.autoSaveMode(comparedTo: base), .debounced)

        var calendarKeywordEdited = base
        calendarKeywordEdited.triggers[0] = .calendarEvent(keywordContains: "Daily Standup")
        XCTAssertEqual(calendarKeywordEdited.autoSaveMode(comparedTo: base), .debounced)

        var monitorNameEdited = base
        monitorNameEdited.triggers[1] = .monitorConnect(displayName: "DELL U2723QE")
        XCTAssertEqual(monitorNameEdited.autoSaveMode(comparedTo: base), .debounced)

        // Discrete control edits -> immediate
        var iconChanged = base
        iconChanged.iconName = "flame.fill"
        XCTAssertEqual(iconChanged.autoSaveMode(comparedTo: base), .immediate)

        var pinned = base
        pinned.isPinned = true
        XCTAssertEqual(pinned.autoSaveMode(comparedTo: base), .immediate)

        var layoutChanged = base
        layoutChanged.layoutID = layoutB
        XCTAssertEqual(layoutChanged.autoSaveMode(comparedTo: base), .immediate)

        var appAdded = base
        appAdded.appsToLaunch.append("com.apple.dt.Xcode")
        XCTAssertEqual(appAdded.autoSaveMode(comparedTo: base), .immediate)

        var hotkeySet = base
        hotkeySet.hotkey = HotkeyBinding(keyCode: 18, modifiers: [.command, .option])
        XCTAssertEqual(hotkeySet.autoSaveMode(comparedTo: base), .immediate)

        var triggerAdded = base
        triggerAdded.triggers.append(.timeOfDay(weekdayMask: .weekdays, hour: 9, minute: 0))
        XCTAssertEqual(triggerAdded.autoSaveMode(comparedTo: base), .immediate)

        var triggerKindChanged = base
        triggerKindChanged.triggers[0] = .manual
        XCTAssertEqual(triggerKindChanged.triggers.count, base.triggers.count)
        XCTAssertEqual(triggerKindChanged.autoSaveMode(comparedTo: base), .immediate)

        // Combined text + discrete edit -> immediate wins
        var renamedAndPinned = base
        renamedAndPinned.name = "Focus"
        renamedAndPinned.isPinned = true
        XCTAssertEqual(renamedAndPinned.autoSaveMode(comparedTo: base), .immediate)
    }
}
