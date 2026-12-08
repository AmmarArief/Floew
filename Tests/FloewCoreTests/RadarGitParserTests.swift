import XCTest
@testable import FloewCore

final class RadarGitParserTests: XCTestCase {

    // MARK: - git status --porcelain=v1 --branch

    func testParsesCleanBranchStatus() {
        let status = RadarGitParser.parseStatus("## main...origin/main\n")
        XCTAssertEqual(status.branch, "main")
        XCTAssertEqual(status.dirtyCount, 0)
    }

    func testParsesDirtyStatusCountingEveryChangedEntry() {
        let output = """
        ## main...origin/main
         M Sources/App.swift
        ?? Notes.md
        A  Docs/spec.md
         D Old.swift
        """
        let status = RadarGitParser.parseStatus(output)
        XCTAssertEqual(status.branch, "main")
        XCTAssertEqual(status.dirtyCount, 4)
    }

    func testIgnoresBlankLinesWhenCountingDirtyEntries() {
        let output = "## main...origin/main\n\n M a.swift\n\n"
        XCTAssertEqual(RadarGitParser.parseStatus(output).dirtyCount, 1)
    }

    func testParsesDetachedHead() {
        let output = "## HEAD (no branch)\n M a.swift\n"
        let status = RadarGitParser.parseStatus(output)
        XCTAssertEqual(status.branch, "HEAD")
        XCTAssertEqual(status.dirtyCount, 1)
    }

    func testParsesBranchNameWithSlashesAndAheadCount() {
        let output = "## feat/radar-projects-caches...origin/feat/radar-projects-caches [ahead 2]\n"
        let status = RadarGitParser.parseStatus(output)
        XCTAssertEqual(status.branch, "feat/radar-projects-caches")
        XCTAssertEqual(status.dirtyCount, 0)
    }

    func testParsesBranchWithoutUpstream() {
        let status = RadarGitParser.parseStatus("## local-only\n")
        XCTAssertEqual(status.branch, "local-only")
    }

    func testEmptyStatusFallsBackToHEAD() {
        let status = RadarGitParser.parseStatus("")
        XCTAssertEqual(status.branch, "HEAD")
        XCTAssertEqual(status.dirtyCount, 0)
    }

    // MARK: - git worktree list --porcelain

    func testCountsWorktrees() {
        let output = """
        worktree /Users/me/Repo
        HEAD 1111111111111111111111111111111111111111
        branch refs/heads/main

        worktree /Users/me/Repo-hotfix
        HEAD 2222222222222222222222222222222222222222
        branch refs/heads/hotfix

        worktree /Users/me/Repo-detached
        HEAD 3333333333333333333333333333333333333333
        detached

        """
        XCTAssertEqual(RadarGitParser.worktreeCount(from: output), 3)
    }

    func testWorktreeCountIsAtLeastOne() {
        XCTAssertEqual(RadarGitParser.worktreeCount(from: ""), 1)
        XCTAssertEqual(RadarGitParser.worktreeCount(from: "HEAD abc\n"), 1)
    }

    // MARK: - Remote URL normalization

    func testNormalizesScpStyleSSHRemote() {
        XCTAssertEqual(
            RadarGitParser.normalizeRemoteURL("git@github.com:user/repo.git")?.absoluteString,
            "https://github.com/user/repo"
        )
    }

    func testNormalizesSSHURLRemote() {
        XCTAssertEqual(
            RadarGitParser.normalizeRemoteURL("ssh://git@github.com/user/repo.git")?.absoluteString,
            "https://github.com/user/repo"
        )
    }

    func testNormalizesHTTPSRemoteAndStripsGitSuffix() {
        XCTAssertEqual(
            RadarGitParser.normalizeRemoteURL("https://github.com/user/repo.git\n")?.absoluteString,
            "https://github.com/user/repo"
        )
    }

    func testNormalizesRemoteWithoutGitSuffixOrUser() {
        XCTAssertEqual(
            RadarGitParser.normalizeRemoteURL("https://gitlab.com/group/sub/repo/")?.absoluteString,
            "https://gitlab.com/group/sub/repo"
        )
    }

    func testRejectsEmptyOrMalformedRemote() {
        XCTAssertNil(RadarGitParser.normalizeRemoteURL(""))
        XCTAssertNil(RadarGitParser.normalizeRemoteURL("   \n"))
        XCTAssertNil(RadarGitParser.normalizeRemoteURL("not-a-remote"))
    }

