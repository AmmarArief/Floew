import Foundation
import XCTest
@testable import FloewCore

final class RadarProcessParserTests: XCTestCase {
    // MARK: - `ps` table parsing

    func testParsesPSColumnsAndConvertsKilobytesToBytes() {
        let output = """
          101     1   0.0  10240 /usr/bin/foo
          102   101  12.5  20480 /Applications/My App.app/Contents/MacOS/My App
          103     1   0.0   1024 /opt/homebrew/bin/omp
        """
        let processes = RadarProcessParser.parseProcessTable(psOutput: output, argsOutput: "")

        XCTAssertEqual(processes.map(\.pid), [101, 102, 103])
        XCTAssertEqual(processes[0].parentPID, 1)
        XCTAssertEqual(processes[1].parentPID, 101)
        XCTAssertEqual(processes[1].cpuPercent, 12.5, accuracy: 0.0001)
        XCTAssertEqual(processes[1].memoryBytes, 20_480 * 1024)
        XCTAssertEqual(processes[2].memoryBytes, 1_048_576)
        XCTAssertEqual(processes[1].executable, "/Applications/My App.app/Contents/MacOS/My App")
    }

    func testMergesFullArgumentStringsByPID() {
        let ps = """
          201     1   1.0   2048 /opt/homebrew/bin/omp
          202     1   0.0   1024 /opt/homebrew/bin/omp
        """
        let args = """
          201 --model unified --path "/Users/x/My Project"
          202
        """
        let processes = RadarProcessParser.parseProcessTable(psOutput: ps, argsOutput: args)

        XCTAssertEqual(processes.count, 2)
        XCTAssertEqual(processes[0].arguments, "--model unified --path \"/Users/x/My Project\"")
        XCTAssertEqual(processes[1].arguments, "/opt/homebrew/bin/omp", "missing args fall back to executable")
    }

    func testSkipsMalformedPSRows() {
        let output = """
          garbage
          301 1 abc 1024 /usr/bin/foo
          302 1 0.0 1024
          303 1 0.5 4096 /bin/zsh
        """
        let processes = RadarProcessParser.parseProcessTable(psOutput: output, argsOutput: nil)
        XCTAssertEqual(processes.map(\.pid), [301, 303])
        XCTAssertEqual(processes[0].cpuPercent, 0)
    }

    // MARK: - Classification

    private func makeProcess(
        pid: Int32 = 900,
        executable: String,
        arguments: String? = nil,
        cpu: Double = 0
    ) -> RadarRawProcess {
        RadarRawProcess(
            pid: pid,
            parentPID: 1,
            cpuPercent: cpu,
            memoryBytes: 1_048_576,
            executable: executable,
            arguments: arguments ?? executable
        )
    }

    func testClassifiesKnownAgentsByExecutableBasename() {
        let expectations: [(String, RadarAgentKind)] = [
            ("/opt/homebrew/bin/omp", .omp),
            ("/Users/x/.local/bin/claude", .claude),
            ("/usr/local/bin/agy", .agy),
            ("/usr/local/bin/commandcode", .commandCode),
            ("/usr/local/bin/command-code", .commandCode),
            ("/opt/homebrew/bin/codex", .codex),
            ("/usr/local/bin/gemini", .gemini),
            ("/opt/homebrew/bin/opencode", .openCode),
        ]
        for (path, expected) in expectations {
            XCTAssertEqual(
                RadarProcessParser.classify(makeProcess(executable: path), customPatterns: []),
                expected,
                path
            )
        }
    }

    func testDoesNotClassifyClaudeDesktopAppBundle() {
        let process = makeProcess(executable: "/Applications/Claude.app/Contents/MacOS/Claude")
        XCTAssertNil(RadarProcessParser.classify(process, customPatterns: []))
    }

