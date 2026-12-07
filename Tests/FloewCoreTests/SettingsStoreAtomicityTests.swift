import XCTest
@testable import FloewCore

/// Regression: every `SettingsStore` setter assigned the new value to its
/// in-memory property *before* writing to disk. A failed write (disk full,
/// read-only volume, revoked permissions) therefore left the store — and every
/// SwiftUI view observing it — showing a setting that was never saved, while
/// the throwing setter was usually called with `try?`. The setters now write
/// first and only then commit the value and notify observers.
final class SettingsStoreAtomicityTests: XCTestCase {
    private var directory: URL!
    private var fileURL: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-settings-atomic-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("settings.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o700 as NSNumber],
            ofItemAtPath: directory.path
        )
        try? FileManager.default.removeItem(at: directory)
    }

    /// Makes the store's parent directory unwritable so the next `persist()`
    /// fails at the filesystem boundary rather than at a mock.
    private func makeStoreDirectoryReadOnly() throws {
        try XCTSkipIf(geteuid() == 0, "root ignores directory write permissions")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o500 as NSNumber],
            ofItemAtPath: directory.path
        )
    }

    func testFailedWriteKeepsAnimationUnchangedAndSilencesObservers() throws {
        let store = try SettingsStore(fileURL: fileURL)
        var fired = 0
        let token = store.onChange { fired += 1 }
        let originalAnimation = store.animation
        let fileBefore = try Data(contentsOf: fileURL)

        try makeStoreDirectoryReadOnly()
        XCTAssertThrowsError(
            try store.setAnimation(AnimationConfig(enabled: false, durationMs: 400, easing: .linear))
        )

        XCTAssertEqual(store.animation, originalAnimation,
                       "an unsaved value must not become the store's state")
        XCTAssertEqual(fired, 0, "observers must not be told about a change that never landed")
        XCTAssertEqual(try Data(contentsOf: fileURL), fileBefore)
        token.cancel()
    }

    func testFailedWriteKeepsEveryPublishedSettingUnchanged() throws {
        let store = try SettingsStore(fileURL: fileURL)
        let originalDragSwap = store.dragSwap
        let originalLanguage = store.language
        let originalDiagnostics = store.diagnosticsEnabled

        try makeStoreDirectoryReadOnly()
        XCTAssertThrowsError(try store.setDragSwap(DragSwapConfig(enabled: false, distanceThresholdPt: 90)))
        XCTAssertThrowsError(try store.setLanguage(.indonesian))
        XCTAssertThrowsError(try store.setDiagnosticsEnabled(false))

        XCTAssertEqual(store.dragSwap, originalDragSwap)
        XCTAssertEqual(store.language, originalLanguage)
        XCTAssertEqual(store.diagnosticsEnabled, originalDiagnostics)
    }

    func testSuccessfulWriteStillCommitsAndNotifies() throws {
        let store = try SettingsStore(fileURL: fileURL)
        var fired = 0
        let token = store.onChange { fired += 1 }

        let updated = AnimationConfig(enabled: false, durationMs: 320, easing: .spring)
        try store.setAnimation(updated)

        XCTAssertEqual(store.animation, updated)
        XCTAssertEqual(fired, 1)
        XCTAssertEqual(try SettingsStore(fileURL: fileURL).animation, updated)
        token.cancel()
    }
}
