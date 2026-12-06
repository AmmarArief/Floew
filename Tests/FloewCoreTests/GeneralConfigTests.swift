import Carbon.HIToolbox
import XCTest
@testable import FloewCore

final class GeneralConfigTests: XCTestCase {
    func testDefaultsAndLocalizedAppearanceNames() {
        let cfg = GeneralConfig.default
        XCTAssertEqual(cfg.appearance, .system)
        XCTAssertTrue(cfg.translucentWindows)
        XCTAssertTrue(cfg.translucentPopover)
        XCTAssertFalse(cfg.keepAwakeShortcutEnabled)
        XCTAssertEqual(cfg.keepAwakeShortcut.displayString, "⌃⌥⌘K")
        XCTAssertFalse(cfg.popoverShortcutEnabled)
        XCTAssertEqual(cfg.popoverShortcut.displayString, "⌃⌥⌘F")
        XCTAssertFalse(cfg.startWithLayoutsActive)

        XCTAssertEqual(AppAppearance.system.displayName(in: .english), "System")
        XCTAssertEqual(AppAppearance.system.displayName(in: .indonesian), "Sistem")
        XCTAssertEqual(AppAppearance.light.displayName(in: .english), "Light")
        XCTAssertEqual(AppAppearance.light.displayName(in: .indonesian), "Terang")
        XCTAssertEqual(AppAppearance.dark.displayName(in: .english), "Dark")
        XCTAssertEqual(AppAppearance.dark.displayName(in: .indonesian), "Gelap")
    }

    func testGeneralConfigCodableRoundTrip() throws {
        let original = GeneralConfig(
            appearance: .dark,
            translucentWindows: false,
            translucentPopover: true,
            keepAwakeShortcutEnabled: true,
            keepAwakeShortcut: HotkeyBinding(keyCode: UInt32(kVK_ANSI_A), modifiers: [.command, .shift]),
            popoverShortcutEnabled: true,
            popoverShortcut: HotkeyBinding(keyCode: UInt32(kVK_ANSI_P), modifiers: [.control, .command]),
            startWithLayoutsActive: true
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(GeneralConfig.self, from: data)
        XCTAssertEqual(decoded, original)
        XCTAssertTrue(decoded.startWithLayoutsActive)
    }

    func testLegacyGeneralConfigWithoutStartWithLayoutsActiveDefaultsToFalse() throws {
        let encoded = try JSONEncoder().encode(GeneralConfig(
            appearance: .dark,
            translucentWindows: true,
            translucentPopover: false
        ))
        var obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        obj.removeValue(forKey: "startWithLayoutsActive")
        let legacyData = try JSONSerialization.data(withJSONObject: obj)

        let decoded = try JSONDecoder().decode(GeneralConfig.self, from: legacyData)
        XCTAssertEqual(decoded.appearance, .dark)
        XCTAssertFalse(decoded.translucentPopover)
        XCTAssertFalse(decoded.startWithLayoutsActive)
    }

    func testSettingsStorePersistsGeneralAndMigratesOlderV5WithoutGeneral() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-general-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("settings.json")

        // Write a v5 JSON payload without `general` to prove backward compatibility.
        let legacyV5 = """
        {
          "version": 5,
          "animation": { "enabled": true, "durationMs": 250, "easing": "easeOut" },
          "dragSwap": { "enabled": true, "distanceThresholdPt": 30 },
          "diagnosticsEnabled": true,
          "dockReserveAllDisplays": false,
          "language": "en"
        }
        """
        try Data(legacyV5.utf8).write(to: url)

        let store = try SettingsStore(fileURL: url)
        XCTAssertEqual(store.general, .default)

        var updated = store.general
        updated.appearance = .light
        updated.translucentWindows = false
        updated.keepAwakeShortcutEnabled = true
        try store.setGeneral(updated)

        let reloaded = try SettingsStore(fileURL: url)
        XCTAssertEqual(reloaded.general, updated)
    }

    func testBackupArchiveRoundTripWithAndWithoutGeneral() throws {
        let customGeneral = GeneralConfig(
            appearance: .dark,
            translucentWindows: false,
            translucentPopover: false,
            keepAwakeShortcutEnabled: true,
            popoverShortcutEnabled: true
        )

        let archive = BackupArchive(
            exportedAt: Date(timeIntervalSince1970: 1_765_000_000),
            appVersion: "1.0.0",
            layouts: [],
            workspaces: [],
            animation: .default,
            dragSwap: .default,
            dockReserveAllDisplays: false,
            diagnosticsEnabled: true,
            language: .english,
            keepAwake: .default,
            general: customGeneral
        )
        let data = try archive.encodedJSON()
        let decoded = try BackupArchive.decode(from: data)
        XCTAssertEqual(decoded.general, customGeneral)

        let legacyBackup = """
        {
          "schemaVersion": 1,
          "exportedAt": "2026-12-06T00:00:00Z",
          "appVersion": "1.0.0",
          "layouts": [],
          "workspaces": [],
          "animation": { "enabled": true, "durationMs": 250, "easing": "easeOut" },
          "dragSwap": { "enabled": true, "distanceThresholdPt": 30 },
          "dockReserveAllDisplays": false,
          "diagnosticsEnabled": true
        }
        """
        let decodedLegacy = try BackupArchive.decode(from: Data(legacyBackup.utf8))
        XCTAssertNil(decodedLegacy.general)
    }
}
