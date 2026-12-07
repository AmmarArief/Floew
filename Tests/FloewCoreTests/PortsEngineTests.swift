import Foundation
import XCTest
@testable import FloewCore

final class PortsEngineTests: XCTestCase {
    // MARK: - lsof parsing

    func testParsesIPv4IPv6AndWildcardListeners() {
        let output = """
        p4242
        cnode
        u501
        n127.0.0.1:8787
        TST=LISTEN
        p4242
        cnode
        u501
        n[::1]:3000
        TST=LISTEN
        p5151
        cnginx
        u0
        n*:5000
        TST=LISTEN
        """

        let ports = PortParser.parse(lsofOutput: output, protectedProcessNames: [], selfPID: 1)

        XCTAssertEqual(ports.count, 3)
        XCTAssertEqual(ports.map(\.port), [3000, 5000, 8787])
        XCTAssertEqual(ports.map(\.pid), [4242, 5151, 4242])
        XCTAssertEqual(ports.first(where: { $0.port == 8787 })?.address, "127.0.0.1")
        XCTAssertEqual(ports.first(where: { $0.port == 3000 })?.address, "::1")
        XCTAssertEqual(ports.first(where: { $0.port == 5000 })?.address, "*")
        XCTAssertEqual(ports.first(where: { $0.port == 8787 })?.uid, 501)
    }

    func testDeduplicatesDualStackBindingsForSamePID() {
        let output = """
        p4242
        cnode
        u501
        n*:8080
        TST=LISTEN
        p4242
        cnode
        u501
        n127.0.0.1:8080
        TST=LISTEN
        p999
        cworker
        u501
        n[::]:8080
        TST=LISTEN
        """

        let ports = PortParser.parse(lsofOutput: output, protectedProcessNames: [], selfPID: 1)

        XCTAssertEqual(ports.count, 2)
        XCTAssertEqual(ports.map(\.port), [8080, 8080])
        XCTAssertEqual(ports.first?.pid, 999, "sort is by (port, pid)")
        let node = ports.first { $0.pid == 4242 }
        XCTAssertEqual(node?.address, "127.0.0.1", "concrete bind wins over wildcard")
    }

    func testIgnoresMalformedAndNonListeningLines() {
        let output = """
        pabc
        coutside
        n*:1234
        p77
        cnode
        u501
        nnot-a-socket
        n*:99999
        TST=LISTEN
        n*:4000
        TST=ESTABLISHED
        pgarbage

        p88
        cpython
        u501
        n0.0.0.0:65535
        TQR=0
        TQS=0
        TST=LISTEN
        """

        let ports = PortParser.parse(lsofOutput: output, protectedProcessNames: [], selfPID: 1)

        XCTAssertEqual(ports.count, 1)
        XCTAssertEqual(ports.first?.pid, 88)
        XCTAssertEqual(ports.first?.port, 65535)
    }

    func testEmptyOutputReturnsNoListeners() {
        XCTAssertTrue(PortParser.parse(lsofOutput: "", protectedProcessNames: [], selfPID: 1).isEmpty)
        XCTAssertTrue(PortParser.parse(lsofOutput: "\n\n", protectedProcessNames: [], selfPID: 1).isEmpty)
    }

    func testMarksProtectedProcessesCaseInsensitivelyAndSelfPID() {
        let output = """
        p111
        cControlCenter
        u0
        n*:5000
        TST=LISTEN
        p900
        cFloew
        u501
        n*:6000
        TST=LISTEN
        p222
        cnode
        u501
        n*:7000
        TST=LISTEN
        p1
        claunchd
        u0
        n*:8000
        TST=LISTEN
        """

        let ports = PortParser.parse(
            lsofOutput: output,
            protectedProcessNames: ["controlcenter", "NODE"],
            selfPID: 900
        )

        XCTAssertTrue(ports.first(where: { $0.port == 5000 })!.isSystemOrProtected)
        XCTAssertTrue(ports.first(where: { $0.port == 6000 })!.isSystemOrProtected, "Floew itself is protected")
        XCTAssertTrue(ports.first(where: { $0.port == 7000 })!.isSystemOrProtected, "list matching is case-insensitive")
        XCTAssertTrue(ports.first(where: { $0.port == 8000 })!.isSystemOrProtected, "PID 1 is system")
    }

    func testSortsDeterministicallyByPortThenPID() {
        let output = """
        p500
        czeta
        u501
        n*:9000
        TST=LISTEN
        p400
        calpha
        u501
        n*:3000
        TST=LISTEN
        p300
        cbeta
        u501
        n*:3000
        TST=LISTEN
        """

        let ports = PortParser.parse(lsofOutput: output, protectedProcessNames: [], selfPID: 1)

        XCTAssertEqual(ports.map(\.port), [3000, 3000, 9000])
        XCTAssertEqual(ports.map(\.pid), [300, 400, 500])
    }

    // MARK: - Search & filtering

