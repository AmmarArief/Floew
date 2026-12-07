import Carbon.HIToolbox
import XCTest
@testable import FloewCore

/// Regression: `HotkeyManager` used to register every hotkey under one
/// hard-coded Carbon signature and to consume every `kEventHotKeyPressed`
/// event it saw. The app runs two managers (`Coordinator`'s layout/workspace
/// chords and `AppDelegate`'s general quick shortcuts), so the first manager's
/// Carbon handler answered `noErr` for the other manager's hotkeys and those
/// shortcuts silently never fired.
final class HotkeyManagerTests: XCTestCase {
    func testEachManagerGetsItsOwnCarbonSignature() {
        let first = HotkeyManager()
        let second = HotkeyManager()
        XCTAssertNotEqual(first.signature, second.signature,
                          "two managers must not share a Carbon signature")
        XCTAssertNotEqual(first.signature, 0)
    }

    func testAllocatedSignaturesAreUniqueAndSharePrefix() {
        let signatures = (0..<32).map { _ in HotkeyManager.allocateSignature() }
        XCTAssertEqual(Set(signatures).count, signatures.count,
                       "each manager needs its own signature namespace")
        for signature in signatures {
            XCTAssertEqual(signature & 0xFFFF_FF00, HotkeyManager.signaturePrefix)
        }
    }

    func testManagerOnlyOwnsHotkeysBuiltFromItsOwnSignature() {
        let mine = HotkeyManager()
        let other = HotkeyManager()
        let myHotKey = EventHotKeyID(signature: mine.signature, id: 1)
        let otherHotKey = EventHotKeyID(signature: other.signature, id: 1)
        XCTAssertTrue(mine.owns(myHotKey))
        XCTAssertFalse(mine.owns(otherHotKey),
                       "an id that collides numerically but belongs to another manager must not be routed here")
    }
}
