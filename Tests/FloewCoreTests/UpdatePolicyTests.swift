import XCTest
@testable import FloewCore

final class UpdatePolicyTests: XCTestCase {
    func testIsStaleHandlesNilAndBoundaries() {
        let now = Date(timeIntervalSince1970: 10_000)
        XCTAssertTrue(UpdatePolicy.isStale(lastChecked: nil, now: now, maxAge: 900))
        XCTAssertFalse(UpdatePolicy.isStale(lastChecked: now.addingTimeInterval(-899), now: now, maxAge: 900))
        XCTAssertTrue(UpdatePolicy.isStale(lastChecked: now.addingTimeInterval(-900), now: now, maxAge: 900))
        XCTAssertTrue(UpdatePolicy.isStale(lastChecked: now.addingTimeInterval(-1200), now: now, maxAge: 900))
    }

    func testParseSHA256DigestAcceptsGitHubPrefixedAndRawHex() {
        let hex = "c5aba9b1fe4d218a3a62713ea3b4257615384cf9805a989001b86ba040068d55"
        XCTAssertEqual(UpdatePolicy.parseSHA256Digest("sha256:\(hex)"), hex)
        XCTAssertEqual(UpdatePolicy.parseSHA256Digest("SHA256:\(hex.uppercased())"), hex)
        XCTAssertEqual(UpdatePolicy.parseSHA256Digest(hex), hex)
        XCTAssertNil(UpdatePolicy.parseSHA256Digest(nil))
        XCTAssertNil(UpdatePolicy.parseSHA256Digest(""))
        XCTAssertNil(UpdatePolicy.parseSHA256Digest("sha256:short"))
        XCTAssertNil(UpdatePolicy.parseSHA256Digest("sha256:" + String(repeating: "z", count: 64)))
    }

    func testVerifySHA256MatchesAndRejectsMismatch() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-sha256-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tmp) }

        try Data("floew-update-payload".utf8).write(to: tmp)
        let digest = try UpdatePolicy.sha256Hex(ofFileAt: tmp)
        XCTAssertEqual(digest.count, 64)
        XCTAssertTrue(try UpdatePolicy.verifySHA256(ofFileAt: tmp, expectedHex: "sha256:\(digest)"))
        XCTAssertFalse(try UpdatePolicy.verifySHA256(
            ofFileAt: tmp,
            expectedHex: "sha256:" + String(repeating: "0", count: 64)
        ))
    }

    func testIsTrustedDownloadURLRestrictsSchemeAndHost() {
        XCTAssertTrue(UpdatePolicy.isTrustedDownloadURL(
            URL(string: "https://github.com/AmmarArief/Floew/releases/download/v1.1.0/Floew-1.1.0.dmg")!
        ))
        XCTAssertTrue(UpdatePolicy.isTrustedDownloadURL(
            URL(string: "https://objects.githubusercontent.com/github-production-release-asset/123")!
        ))
        XCTAssertFalse(UpdatePolicy.isTrustedDownloadURL(
            URL(string: "http://github.com/AmmarArief/Floew/releases/download/v1.1.0/Floew-1.1.0.dmg")!
        ))
        XCTAssertFalse(UpdatePolicy.isTrustedDownloadURL(
            URL(string: "https://evil.example.com/Floew-1.1.0.dmg")!
        ))
    }

    func testRunsFromImmutableLocationDetectsTranslocationAndReadOnly() {
        XCTAssertFalse(UpdatePolicy.runsFromImmutableLocation(
            appPath: "/Applications/Floew.app",
            isVolumeReadOnly: false
        ))
        XCTAssertTrue(UpdatePolicy.runsFromImmutableLocation(
            appPath: "/Applications/Floew.app",
            isVolumeReadOnly: true
        ))
        XCTAssertTrue(UpdatePolicy.runsFromImmutableLocation(
            appPath: "/private/var/folders/xx/AppTranslocation/ABC/d/Floew.app",
            isVolumeReadOnly: false
        ))
    }

    func testETagHeaderOnlyUsedForInSessionAutomaticChecks() {
        // Fresh app launch has no in-memory ETag -> must not send If-None-Match
        // so GitHub returns 200 OK and restores the update banner after Quit + Reopen.
        XCTAssertNil(UpdatePolicy.etagHeader(inMemoryETag: nil, manual: false))
        XCTAssertNil(UpdatePolicy.etagHeader(inMemoryETag: "", manual: false))
        // In-session automatic check reuses ETag for 304 Not Modified (0 quota cost).
        XCTAssertEqual(UpdatePolicy.etagHeader(inMemoryETag: "W/\"abc123\"", manual: false), "W/\"abc123\"")
        // Manual "Check now" always bypasses ETag.
        XCTAssertNil(UpdatePolicy.etagHeader(inMemoryETag: "W/\"abc123\"", manual: true))
    }

    func testShouldPostNotificationOnlyOnceOnAutomaticChecks() {
        XCTAssertTrue(UpdatePolicy.shouldPostNotification(
            forVersion: "1.1.1", lastNotifiedVersion: nil, manual: false
        ))
        XCTAssertFalse(UpdatePolicy.shouldPostNotification(
            forVersion: "1.1.1", lastNotifiedVersion: "1.1.1", manual: false
        ))
        XCTAssertFalse(UpdatePolicy.shouldPostNotification(
            forVersion: "1.1.1", lastNotifiedVersion: nil, manual: true
        ))
        XCTAssertTrue(UpdatePolicy.shouldPostNotification(
            forVersion: "1.2.0", lastNotifiedVersion: "1.1.1", manual: false
        ))
    }
}
