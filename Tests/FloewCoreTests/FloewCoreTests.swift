import XCTest
@testable import FloewCore

final class FloewCoreTests: XCTestCase {
    func testVersion() {
        XCTAssertEqual(FloewCore.version, "1.0.0")
    }
}