    // MARK: - Cache classification

    func testClassifiesCacheKindsFromPath() {
        XCTAssertEqual(
            RadarGitParser.cacheKind(forPath: "/Users/me/Library/Developer/Xcode/DerivedData"),
            .derivedData
        )
        XCTAssertEqual(
            RadarGitParser.cacheKind(forPath: "/Users/me/Library/Developer/Xcode/DerivedData/App-abc123"),
            .derivedData
        )
        XCTAssertEqual(RadarGitParser.cacheKind(forPath: "/Users/me/Code/rust-app/target"), .rustTarget)
        XCTAssertEqual(RadarGitParser.cacheKind(forPath: "/Users/me/Code/swift-app/.build"), .swiftBuild)
        XCTAssertEqual(RadarGitParser.cacheKind(forPath: "/Users/me/Code/web/node_modules"), .nodeModules)
        XCTAssertNil(RadarGitParser.cacheKind(forPath: "/Users/me/Code/web/src"))
    }

    // MARK: - Sizes and sorting

    func testFormatsSizes() {
        XCTAssertEqual(RadarGitParser.formatSize(0), "0 B")
        XCTAssertEqual(RadarGitParser.formatSize(420 * 1_048_576), "420 MB")
        XCTAssertEqual(RadarGitParser.formatSize(7_300_000_000), "6.8 GB")
    }

    func testSortsReposDirtyFirstThenName() {
        let repos = [
            RadarRepoEntry(path: "/b", name: "beta", branch: "main"),
            RadarRepoEntry(path: "/a", name: "Alpha", branch: "main", dirtyCount: 2),
            RadarRepoEntry(path: "/c", name: "gamma", branch: "main"),
            RadarRepoEntry(path: "/d", name: "delta", branch: "main", dirtyCount: 1)
        ]
        XCTAssertEqual(
            RadarGitParser.sortedRepos(repos).map(\.name),
            ["Alpha", "delta", "beta", "gamma"]
        )
    }

    func testSortsCachesLargestFirstAndHidesTinyOnes() {
        let caches = [
            RadarCacheEntry(path: "/a", name: "a", detail: "", kind: .nodeModules, sizeBytes: 2_000_000),
            RadarCacheEntry(path: "/b", name: "b", detail: "", kind: .rustTarget, sizeBytes: 900_000),
            RadarCacheEntry(path: "/c", name: "c", detail: "", kind: .derivedData, sizeBytes: 500_000),
            RadarCacheEntry(path: "/d", name: "d", detail: "", kind: .swiftBuild, sizeBytes: 9_000_000)
        ]
        let sorted = RadarGitParser.sortedCaches(caches)
        XCTAssertEqual(sorted.map(\.path), ["/d", "/a", "/c"],
                       "tiny caches are hidden, except DerivedData")
    }

    // MARK: - Persistence

    func testRadarConfigRoundTripsThroughSettingsStore() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("radar-settings-tests-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = try SettingsStore(fileURL: fileURL)
        let config = RadarConfig(
            watchRootPaths: ["/Users/me/Code", "/Users/me/Lab"],
            enableHerdrIntegration: false,
            preferredTerminal: .ghostty,
            preferredEditor: .zed,
            customAgentPatterns: ["aider"],
            watchAllBuildsByDefault: true
        )
        try store.setRadar(config)
        XCTAssertEqual(store.radar, config)

        let reloaded = try SettingsStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.radar, config)
    }

    func testRadarConfigRoundTripsThroughBackupArchive() throws {
        let config = RadarConfig(
            watchRootPaths: ["/Users/me/Code"],
            enableHerdrIntegration: false,
            preferredTerminal: .warp,
            preferredEditor: .cursor,
            customAgentPatterns: ["aider"],
            watchAllBuildsByDefault: true
        )
        let archive = BackupArchive(
            appVersion: "1.4.0",
            layouts: [],
            workspaces: [],
            animation: .default,
            dragSwap: .default,
            dockReserveAllDisplays: false,
            diagnosticsEnabled: true,
            radar: config
        )
        let decoded = try BackupArchive.decode(from: archive.encodedJSON())
        XCTAssertEqual(decoded.radar, config)
    }
}