    func testClassifiesBuildersIncludingNodeLaunchedBuilds() {
        XCTAssertEqual(
            RadarProcessParser.classify(makeProcess(executable: "/Users/x/.cargo/bin/rustc"), customPatterns: []),
            .cargo
        )
        XCTAssertEqual(
            RadarProcessParser.classify(makeProcess(executable: "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-frontend"), customPatterns: []),
            .swiftBuild
        )
        XCTAssertEqual(
            RadarProcessParser.classify(makeProcess(executable: "/usr/bin/xcodebuild", arguments: "xcodebuild -project Floew.xcodeproj"), customPatterns: []),
            .xcodebuild
        )
        let vite = makeProcess(
            executable: "/opt/homebrew/bin/node",
            arguments: "/Users/x/Site/node_modules/.bin/vite --host"
        )
        XCTAssertEqual(RadarProcessParser.classify(vite, customPatterns: []), .nodeBuild)
        let esbuild = makeProcess(
            executable: "/opt/homebrew/bin/bun",
            arguments: "bun node_modules/esbuild/bin/esbuild --watch"
        )
        XCTAssertEqual(RadarProcessParser.classify(esbuild, customPatterns: []), .nodeBuild)
    }

    func testIgnoresShellsFloewPIDAndWatcherProcesses() {
        XCTAssertNil(RadarProcessParser.classify(makeProcess(executable: "/bin/zsh"), customPatterns: []))
        XCTAssertNil(
            RadarProcessParser.classify(
                makeProcess(executable: "/bin/zsh", arguments: "zsh /Users/x/.omp/omp-watch-1.zsh"),
                customPatterns: []
            )
        )
        XCTAssertNil(
            RadarProcessParser.classify(makeProcess(executable: "/Users/x/bin/omp-watch-123"), customPatterns: [])
        )

        let agents = RadarProcessParser.buildAgents(
            processes: [makeProcess(pid: 42, executable: "/opt/homebrew/bin/omp")],
            workingDirectories: [:],
            herdrSessions: [],
            selfPID: 42,
            customPatterns: []
        )
        XCTAssertTrue(agents.isEmpty, "Floew's own PID never appears")
    }

    func testCustomPatternsClassifyUnknownAgents() {
        let custom = makeProcess(executable: "/usr/local/bin/my-agent", arguments: "my-agent --serve")
        XCTAssertEqual(
            RadarProcessParser.classify(custom, customPatterns: ["my-agent"]),
            .custom
        )
        XCTAssertNil(
            RadarProcessParser.classify(custom, customPatterns: []),
            "unmatched processes are not agents"
        )
    }

    // MARK: - `lsof -Fn` parsing

    func testParsesLsofCwdRecords() {
        let output = """
        p103
        fcwd
        n/Users/ammar/Documents/Coding/Floew
        p104
        fcwd
        n/Users/ammar/Documents/Coding/My Project
        p105
        f1
        n/Users/ammar/Library/Logs/foo.log
        """
        let directories = RadarProcessParser.parseWorkingDirectories(lsofOutput: output)
        XCTAssertEqual(directories.count, 2)
        XCTAssertEqual(directories[103], "/Users/ammar/Documents/Coding/Floew")
        XCTAssertEqual(directories[104], "/Users/ammar/Documents/Coding/My Project")
        XCTAssertNil(directories[105], "non-cwd file descriptors are ignored")
    }

    func testIgnoresMalformedLsofOutput() {
        let output = """
        garbage
        pabc
        fcwd
        n/nowhere
        p42
        fcwd
        """
        XCTAssertTrue(RadarProcessParser.parseWorkingDirectories(lsofOutput: output).isEmpty)
    }

    // MARK: - Herdr `hc ls --json` parsing

