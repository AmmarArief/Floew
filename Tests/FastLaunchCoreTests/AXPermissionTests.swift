import XCTest
@testable import FastLaunchCore

final class AXPermissionTests: XCTestCase {
    func testCheckDoesNotCrash() {
        _ = AXPermission.check()
    }

    func testSystemSettingsURLIsValid() {
        XCTAssertNotNil(AXPermission.systemSettingsURL)
    }
}
