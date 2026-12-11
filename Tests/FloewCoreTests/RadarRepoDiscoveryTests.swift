import Foundation
import XCTest
@testable import FloewCore

final class RadarRepoDiscoveryTests: XCTestCase {

    private var tempRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-radar-discovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempRoot {
            // Restore permissions before cleanup so FileManager can remove locked dirs.
            let chmod = Process()
            chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
            chmod.arguments = ["-R", "u+rwx", tempRoot.path]
            try? chmod.run()
            chmod.waitUntilExit()
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try super.tearDownWithError()
    }

    func testDiscoversNestedGitReposUpToMaxDepth() throws {
        let repoA = tempRoot.appendingPathComponent("githubrepo/Floew/.git", isDirectory: true)
        let repoB = tempRoot.appendingPathComponent("reporg/tool/.git", isDirectory: true)
        let tooDeep = tempRoot.appendingPathComponent("a/b/c/d/.git", isDirectory: true)
        let ignored = tempRoot.appendingPathComponent("node_modules/pkg/.git", isDirectory: true)

        for url in [repoA, repoB, tooDeep, ignored] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        let result = RadarRepoDiscovery.discover(roots: [tempRoot.path], maxDepth: 3)

        XCTAssertTrue(result.deniedPaths.isEmpty)
        XCTAssertEqual(
            result.repoPaths.map { URL(fileURLWithPath: $0).lastPathComponent },
            ["Floew", "tool"]
        )
    }

    func testReportsPermissionDeniedDirectoriesInsteadOfSilentlyReturningEmpty() throws {
        // Running as root ignores chmod 000; skip only in that environment.
        try XCTSkipIf(geteuid() == 0, "Root bypasses POSIX directory permission checks.")

        let lockedDir = tempRoot.appendingPathComponent("Coding", isDirectory: true)
        try FileManager.default.createDirectory(at: lockedDir, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedDir.path)

        let result = RadarRepoDiscovery.discover(roots: [lockedDir.path], maxDepth: 3)

        XCTAssertTrue(result.repoPaths.isEmpty)
        XCTAssertEqual(result.deniedPaths.count, 1)
        XCTAssertTrue(result.deniedPaths[0].hasSuffix("/Coding"))
    }

    func testMissingDirectoryIsNotReportedAsPermissionDenied() {
        let missing = tempRoot.appendingPathComponent("DoesNotExist").path
        let result = RadarRepoDiscovery.discover(roots: [missing], maxDepth: 3)

        XCTAssertTrue(result.repoPaths.isEmpty)
        XCTAssertTrue(result.deniedPaths.isEmpty)
    }

    func testClassifiesCocoaAndPosixPermissionErrors() {
        let cocoaDenied = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadNoPermission.rawValue)
        let posixEperm = NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
        let posixEacces = NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))
        let wrappedPosix = NSError(
            domain: NSCocoaErrorDomain,
            code: CocoaError.fileReadUnknown.rawValue,
            userInfo: [NSUnderlyingErrorKey: posixEperm]
        )
        let notFound = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadNoSuchFile.rawValue)

        XCTAssertTrue(RadarRepoDiscovery.isPermissionDeniedError(cocoaDenied))
        XCTAssertTrue(RadarRepoDiscovery.isPermissionDeniedError(posixEperm))
        XCTAssertTrue(RadarRepoDiscovery.isPermissionDeniedError(posixEacces))
        XCTAssertTrue(RadarRepoDiscovery.isPermissionDeniedError(wrappedPosix))
        XCTAssertFalse(RadarRepoDiscovery.isPermissionDeniedError(notFound))
    }
}
