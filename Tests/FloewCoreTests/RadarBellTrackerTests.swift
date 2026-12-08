import XCTest
@testable import FloewCore

final class RadarBellTrackerTests: XCTestCase {
    // MARK: - Helpers

    private func makeAgent(
        pid: Int32,
        status: RadarAgentStatus,
        kind: RadarAgentKind = .omp,
        name: String = "omp",
        repoName: String? = "Floew"
    ) -> RadarAgentEntry {
        RadarAgentEntry(
            pid: pid,
            name: name,
            kind: kind,
            status: status,
            repoName: repoName
        )
    }

    // MARK: - Arm state

    func testToggleArmsThenDisarms() {
        var tracker = RadarBellTracker()
        let agent = makeAgent(pid: 42, status: .idle)

        XCTAssertTrue(tracker.toggle(agent: agent))
        XCTAssertTrue(tracker.isArmed(42))
        XCTAssertEqual(tracker.armedCount, 1)

        XCTAssertFalse(tracker.toggle(agent: agent))
        XCTAssertFalse(tracker.isArmed(42))
        XCTAssertEqual(tracker.armedCount, 0)
    }

    func testArmIsIdempotent() {
        var tracker = RadarBellTracker()
        let agent = makeAgent(pid: 7, status: .idle)

        tracker.arm(agent: agent)
        tracker.arm(agent: agent)

        XCTAssertEqual(tracker.armedCount, 1)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 7, status: .idle)]).isEmpty)
    }

    // MARK: - Hysteresis

    func testIdleArmedAgentNeverReportsFinished() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 10, status: .idle))

        for _ in 0..<5 {
            XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 10, status: .idle)]).isEmpty)
        }
        XCTAssertFalse(tracker.isReady(10))
    }

    func testSingleCPUSpikeDoesNotFinish() {
        var tracker = RadarBellTracker(busyPollsRequiredForCPU: 2, idlePollsRequiredToFinish: 2)
        tracker.arm(agent: makeAgent(pid: 11, status: .idle))

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 11, status: .active)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 11, status: .idle)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 11, status: .idle)]).isEmpty)
        XCTAssertFalse(tracker.isReady(11))
    }

    func testSustainedCPUActivityFinishesOnce() {
        var tracker = RadarBellTracker(busyPollsRequiredForCPU: 2, idlePollsRequiredToFinish: 2)
        tracker.arm(agent: makeAgent(pid: 12, status: .idle))

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 12, status: .active)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 12, status: .active)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 12, status: .idle)]).isEmpty)

        let events = tracker.evaluate(against: [makeAgent(pid: 12, status: .idle)])
        XCTAssertEqual(events, [.finished(pid: 12, title: "omp · Floew")])
        XCTAssertTrue(tracker.isReady(12))
        XCTAssertEqual(tracker.readyTitles[12], "omp · Floew")
    }

    func testBriefIdleFlutterDoesNotFinish() {
        var tracker = RadarBellTracker(busyPollsRequiredForCPU: 2, idlePollsRequiredToFinish: 3)
        tracker.arm(agent: makeAgent(pid: 13, status: .working))

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 13, status: .idle)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 13, status: .working)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 13, status: .idle)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 13, status: .idle)]).isEmpty)

        var events: [RadarBellEvent] = []
        for _ in 0..<3 {
            events += tracker.evaluate(against: [makeAgent(pid: 13, status: .idle)])
        }
        XCTAssertEqual(events, [.finished(pid: 13, title: "omp · Floew")])
    }

    func testSustainedBusyThenIdleFinishesOnceAndStaysArmedForSecondTurn() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 14, status: .idle))

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 14, status: .working)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 14, status: .idle)]).isEmpty)
        XCTAssertEqual(
            tracker.evaluate(against: [makeAgent(pid: 14, status: .idle)]),
            [.finished(pid: 14, title: "omp · Floew")]
        )

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 14, status: .idle)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 14, status: .idle)]).isEmpty)
        XCTAssertTrue(tracker.isArmed(14), "bell must stay armed after a finished turn")

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 14, status: .working)]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 14, status: .idle)]).isEmpty)
        XCTAssertEqual(
            tracker.evaluate(against: [makeAgent(pid: 14, status: .idle)]),
            [.finished(pid: 14, title: "omp · Floew")],
            "second turn emits exactly one finished event"
        )
    }

    // MARK: - Ready state

    func testNewBusyTurnClearsReadyBadge() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 15, status: .working))
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 15, status: .idle)]).isEmpty)
        XCTAssertEqual(
            tracker.evaluate(against: [makeAgent(pid: 15, status: .idle)]),
            [.finished(pid: 15, title: "omp · Floew")]
        )
        XCTAssertTrue(tracker.isReady(15))

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 15, status: .working)]).isEmpty)
        XCTAssertFalse(tracker.isReady(15))
        XCTAssertNil(tracker.readyTitles[15])
        XCTAssertTrue(tracker.isArmed(15))
    }

    func testAcknowledgeReadyKeepsBellArmed() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 16, status: .working))
        _ = tracker.evaluate(against: [makeAgent(pid: 16, status: .idle)])
        _ = tracker.evaluate(against: [makeAgent(pid: 16, status: .idle)])
        XCTAssertTrue(tracker.isReady(16))

        tracker.acknowledgeReady(pid: 16)

        XCTAssertFalse(tracker.isReady(16))
        XCTAssertNil(tracker.readyTitles[16])
        XCTAssertTrue(tracker.isArmed(16))
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 16, status: .idle)]).isEmpty)
    }

    func testClearAllReadyKeepsBellsArmed() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 17, status: .working))
        tracker.arm(agent: makeAgent(pid: 18, status: .building, kind: .cargo, name: "Cargo / Rust"))
        for _ in 0..<2 {
            _ = tracker.evaluate(against: [
                makeAgent(pid: 17, status: .idle),
                makeAgent(pid: 18, status: .building, kind: .cargo, name: "Cargo / Rust")
            ])
        }
        XCTAssertTrue(tracker.isReady(17))

        tracker.clearAllReady()

        XCTAssertTrue(tracker.readyPIDs.isEmpty)
        XCTAssertTrue(tracker.readyTitles.isEmpty)
        XCTAssertEqual(tracker.armedCount, 2)
    }

    func testToggleOffClearsReadyBadge() {
        var tracker = RadarBellTracker()
        let working = makeAgent(pid: 19, status: .working)
        tracker.arm(agent: working)
        _ = tracker.evaluate(against: [makeAgent(pid: 19, status: .idle)])
        _ = tracker.evaluate(against: [makeAgent(pid: 19, status: .idle)])
        XCTAssertTrue(tracker.isReady(19))

        XCTAssertFalse(tracker.toggle(agent: makeAgent(pid: 19, status: .idle)))

        XCTAssertFalse(tracker.isReady(19))
        XCTAssertNil(tracker.readyTitles[19])
        XCTAssertFalse(tracker.isArmed(19))
    }

    // MARK: - Process exit & teardown

    func testExitedProcessEmitsExitEventOnceAndDisarms() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 20, status: .working))

        let events = tracker.evaluate(against: [])

        XCTAssertEqual(events, [.exited(pid: 20, title: "omp · Floew", isBuild: false)])
        XCTAssertFalse(tracker.isArmed(20))
        XCTAssertEqual(tracker.armedCount, 0)
        XCTAssertTrue(tracker.evaluate(against: []).isEmpty)
    }

    func testExitedBuildReportsIsBuild() {
        var tracker = RadarBellTracker()
        let build = makeAgent(pid: 21, status: .building, kind: .swiftBuild, name: "Swift Build", repoName: nil)
        tracker.arm(agent: build)

        XCTAssertEqual(
            tracker.evaluate(against: []),
            [.exited(pid: 21, title: "Swift Build", isBuild: true)]
        )
    }

    func testUnarmedAgentsAreIgnored() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 22, status: .working))

        let events = tracker.evaluate(against: [
            makeAgent(pid: 22, status: .working),
            makeAgent(pid: 23, status: .idle),
            makeAgent(pid: 24, status: .working)
        ])

        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(tracker.armedCount, 1)
    }

    func testClearAllDropsArmedAndReadyState() {
        var tracker = RadarBellTracker()
        tracker.arm(agent: makeAgent(pid: 25, status: .working))
        _ = tracker.evaluate(against: [makeAgent(pid: 25, status: .idle)])
        _ = tracker.evaluate(against: [makeAgent(pid: 25, status: .idle)])
        XCTAssertTrue(tracker.isReady(25))

        tracker.clearAll()

        XCTAssertEqual(tracker.armedCount, 0)
        XCTAssertTrue(tracker.readyPIDs.isEmpty)
        XCTAssertTrue(tracker.evaluate(against: []).isEmpty)
    }

    func testBuildingArmedAgentFinishesWhenItGoesIdle() {
        var tracker = RadarBellTracker()
        let build = makeAgent(pid: 26, status: .building, kind: .cargo, name: "Cargo / Rust")
        tracker.arm(agent: build)

        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 26, status: .building, kind: .cargo, name: "Cargo / Rust")]).isEmpty)
        XCTAssertTrue(tracker.evaluate(against: [makeAgent(pid: 26, status: .idle, kind: .cargo, name: "Cargo / Rust")]).isEmpty)
        XCTAssertEqual(
            tracker.evaluate(against: [makeAgent(pid: 26, status: .idle, kind: .cargo, name: "Cargo / Rust")]),
            [.finished(pid: 26, title: "Cargo / Rust · Floew")]
        )
    }
}
