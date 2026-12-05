import XCTest
@testable import FloewCore

final class AXPermissionTests: XCTestCase {
    func testCheckDoesNotCrash() {
        _ = AXPermission.check()
    }

    func testSystemSettingsURLIsValid() {
        XCTAssertNotNil(AXPermission.systemSettingsURL)
    }
}
