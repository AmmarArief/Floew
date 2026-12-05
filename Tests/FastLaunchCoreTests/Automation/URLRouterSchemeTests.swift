import XCTest
@testable import FastLaunchCore

/// Verifies URL scheme matching for `fastlaunch://` automation routes.
final class URLRouterSchemeTests: XCTestCase {

    private func route(_ s: String) -> Result<AutomationCommand, URLRoutingError> {
        URLRouter.parse(URL(string: s)!)
    }

    func testPrimarySchemeRoutes() {
        guard case .success = route("fastlaunch://layout/Quads") else {
            return XCTFail("fastlaunch:// should route")
        }
    }

    func testSchemeMatchIsCaseInsensitive() {
        guard case .success = route("FastLaunch://layout/Quads") else {
            return XCTFail("mixed case FastLaunch:// should route")
        }
        guard case .success = route("FASTLAUNCH://layout/Quads") else {
            return XCTFail("upper case FASTLAUNCH:// should route")
        }
    }

    func testUnrelatedSchemesAreRejected() {
        XCTAssertEqual(route("https://layout/Quads"), .failure(.unsupportedScheme))
        XCTAssertEqual(route("scene://layout/Quads"), .failure(.unsupportedScheme))
    }
}
