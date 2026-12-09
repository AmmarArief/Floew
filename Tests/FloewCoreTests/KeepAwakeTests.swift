import XCTest
@testable import FloewCore

final class KeepAwakeTests: XCTestCase {
    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeUTCDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int = 0) -> Date {
        let comps = DateComponents(
            timeZone: TimeZone(secondsFromGMT: 0),
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
        return utcCalendar.date(from: comps)!
    }

    // MARK: - Duration labels & Codable round-trips

    func testDurationShortAndDisplayLabels() {
        XCTAssertEqual(KeepAwakeDuration.minutes(15).shortLabel, "15m")
        XCTAssertEqual(KeepAwakeDuration.minutes(60).shortLabel, "1h")
        XCTAssertEqual(KeepAwakeDuration.minutes(90).shortLabel, "90m")
        XCTAssertEqual(KeepAwakeDuration.minutes(120).shortLabel, "2h")
        XCTAssertEqual(KeepAwakeDuration.indefinite.shortLabel, "∞")
        XCTAssertEqual(KeepAwakeDuration.until(hour: 9, minute: 5).shortLabel, "09:05")

        XCTAssertEqual(KeepAwakeDuration.minutes(30).displayLabel(in: .english), "30 minutes")
        XCTAssertEqual(KeepAwakeDuration.minutes(30).displayLabel(in: .indonesian), "30 menit")
        XCTAssertEqual(KeepAwakeDuration.minutes(60).displayLabel(in: .english), "1 hour")
        XCTAssertEqual(KeepAwakeDuration.minutes(120).displayLabel(in: .english), "2 hours")
        XCTAssertEqual(KeepAwakeDuration.minutes(120).displayLabel(in: .indonesian), "2 jam")
        XCTAssertEqual(KeepAwakeDuration.indefinite.displayLabel(in: .english), "Indefinite")
        XCTAssertEqual(KeepAwakeDuration.indefinite.displayLabel(in: .indonesian), "Tanpa batas")
        XCTAssertEqual(KeepAwakeDuration.until(hour: 18, minute: 30).displayLabel(in: .english), "Until 18:30")
        XCTAssertEqual(KeepAwakeDuration.until(hour: 18, minute: 30).displayLabel(in: .indonesian), "Sampai 18:30")
    }

    func testDurationCodableRoundTrips() throws {
        let cases: [KeepAwakeDuration] = [
            .minutes(45),
            .indefinite,
            .until(hour: 23, minute: 15),
        ]
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for duration in cases {
            let data = try encoder.encode(duration)
            let decoded = try decoder.decode(KeepAwakeDuration.self, from: data)
            XCTAssertEqual(decoded, duration)
        }
    }

    // MARK: - secondsUntil & resolveTotalSeconds

    func testSecondsUntilSameDay() {
        let now = makeUTCDate(year: 2026, month: 6, day: 15, hour: 10, minute: 15, second: 0)
        let seconds = KeepAwakeEngine.secondsUntil(hour: 11, minute: 45, from: now, calendar: utcCalendar)
        XCTAssertEqual(seconds, 5400, accuracy: 0.001)
    }

    func testSecondsUntilWrapsPastMidnightWhenTargetIsEarlier() {
        let now = makeUTCDate(year: 2026, month: 6, day: 15, hour: 23, minute: 30, second: 0)
        let seconds = KeepAwakeEngine.secondsUntil(hour: 1, minute: 0, from: now, calendar: utcCalendar)
        XCTAssertEqual(seconds, 5400, accuracy: 0.001)
    }

    func testSecondsUntilRollsToNextDayWhenTargetEqualsNow() {
        let now = makeUTCDate(year: 2026, month: 6, day: 15, hour: 10, minute: 0, second: 0)
        let seconds = KeepAwakeEngine.secondsUntil(hour: 10, minute: 0, from: now, calendar: utcCalendar)
        XCTAssertEqual(seconds, 86400, accuracy: 0.001)
    }

    func testSecondsUntilRollsToNextDayWhenTargetPassedBySeconds() {
        let now = makeUTCDate(year: 2026, month: 6, day: 15, hour: 10, minute: 0, second: 30)
        let seconds = KeepAwakeEngine.secondsUntil(hour: 10, minute: 0, from: now, calendar: utcCalendar)
        XCTAssertEqual(seconds, 86370, accuracy: 0.001)
    }

    func testResolveTotalSeconds() {
        let now = makeUTCDate(year: 2026, month: 6, day: 15, hour: 14, minute: 0, second: 0)
        XCTAssertEqual(KeepAwakeEngine.resolveTotalSeconds(for: .minutes(30), now: now, calendar: utcCalendar), 1800)
        XCTAssertNil(KeepAwakeEngine.resolveTotalSeconds(for: .indefinite, now: now, calendar: utcCalendar))
        XCTAssertEqual(
            KeepAwakeEngine.resolveTotalSeconds(for: .until(hour: 15, minute: 30), now: now, calendar: utcCalendar)!,
            5400,
            accuracy: 0.001
        )
    }

    // MARK: - Automation rules & low-battery cutoff

    func testAutomationReasonReturnsNilWhenDisabledOrUnmatched() {
        let env = KeepAwakeEnvironment(
            hasExternalDisplay: true,
            isOnACPower: true,
            batteryPercent: 80,
            runningAppBundleIDs: ["com.apple.dt.Xcode"],
            isScreenLocked: false
        )
        XCTAssertNil(KeepAwakeEngine.automationReason(config: .default, environment: env))

        let config = KeepAwakeConfig(
            triggerOnExternalDisplay: true,
            triggerOnACPower: true,
            triggerAppBundleIDs: ["com.apple.FinalCut"]
        )
        let unmatchedEnv = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 80,
            runningAppBundleIDs: ["com.apple.Safari"],
            isScreenLocked: false
        )
        XCTAssertNil(KeepAwakeEngine.automationReason(config: config, environment: unmatchedEnv))
    }

    func testAutomationReasonPriorityOrder() {
        let config = KeepAwakeConfig(
            triggerOnExternalDisplay: true,
            triggerOnACPower: true,
            triggerAppBundleIDs: ["com.apple.dt.Xcode", "com.docker.docker"]
        )

        let allMatched = KeepAwakeEnvironment(
            hasExternalDisplay: true,
            isOnACPower: true,
            batteryPercent: 100,
            runningAppBundleIDs: ["com.apple.dt.Xcode", "com.docker.docker"],
            isScreenLocked: false
        )
        XCTAssertEqual(KeepAwakeEngine.automationReason(config: config, environment: allMatched), .externalDisplay)

        let acAndApp = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: true,
            batteryPercent: 100,
            runningAppBundleIDs: ["com.apple.dt.Xcode"],
            isScreenLocked: false
        )
        XCTAssertEqual(KeepAwakeEngine.automationReason(config: config, environment: acAndApp), .acPower)

        let appOnly = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 80,
            runningAppBundleIDs: ["com.docker.docker", "com.apple.dt.Xcode"],
            isScreenLocked: false
        )
        XCTAssertEqual(
            KeepAwakeEngine.automationReason(config: config, environment: appOnly),
            .runningApp("com.apple.dt.Xcode")
        )
    }

    func testShouldStopForLowBattery() {
        let config = KeepAwakeConfig(lowBatteryCutoffPercent: 20)

        // Ignored while on AC power even if battery <= threshold
        let onACLow = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: true,
            batteryPercent: 10,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        XCTAssertFalse(KeepAwakeEngine.shouldStopForLowBattery(config: config, environment: onACLow))

        // Stops on battery when <= threshold
        let atThreshold = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 20,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        XCTAssertTrue(KeepAwakeEngine.shouldStopForLowBattery(config: config, environment: atThreshold))

        let belowThreshold = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 12,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        XCTAssertTrue(KeepAwakeEngine.shouldStopForLowBattery(config: config, environment: belowThreshold))

        // Does not stop above threshold
        let aboveThreshold = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 21,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        XCTAssertFalse(KeepAwakeEngine.shouldStopForLowBattery(config: config, environment: aboveThreshold))

        // Does not stop when cutoff is nil or battery is unknown
        let noCutoff = KeepAwakeConfig(lowBatteryCutoffPercent: nil)
        XCTAssertFalse(KeepAwakeEngine.shouldStopForLowBattery(config: noCutoff, environment: belowThreshold))

        let unknownBattery = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: nil,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        XCTAssertFalse(KeepAwakeEngine.shouldStopForLowBattery(config: config, environment: unknownBattery))
    }

    // MARK: - Session state transitions

    func testManualTimedSessionTickExtendAndExpire() {
        var state = KeepAwakeSessionState()
        XCTAssertFalse(state.isActive)

        // Extend on inactive is a no-op
        state.extend(byMinutes: 15)
        XCTAssertFalse(state.isActive)
        XCTAssertNil(state.remainingSeconds)

        state.startManual(duration: .minutes(30))
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activeDuration, .minutes(30))
        XCTAssertEqual(state.activationReason, .manual)
        XCTAssertEqual(state.totalSeconds, 1800)
        XCTAssertEqual(state.remainingSeconds, 1800)

        state.tick(elapsed: 600)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.remainingSeconds, 1200)
        XCTAssertEqual(state.totalSeconds, 1800)

        state.extend(byMinutes: 15)
        XCTAssertEqual(state.remainingSeconds, 2100)
        XCTAssertEqual(state.totalSeconds, 2700)

        // Expire exactly at 0
        state.tick(elapsed: 2100)
        XCTAssertFalse(state.isActive)
        XCTAssertNil(state.activeDuration)
        XCTAssertNil(state.activationReason)
        XCTAssertNil(state.remainingSeconds)
        XCTAssertNil(state.totalSeconds)
    }

    func testManualIndefiniteSessionDoesNotTickOrExtend() {
        var state = KeepAwakeSessionState()
        state.startManual(duration: .indefinite)

        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activeDuration, .indefinite)
        XCTAssertNil(state.remainingSeconds)
        XCTAssertNil(state.totalSeconds)

        state.tick(elapsed: 3600)
        state.extend(byMinutes: 60)

        XCTAssertTrue(state.isActive)
        XCTAssertNil(state.remainingSeconds)
        XCTAssertNil(state.totalSeconds)
    }

    func testManualUntilSessionResolvesClockTarget() {
        let now = makeUTCDate(year: 2026, month: 6, day: 15, hour: 22, minute: 0, second: 0)
        var state = KeepAwakeSessionState()
        state.startManual(duration: .until(hour: 23, minute: 30), now: now, calendar: utcCalendar)

        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activeDuration, .until(hour: 23, minute: 30))
        XCTAssertEqual(state.totalSeconds!, 5400, accuracy: 0.001)
        XCTAssertEqual(state.remainingSeconds!, 5400, accuracy: 0.001)
    }

    func testScreenLockPausesAndResumesExactRemainingSeconds() {
        var state = KeepAwakeSessionState()
        state.startManual(duration: .minutes(15))
        state.tick(elapsed: 123)
        XCTAssertEqual(state.remainingSeconds, 777)

        // Lock with pauseWhenLocked enabled pauses countdown
        state.setScreenLocked(true, pauseWhenLocked: true)
        XCTAssertTrue(state.isPausedForLock)
        state.tick(elapsed: 500)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.remainingSeconds, 777, "ticking must be skipped while paused for lock")

        // Unlock resumes exact remaining seconds
        state.setScreenLocked(false, pauseWhenLocked: true)
        XCTAssertFalse(state.isPausedForLock)
        state.tick(elapsed: 77)
        XCTAssertEqual(state.remainingSeconds, 700)

        // Lock with pauseWhenLocked disabled keeps counting down
        state.setScreenLocked(true, pauseWhenLocked: false)
        XCTAssertFalse(state.isPausedForLock)
        state.tick(elapsed: 100)
        XCTAssertEqual(state.remainingSeconds, 600)

        // Toggling pauseWhenLocked off while locked unpauses immediately
        state.setScreenLocked(true, pauseWhenLocked: true)
        XCTAssertTrue(state.isPausedForLock)
        state.setScreenLocked(true, pauseWhenLocked: false)
        XCTAssertFalse(state.isPausedForLock)
    }

    func testReconcileEnvironmentAutoStartsAndStopsWhenAutomationClears() {
        var state = KeepAwakeSessionState()
        let config = KeepAwakeConfig(triggerOnExternalDisplay: true)

        let connected = KeepAwakeEnvironment(
            hasExternalDisplay: true,
            isOnACPower: false,
            batteryPercent: 80,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        let disconnected = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 80,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )

        state.reconcileEnvironment(config: config, environment: connected)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activationReason, .externalDisplay)
        XCTAssertEqual(state.activeDuration, .indefinite)

        state.reconcileEnvironment(config: config, environment: disconnected)
        XCTAssertFalse(state.isActive)
        XCTAssertNil(state.activationReason)
    }

    func testManualSessionStaysActiveWhenAutomationClears() {
        var state = KeepAwakeSessionState()
        let config = KeepAwakeConfig(triggerOnACPower: true)
        let onAC = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: true,
            batteryPercent: 90,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        let onBattery = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 90,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )

        state.startManual(duration: .minutes(60))
        state.reconcileEnvironment(config: config, environment: onAC)
        XCTAssertEqual(state.activationReason, .manual)

        state.reconcileEnvironment(config: config, environment: onBattery)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activationReason, .manual)
        XCTAssertEqual(state.remainingSeconds, 3600)
    }

    func testManualStopSuppressesAutomationUntilConditionClears() {
        var state = KeepAwakeSessionState()
        let config = KeepAwakeConfig(triggerOnACPower: true)
        let onAC = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: true,
            batteryPercent: 85,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        let onBattery = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 85,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )

        state.reconcileEnvironment(config: config, environment: onAC)
        XCTAssertTrue(state.isActive)

        // User stops manually while still on AC -> should not immediately re-trigger
        state.stop()
        XCTAssertFalse(state.isActive)
        state.reconcileEnvironment(config: config, environment: onAC)
        XCTAssertFalse(state.isActive)

        // Unplugging clears suppression; plugging back in re-triggers
        state.reconcileEnvironment(config: config, environment: onBattery)
        XCTAssertFalse(state.isActive)
        state.reconcileEnvironment(config: config, environment: onAC)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activationReason, .acPower)
    }

    func testManualStopWithoutActiveAutomationDoesNotBlockLaterTrigger() {
        var state = KeepAwakeSessionState()
        let config = KeepAwakeConfig(triggerOnExternalDisplay: true)
        let noDisplay = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: true,
            batteryPercent: 90,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )
        let withDisplay = KeepAwakeEnvironment(
            hasExternalDisplay: true,
            isOnACPower: true,
            batteryPercent: 90,
            runningAppBundleIDs: [],
            isScreenLocked: false
        )

        state.reconcileEnvironment(config: config, environment: noDisplay)
        state.startManual(duration: .minutes(30))
        state.stop()

        state.reconcileEnvironment(config: config, environment: withDisplay)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activationReason, .externalDisplay)
    }

    func testLowBatteryCutoffStopsAnySessionOnBatteryButNotOnAC() {
        var state = KeepAwakeSessionState()
        let config = KeepAwakeConfig(
            triggerAppBundleIDs: ["com.apple.dt.Xcode"],
            lowBatteryCutoffPercent: 20
        )

        let lowOnAC = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: true,
            batteryPercent: 15,
            runningAppBundleIDs: ["com.apple.dt.Xcode"],
            isScreenLocked: false
        )
        let lowOnBattery = KeepAwakeEnvironment(
            hasExternalDisplay: false,
            isOnACPower: false,
            batteryPercent: 15,
            runningAppBundleIDs: ["com.apple.dt.Xcode"],
            isScreenLocked: false
        )

        // Manual session survives low battery while plugged into AC
        state.startManual(duration: .minutes(60))
        state.reconcileEnvironment(config: config, environment: lowOnAC)
        XCTAssertTrue(state.isActive)

        // Unplugging while battery <= threshold stops the manual session and blocks auto-start
        state.reconcileEnvironment(config: config, environment: lowOnBattery)
        XCTAssertFalse(state.isActive)

        // Plugging back into AC allows matching app automation to start
        state.reconcileEnvironment(config: config, environment: lowOnAC)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.activationReason, .runningApp("com.apple.dt.Xcode"))
    }

    // MARK: - SettingsStore persistence & backward compatibility

    func testSettingsStoreKeepAwakeRoundTripAndOnChange() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-keep-awake-settings-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = try SettingsStore(fileURL: fileURL)
        XCTAssertEqual(store.keepAwake, .default)

        var fired = 0
        let token = store.onChange { fired += 1 }
        defer { token.cancel() }

        let custom = KeepAwakeConfig(
            defaultDuration: .until(hour: 19, minute: 30),
            activateOnLaunch: true,
            allowDisplaySleep: true,
            pauseWhenLocked: true,
            triggerOnExternalDisplay: true,
            triggerOnACPower: false,
            triggerAppBundleIDs: ["com.apple.dt.Xcode", "com.figma.Desktop"],
            lowBatteryCutoffPercent: 25,
            rightClickMenuBarToToggle: true,
            showRemainingTimeInMenuBar: true,
            movePointerSlightly: true,
            pointerMoveIntervalSeconds: 60,
            activeIconStyle: .coffee,
            activeIconColor: .emerald
        )

        try store.setKeepAwake(custom)
        XCTAssertEqual(store.keepAwake, custom)
        XCTAssertEqual(fired, 1)

        let reloaded = try SettingsStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.keepAwake, custom)
    }

    func testSettingsStoreLoadsLegacyV5WithoutKeepAwakeField() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("floew-keep-awake-legacy-v5-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let legacyV5 = """
        {
          "version": 5,
          "animation": {"enabled": true, "durationMs": 250, "easing": "easeOut"},
          "dragSwap": {"enabled": true, "distanceThresholdPt": 30},
          "diagnosticsEnabled": true,
          "dockReserveAllDisplays": false,
          "language": "en"
        }
        """
        try Data(legacyV5.utf8).write(to: fileURL)

        let store = try SettingsStore(fileURL: fileURL)
        XCTAssertEqual(store.keepAwake, .default)
        XCTAssertEqual(store.language, .english)
    }

    // MARK: - BackupArchive persistence & backward compatibility

    func testBackupArchiveRoundTripWithKeepAwake() throws {
        let config = KeepAwakeConfig(
            defaultDuration: .minutes(120),
            activateOnLaunch: true,
            allowDisplaySleep: false,
            pauseWhenLocked: true,
            triggerOnExternalDisplay: true,
            triggerOnACPower: true,
            triggerAppBundleIDs: ["com.apple.Terminal"],
            lowBatteryCutoffPercent: 15,
            rightClickMenuBarToToggle: true,
            showRemainingTimeInMenuBar: true,
            movePointerSlightly: true,
            pointerMoveIntervalSeconds: 300,
            activeIconStyle: .flame,
            activeIconColor: .cobalt
        )

        let archive = BackupArchive(
            exportedAt: Date(timeIntervalSince1970: 1_765_000_000),
            appVersion: "1.2.0",
            layouts: [],
            workspaces: [],
            animation: .default,
            dragSwap: .default,
            dockReserveAllDisplays: false,
            diagnosticsEnabled: true,
            language: .indonesian,
            keepAwake: config
        )

        let data = try archive.encodedJSON()
        let decoded = try BackupArchive.decode(from: data)
        XCTAssertEqual(decoded.keepAwake, config)
    }

    func testBackupArchiveDecodesOlderArchiveWithoutKeepAwake() throws {
        let json = """
        {
          "schemaVersion": 1,
          "exportedAt": "2026-12-06T00:00:00Z",
          "appVersion": "1.1.0",
          "layouts": [],
          "workspaces": [],
          "animation": { "enabled": true, "durationMs": 250, "easing": "easeOut" },
          "dragSwap": { "enabled": true, "distanceThresholdPt": 30 },
          "dockReserveAllDisplays": false,
          "diagnosticsEnabled": true
        }
        """

        let decoded = try BackupArchive.decode(from: Data(json.utf8))
        XCTAssertNil(decoded.keepAwake)
    }

    func testExtendUpdatesActiveDurationForMinutesAndUntilRollover() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 23, minute: 0, second: 0))!

        var minutesState = KeepAwakeSessionState()
        minutesState.startManual(duration: .minutes(15), now: now, calendar: cal)
        minutesState.extend(byMinutes: 15)
        XCTAssertEqual(minutesState.activeDuration, .minutes(30))
        XCTAssertEqual(minutesState.remainingSeconds, 1800)

        var untilState = KeepAwakeSessionState()
        untilState.startManual(duration: .until(hour: 23, minute: 45), now: now, calendar: cal)
        untilState.extend(byMinutes: 30)
        XCTAssertEqual(untilState.activeDuration, .until(hour: 0, minute: 15))
        XCTAssertEqual(untilState.remainingSeconds, 4500)
    }

    func testRequiredAssertionsHoldBothSystemAndDisplayWhenScreenStaysOn() {
        // Holding ONLY PreventUserIdleDisplaySleep allows idle system sleep if
        // the screen locks or turns off; Screen On mode must hold BOTH assertions
        // (matching `caffeinate -di`).
        let screenOn = KeepAwakeEngine.requiredAssertions(
            isActive: true,
            isPausedForLock: false,
            allowDisplaySleep: false
        )
        XCTAssertEqual(screenOn, [.preventSystemSleep, .preventDisplaySleep])

        let displaySleepAllowed = KeepAwakeEngine.requiredAssertions(
            isActive: true,
            isPausedForLock: false,
            allowDisplaySleep: true
        )
        XCTAssertEqual(displaySleepAllowed, [.preventSystemSleep])

        XCTAssertTrue(
            KeepAwakeEngine.requiredAssertions(
                isActive: false,
                isPausedForLock: false,
                allowDisplaySleep: false
            ).isEmpty
        )
        XCTAssertTrue(
            KeepAwakeEngine.requiredAssertions(
                isActive: true,
                isPausedForLock: true,
                allowDisplaySleep: false
            ).isEmpty
        )
    }
}