    private func makePorts() -> [ListeningPort] {
        [
            ListeningPort(pid: 4242, port: 8787, processName: "node"),
            ListeningPort(pid: 4242, port: 3000, processName: "Code Helper"),
            ListeningPort(pid: 777, port: 5432, processName: "postgres", isSystemOrProtected: true),
        ]
    }

    func testSearchMatchesPortProcessNameAndPID() {
        let ports = makePorts()
        XCTAssertEqual(PortParser.filter(ports, searchText: "8787", hideSystemProcesses: false).map(\.port), [8787])
        XCTAssertEqual(PortParser.filter(ports, searchText: "CODE", hideSystemProcesses: false).map(\.port), [3000])
        XCTAssertEqual(PortParser.filter(ports, searchText: "777", hideSystemProcesses: false).map(\.port), [5432])
        XCTAssertEqual(PortParser.filter(ports, searchText: "  node  ", hideSystemProcesses: false).map(\.port), [8787])
        XCTAssertTrue(PortParser.filter(ports, searchText: "does-not-exist", hideSystemProcesses: false).isEmpty)
    }

    func testEmptySearchKeepsEveryPort() {
        XCTAssertEqual(
            PortParser.filter(makePorts(), searchText: "   ", hideSystemProcesses: false).count,
            3
        )
    }

    func testHideSystemProcessesRemovesProtectedPorts() {
        let visible = PortParser.filter(makePorts(), searchText: "", hideSystemProcesses: true)
        XCTAssertEqual(visible.map(\.port), [8787, 3000])
    }

    // MARK: - Tree view grouping

    func testGroupsPreserveSortedPortsInsideEachProcess() {
        let ports = [
            ListeningPort(pid: 10, port: 9000, processName: "node"),
            ListeningPort(pid: 20, port: 5000, processName: "python"),
            ListeningPort(pid: 10, port: 3000, processName: "node"),
            ListeningPort(pid: 10, port: 4000, processName: "node", isSystemOrProtected: true),
        ]

        let groups = PortParser.groups(ports)

        XCTAssertEqual(groups.map(\.pid), [10, 20])
        XCTAssertEqual(groups[0].ports.map(\.port), [3000, 4000, 9000])
        XCTAssertEqual(groups[1].ports.map(\.port), [5000])
        XCTAssertTrue(groups[0].isSystemOrProtected)
        XCTAssertFalse(groups[1].isSystemOrProtected)
        XCTAssertEqual(groups[0].processName, "node")
    }

    // MARK: - cloudflared tunnel list

    func testParsesTunnelListWithTrailingWarningJSON() {
        let raw = """
        2026-12-07T10:00:00Z INF Listing tunnels
        [{"id":"a1","name":"alpha","created_at":"2026-01-02T03:04:05Z","connections":[{"id":"c1","colo_name":"sin01","origin_ip":"1.2.3.4","is_pending_reconnect":false}]},{"id":"b2","name":"beta","connections":[]}]
        {"level":"warn","message":"Your version 2026.10.3 is outdated"}
        """

        let tunnels = CloudflareTunnelParser.parseTunnelList(raw)

        XCTAssertEqual(tunnels.count, 2)
        XCTAssertEqual(tunnels[0].id, "a1")
        XCTAssertEqual(tunnels[0].name, "alpha")
        XCTAssertEqual(tunnels[0].createdAt, "2026-01-02T03:04:05Z")
        XCTAssertEqual(tunnels[0].connections.first?.coloName, "sin01")
        XCTAssertEqual(tunnels[0].connections.first?.originIP, "1.2.3.4")
        XCTAssertTrue(tunnels[0].isConnected)
        XCTAssertEqual(tunnels[1].name, "beta")
        XCTAssertFalse(tunnels[1].isConnected)
    }

    func testParsesTunnelListSkippingLeadingEmptyArrayInLogLine() {
        let raw = """
        {"level":"warn","tags":[],"message":"config [broken] ignored"}
        [{"id":"x1","name":"edge","created_at":"2026-10-31T21:35:43Z","connections":[{"id":"c9","colo_name":"sin23","is_pending_reconnect":false}]}]
        """

        let tunnels = CloudflareTunnelParser.parseTunnelList(raw)

        XCTAssertEqual(tunnels.map(\.name), ["edge"])
        XCTAssertEqual(tunnels.first?.connections.first?.coloName, "sin23")
    }

    func testParsesEmptyTunnelArrayWithWarning() {
        let raw = """
        {"level":"warn","message":"no cert"}
        []
        """

        XCTAssertTrue(CloudflareTunnelParser.parseTunnelList(raw).isEmpty)
    }

    func testMalformedTunnelListReturnsEmpty() {
        XCTAssertTrue(CloudflareTunnelParser.parseTunnelList("").isEmpty)
        XCTAssertTrue(CloudflareTunnelParser.parseTunnelList("[{").isEmpty)
        XCTAssertTrue(CloudflareTunnelParser.parseTunnelList("not json at all").isEmpty)
    }