    func testParsesHerdrSessionsAndExtractsTabName() throws {
        let json = """
        [
          {"address": "h-1", "agent": "omp", "cwd": "/Users/x/Floew", "status": "working", "where": "repogit / Floew"},
          {"address": "h-2", "agent": "claude", "cwd": "/Users/x/Site", "status": "idle", "where": "Site"},
          {"address": "h-1", "agent": "omp", "cwd": "/Users/x/Floew", "status": "working", "where": "repogit / Floew"}
        ]
        """
        let sessions = RadarProcessParser.parseHerdrSessions(json: json)
        XCTAssertEqual(sessions.count, 2, "duplicate addresses are collapsed")
        XCTAssertEqual(sessions[0].address, "h-1")
        XCTAssertEqual(sessions[0].agent, "omp")
        XCTAssertEqual(sessions[0].cwd, "/Users/x/Floew")
        XCTAssertEqual(sessions[0].status, "working")
        XCTAssertEqual(sessions[0].tabName, "Floew")
        XCTAssertEqual(sessions[1].tabName, "Site")
    }

    func testParsesHerdrSessionsInsideWrapperObject() {
        let json = """
        {"ok": true, "sessions": [
          {"address": "h-9", "agent": "codex", "cwd": "/tmp/repo", "status": "blocked", "where": "repo"}
        ]}
        """
        let sessions = RadarProcessParser.parseHerdrSessions(json: json)
        XCTAssertEqual(sessions.map(\.address), ["h-9"])
        XCTAssertEqual(sessions[0].status, "blocked")
        XCTAssertEqual(sessions[0].tabName, "repo")
    }

    func testParsesLiveHerdrTerminalsWrapper() {
        let json = """
        {
          "hidden_finished": 15,
          "machines": [{"name": "lightsail", "state": "connected"}],
          "terminals": [
            {"address": "t89", "agent": "zsh", "cwd": "/Users/ammar", "state": "live", "turn": 6, "where": "website / Delisert"},
            {"address": "t13f", "agent": "omp", "cwd": "/Users/ammar", "state": "live", "status": "working", "turn": 0, "where": "repogit / Floew"}
          ]
        }
        """
        let sessions = RadarProcessParser.parseHerdrSessions(json: json)
        XCTAssertEqual(sessions.map(\.address), ["t89", "t13f"])
        XCTAssertEqual(sessions[0].agent, "zsh")
        XCTAssertNil(sessions[0].status)
        XCTAssertEqual(sessions[0].tabName, "Delisert")
        XCTAssertEqual(sessions[1].status, "working")
        XCTAssertEqual(sessions[1].tabName, "Floew")
    }

    func testRejectsInvalidHerdrJSON() {
        XCTAssertTrue(RadarProcessParser.parseHerdrSessions(json: "not json").isEmpty)
        XCTAssertTrue(RadarProcessParser.parseHerdrSessions(json: "[]").isEmpty)
        XCTAssertTrue(RadarProcessParser.parseHerdrSessions(json: "").isEmpty)
    }

    // MARK: - Status resolution & Herdr matching

