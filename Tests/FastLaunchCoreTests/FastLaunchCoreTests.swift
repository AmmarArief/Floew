import XCTest
@testable import FastLaunchCore

final class FastLaunchCoreTests: XCTestCase {
    func testVersion() {
        XCTAssertEqual(FastLaunchCore.version, "1.0.0")
    }
}