    // MARK: - Quick Tunnel URL capture

    func testExtractsQuickTunnelURLFromAnsiBoxOutput() {
        let stderr = """
        \u{001B}[36m2026-12-07T10:00:00Z INF\u{001B}[0m Requesting new quick Tunnel on trycloudflare.com...
        \u{001B}[36m+\u{001B}[0m\u{001B}[36m--------------------------------------------------------------------------------------------+\u{001B}[0m
        \u{001B}[36m|\u{001B}[0m  Your quick Tunnel has been created! Visit it at (it may take some time to be reachable):  \u{001B}[36m|\u{001B}[0m
        \u{001B}[36m|\u{001B}[0m  https://random-words-here.trycloudflare.com                                               \u{001B}[36m|\u{001B}[0m
        \u{001B}[36m+\u{001B}[0m\u{001B}[36m--------------------------------------------------------------------------------------------+\u{001B}[0m
        """

        XCTAssertEqual(
            CloudflareTunnelParser.extractQuickTunnelURL(from: stderr),
            "https://random-words-here.trycloudflare.com"
        )
    }

    func testIgnoresNonQuickTunnelURLs() {
        XCTAssertNil(CloudflareTunnelParser.extractQuickTunnelURL(from: "Visit https://example.com/dashboard"))
        XCTAssertNil(CloudflareTunnelParser.extractQuickTunnelURL(from: "no url here"))
    }

    // MARK: - cloudflared version & candidates

    func testParsesCleanCloudflaredVersion() {
        XCTAssertEqual(
            CloudflareTunnelParser.parseVersion("cloudflared version 2026.10.3 (built 2026-10-03-15:22 UTC)"),
            "2026.10.3"
        )
        XCTAssertEqual(
            CloudflareTunnelParser.parseVersion("\u{001B}[32mcloudflared version 2025.2.1\u{001B}[0m"),
            "2025.2.1"
        )
        XCTAssertNil(CloudflareTunnelParser.parseVersion("command not found"))
    }

    func testDefaultBinarySearchPaths() {
        XCTAssertEqual(
            CloudflareTunnelParser.defaultBinaryPaths,
            ["/opt/homebrew/bin/cloudflared", "/usr/local/bin/cloudflared", "/usr/bin/cloudflared"]
        )
    }

    // MARK: - Persistence

    func testPortsConfigCodableRoundTrip() throws {
        let config = PortsConfig(
            hideSystemProcesses: true,
            confirmKillAll: false,
            protectedProcessNames: ["Floew", "Custom Daemon"],
            defaultTunnelScheme: .https,
            customCloudflaredPath: "/opt/homebrew/bin/cloudflared"
        )

        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(PortsConfig.self, from: data)

        XCTAssertEqual(decoded, config)
        XCTAssertEqual(decoded.defaultTunnelScheme, .https)
        XCTAssertEqual(decoded.customCloudflaredPath, "/opt/homebrew/bin/cloudflared")
    }

    func testLegacySettingsV5WithoutPortsUsesDefaults() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-ports-v5-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let json = """
        {"version":5,
         "animation":{"enabled":true,"durationMs":250,"easing":"easeOut"},
         "dragSwap":{"enabled":true,"distanceThresholdPt":30},
         "diagnosticsEnabled":true,
         "dockReserveAllDisplays":false,
         "language":"id",
         "keepAwake":null,
         "general":null}
        """
        try Data(json.utf8).write(to: fileURL)

        let store = try SettingsStore(fileURL: fileURL)

        XCTAssertEqual(store.ports, .default)
        XCTAssertEqual(store.language, .indonesian)
    }

    func testBackupArchiveRoundTripsPorts() throws {
        let config = PortsConfig(
            hideSystemProcesses: true,
            confirmKillAll: false,
            protectedProcessNames: ["Floew", "Guarded"],
            defaultTunnelScheme: .https,
            customCloudflaredPath: "/usr/local/bin/cloudflared"
        )
        let archive = BackupArchive(
            exportedAt: Date(timeIntervalSince1970: 1_765_000_000),
            appVersion: "1.3.0",
            layouts: [],
            workspaces: [],
            animation: .default,
            dragSwap: .default,
            dockReserveAllDisplays: false,
            diagnosticsEnabled: true,
            ports: config
        )

        let decoded = try BackupArchive.decode(from: archive.encodedJSON())

        XCTAssertEqual(decoded.ports, config)
    }

    func testBackupArchiveWithoutPortsRoundTripsNil() throws {
        let archive = BackupArchive(
            exportedAt: Date(timeIntervalSince1970: 1_765_000_000),
            appVersion: "1.2.0",
            layouts: [],
            workspaces: [],
            animation: .default,
            dragSwap: .default,
            dockReserveAllDisplays: false,
            diagnosticsEnabled: true
        )

        let decoded = try BackupArchive.decode(from: archive.encodedJSON())

        XCTAssertNil(decoded.ports)
    }
}