    func testResolvesStatusFromKindCPUAndHerdr() {
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .cargo, cpuPercent: 0, herdrStatus: "idle"),
            .building
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 0, herdrStatus: "working"),
            .working
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 5.0, herdrStatus: nil),
            .active
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 4.9, herdrStatus: nil),
            .idle,
            "CPU blips below the 5% threshold must not flip an idle agent to active"
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 1.4, herdrStatus: "idle"),
            .idle
        )
    }

    func testHerdrIdleStatusBeatsHighCPUBlip() {
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 8.0, herdrStatus: "idle"),
            .idle
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .agy, cpuPercent: 12.0, herdrStatus: "waiting"),
            .idle
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .claude, cpuPercent: 9.0, herdrStatus: "done"),
            .idle
        )
    }

    func testHerdrStatusNormalization() {
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 0, herdrStatus: "  Idle \n"),
            .idle
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 0, herdrStatus: "RUNNING"),
            .working
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 0, herdrStatus: "busy"),
            .working
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 0, herdrStatus: "ready"),
            .idle
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 0, herdrStatus: ""),
            .idle
        )
        XCTAssertEqual(
            RadarProcessParser.resolveStatus(kind: .omp, cpuPercent: 7.0, herdrStatus: "unknown-state"),
            .active,
            "unrecognised Herdr states fall back to the CPU heuristic"
        )
    }

    func testMatchesHerdrSessionByNormalizedWorkingDirectory() {
        let process = makeProcess(pid: 501, executable: "/opt/homebrew/bin/omp", cpu: 0.2)
        let sessions = [
            HerdrSessionSnapshot(
                address: "h-1",
                agent: "omp",
                cwd: "/Users/x/Floew/",
                status: "working",
                whereLocation: "repogit / Floew",
                tabName: "Floew"
            )
        ]
        let agents = RadarProcessParser.buildAgents(
            processes: [process],
            workingDirectories: [501: "/Users/x/Floew"],
            herdrSessions: sessions,
            selfPID: 1,
            customPatterns: []
        )
        XCTAssertEqual(agents.count, 1)
        XCTAssertEqual(agents[0].herdrTerminalAddress, "h-1")
        XCTAssertEqual(agents[0].herdrTabName, "Floew")
        XCTAssertEqual(agents[0].status, .working)
    }

    func testMatchesHerdrSessionByPaneAgentNameWhenCwdDiffers() {
        let process = makeProcess(pid: 502, executable: "/usr/local/bin/claude")
        let sessions = [
            HerdrSessionSnapshot(
                address: "h-7",
                agent: "claude",
                cwd: "/Users/x/Other",
                status: "working",
                whereLocation: nil,
                tabName: nil
            )
        ]
        let agents = RadarProcessParser.buildAgents(
            processes: [process],
            workingDirectories: [502: "/Users/x/Project"],
            herdrSessions: sessions,
            selfPID: 1,
            customPatterns: []
        )
        XCTAssertEqual(agents[0].herdrTerminalAddress, "h-7")
        XCTAssertEqual(agents[0].status, .working)
    }

    func testPrefersPaneRunningSameAgentOverShellPaneInSameDirectory() {
        let process = makeProcess(pid: 504, executable: "/opt/homebrew/bin/omp")
        let sessions = [
            HerdrSessionSnapshot(
                address: "t-shell",
                agent: "zsh",
                cwd: "/Users/x/Floew",
                status: nil,
                whereLocation: "repogit / Floew",
                tabName: "Floew"
            ),
            HerdrSessionSnapshot(
                address: "t-omp",
                agent: "omp",
                cwd: "/Users/x/Floew",
                status: "working",
                whereLocation: "repogit / Floew",
                tabName: "Floew"
            ),
        ]
        let agents = RadarProcessParser.buildAgents(
            processes: [process],
            workingDirectories: [504: "/Users/x/Floew"],
            herdrSessions: sessions,
            selfPID: 1,
            customPatterns: []
        )
        XCTAssertEqual(agents[0].herdrTerminalAddress, "t-omp")
        XCTAssertEqual(agents[0].status, .working)
    }

    func testMatchesAntigravityPaneAliasForAGY() {
        let process = makeProcess(pid: 505, executable: "/usr/local/bin/agy")
        let sessions = [
            HerdrSessionSnapshot(
                address: "t-agy",
                agent: "antigravity",
                cwd: "/Users/x/Floew",
                status: "working",
                whereLocation: nil,
                tabName: nil
            )
        ]
        let agents = RadarProcessParser.buildAgents(
            processes: [process],
            workingDirectories: [505: "/Users/x/Floew"],
            herdrSessions: sessions,
            selfPID: 1,
            customPatterns: []
        )
        XCTAssertEqual(agents[0].kind, .agy)
        XCTAssertEqual(agents[0].herdrTerminalAddress, "t-agy")
        XCTAssertEqual(agents[0].status, .working)
    }

    func testBuildsEntryFieldsFromProcessAndDirectory() {
        let process = makeProcess(pid: 503, executable: "/opt/homebrew/bin/omp", cpu: 6.0)
        let agents = RadarProcessParser.buildAgents(
            processes: [process],
            workingDirectories: [503: "/Users/x/Floew"],
            herdrSessions: [],
            selfPID: 1,
            customPatterns: []
        )
        XCTAssertEqual(agents[0].name, "omp")
        XCTAssertEqual(agents[0].kind, .omp)
        XCTAssertEqual(agents[0].workingDirectory, "/Users/x/Floew")
        XCTAssertEqual(agents[0].memoryBytes, 1_048_576)
        XCTAssertEqual(agents[0].status, .active)
        XCTAssertFalse(agents[0].isBellArmed)
    }

    // MARK: - `.git/HEAD` branch resolution

    func testParsesGitHeadRefAndDetachedSHA() {
        XCTAssertEqual(RadarProcessParser.parseGitHEAD("ref: refs/heads/feat/radar-agents\n"), "feat/radar-agents")
        XCTAssertEqual(RadarProcessParser.parseGitHEAD("ref: refs/heads/main"), "main")
        XCTAssertEqual(
            RadarProcessParser.parseGitHEAD("8f4a1b9c2d3e4f5a6b7c8d9e0f1a2b3c4d5e6f70\n"),
            "8f4a1b9"
        )
        XCTAssertNil(RadarProcessParser.parseGitHEAD(""))
        XCTAssertNil(RadarProcessParser.parseGitHEAD("ref: \n"))
    }

    func testResolvesBranchWalkingUpParentChain() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("Sources/App", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let gitDir = root.appendingPathComponent(".git", isDirectory: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try "ref: refs/heads/feat/radar-agents\n".write(
            to: gitDir.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )

        let context = RadarProcessParser.resolveGitContext(startingAt: nested.path)
        XCTAssertEqual(context?.branch, "feat/radar-agents")
        XCTAssertEqual(context?.root, root.path)
    }

    func testResolvesWorktreeGitDirPointerAndDetachedHead() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let worktree = root.appendingPathComponent("worktree", isDirectory: true)
        let gitDir = root.appendingPathComponent("main/.git/worktrees/worktree", isDirectory: true)
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try "gitdir: \(gitDir.path)\n".write(
            to: worktree.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )
        try "0123456789abcdef0123456789abcdef01234567\n".write(
            to: gitDir.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )

        let context = RadarProcessParser.resolveGitContext(startingAt: worktree.path)
        XCTAssertEqual(context?.root, worktree.path)
        XCTAssertEqual(context?.branch, "0123456")
    }

    // MARK: - Formatting & sorting

    func testFormatsBytesAndCPUPercent() {
        XCTAssertEqual(RadarProcessParser.formatBytes(0), "0 B")
        XCTAssertEqual(RadarProcessParser.formatBytes(1024), "1.0 KB")
        XCTAssertEqual(RadarProcessParser.formatBytes(5_242_880), "5.0 MB")
        XCTAssertEqual(RadarProcessParser.formatBytes(1_073_741_824), "1.0 GB")
        XCTAssertEqual(RadarProcessParser.formatCPUPercent(12.46), "12.5%")
    }

    func testSortsBusyAgentsFirstThenByCPUThenName() {
        func entry(_ pid: Int32, _ name: String, _ status: RadarAgentStatus, _ cpu: Double) -> RadarAgentEntry {
            RadarAgentEntry(pid: pid, name: name, kind: .omp, status: status, cpuPercent: cpu)
        }
        let entries = [
            entry(1, "idle-z", .idle, 0),
            entry(2, "idle-a", .idle, 0),
            entry(3, "working-low", .working, 5),
            entry(4, "building", .building, 0),
            entry(5, "active-high", .active, 10),
            entry(6, "working-high", .working, 20),
        ]
        let sorted = RadarProcessParser.sortAgents(entries)
        XCTAssertEqual(
            sorted.map(\.name),
            ["working-high", "active-high", "working-low", "building", "idle-a", "idle-z"]
        )
    }

    // MARK: - Helpers

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("RadarProcessParserTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
