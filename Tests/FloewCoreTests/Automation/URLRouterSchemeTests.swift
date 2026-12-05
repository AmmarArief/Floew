import XCTest
@testable import FloewCore

/// Verifies URL scheme matching for `floew://` automation routes.
final class URLRouterSchemeTests: XCTestCase {

    private func route(_ s: String) -> Result<AutomationCommand, URLRoutingError> {
        URLRouter.parse(URL(string: s)!)
    }

    func testPrimarySchemeRoutes() {
        guard case .success = route("floew://layout/Quads") else {
            return XCTFail("floew:// should route")
        }
    }

    func testSchemeMatchIsCaseInsensitive() {
        guard case .success = route("Floew://layout/Quads") else {
            return XCTFail("mixed case Floew:// should route")
        }
        guard case .success = route("FLOEW://layout/Quads") else {
            return XCTFail("upper case FLOEW:// should route")
        }
    }

    func testUnrelatedSchemesAreRejected() {
        XCTAssertEqual(route("https://layout/Quads"), .failure(.unsupportedScheme))
        XCTAssertEqual(route("scene://layout/Quads"), .failure(.unsupportedScheme))
    }
}
