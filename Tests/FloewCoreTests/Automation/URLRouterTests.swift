import XCTest
@testable import FloewCore

final class URLRouterTests: XCTestCase {

    // MARK: - Activate workspace

    func testParse_workspaceByName() {
        let url = URL(string: "floew://workspace/Coding")!
        let result = URLRouter.parse(url)
        XCTAssertEqual(result, .success(.activateWorkspace(id: .name("Coding"), force: false)))
    }

    func testParse_workspaceByUUID() {
        let id = UUID()
        let url = URL(string: "floew://workspace/\(id.uuidString)")!
        let result = URLRouter.parse(url)
        XCTAssertEqual(result, .success(.activateWorkspace(id: .uuid(id), force: false)))
    }

    func testParse_workspacePercentEncodedName() {
        let url = URL(string: "floew://workspace/Friday%20review")!
        let result = URLRouter.parse(url)
        XCTAssertEqual(result, .success(.activateWorkspace(id: .name("Friday review"), force: false)))
    }

    func testParse_workspaceForceQuery() {
        let url = URL(string: "floew://workspace/Coding?force=1")!
        let result = URLRouter.parse(url)
        XCTAssertEqual(result, .success(.activateWorkspace(id: .name("Coding"), force: true)))
    }

    // MARK: - Apply layout

    func testParse_layoutByName_withScreenQuery() {
        let url = URL(string: "floew://layout/Halves?screen=primary")!
        let result = URLRouter.parse(url)
        XCTAssertEqual(result, .success(.applyLayout(id: .name("Halves"), force: false, screen: .primary)))
    }

    func testParse_layoutScreenIndex() {
        let url = URL(string: "floew://layout/Quads?screen=1")!
        let result = URLRouter.parse(url)
        XCTAssertEqual(result, .success(.applyLayout(id: .name("Quads"), force: false, screen: .index(1))))
    }

    // MARK: - Free mode

    func testParse_freeModeToggle() {
        let url = URL(string: "floew://free-mode/toggle")!
        XCTAssertEqual(URLRouter.parse(url), .success(.toggleFreeMode))
    }

    func testParse_freeModeOn() {
        XCTAssertEqual(
            URLRouter.parse(URL(string: "floew://free-mode/on")!),
            .success(.setFreeMode(enabled: true))
        )
    }

    func testParse_freeModeOff() {
        XCTAssertEqual(
            URLRouter.parse(URL(string: "floew://free-mode/off")!),
            .success(.setFreeMode(enabled: false))
        )
    }

    func testParse_freeModeUnknownAction() {
        let url = URL(string: "floew://free-mode/sleep")!
        XCTAssertEqual(URLRouter.parse(url), .failure(.unknownRoute))
    }

    // MARK: - Errors

    func testParse_unsupportedScheme() {
        let url = URL(string: "https://workspace/Coding")!
        XCTAssertEqual(URLRouter.parse(url), .failure(.unsupportedScheme))
    }

    func testParse_unknownRoute() {
        let url = URL(string: "floew://nope/x")!
        XCTAssertEqual(URLRouter.parse(url), .failure(.unknownRoute))
    }

    func testParse_missingIdentifier() {
        let url = URL(string: "floew://workspace")!
        XCTAssertEqual(URLRouter.parse(url), .failure(.missingIdentifier))
    }

    func testParse_layoutMissingIdentifier() {
        let url = URL(string: "floew://layout")!
        XCTAssertEqual(URLRouter.parse(url), .failure(.missingIdentifier))
    }

    // MARK: - Forward-compat

    func testParse_unknownQueryKeyIgnored() {
        let url = URL(string: "floew://workspace/Coding?force=1&unknown=foo")!
        let result = URLRouter.parse(url)
        XCTAssertEqual(result, .success(.activateWorkspace(id: .name("Coding"), force: true)))
    }
}
