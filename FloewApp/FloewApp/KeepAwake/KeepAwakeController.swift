import AppKit
import Combine
import CoreGraphics
import FloewCore
import class FloewCore.Cancellable
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// macOS controller that drives Floew's Keep Awake sleep assertions,
/// hardware/app environment sensors, lock pause/resume, pointer nudges,
/// and optional closed-lid `pmset` sleep override.
@MainActor
final class KeepAwakeController: KeepAwakeManaging {
    @Published private(set) var isActive: Bool = false
    @Published private(set) var isPausedForLock: Bool = false
    @Published private(set) var isClosedLidActive: Bool = false
    @Published private(set) var activeDuration: KeepAwakeDuration? = nil
    @Published private(set) var activationReason: KeepAwakeActivationReason? = nil
    @Published private(set) var remainingSeconds: TimeInterval? = nil
    @Published private(set) var totalSeconds: TimeInterval? = nil
    @Published private(set) var environment: KeepAwakeEnvironment = .unknown
    @Published private(set) var lastError: String? = nil

    private let settingsStore: SettingsStore
    private var state = KeepAwakeSessionState()

    private var activeAssertions: [KeepAwakeAssertionKind: IOPMAssertionID] = [:]

    private var isMonitoring: Bool = false
    private var isTerminating: Bool = false
    private var isUpdatingClosedLid: Bool = false

    private var settingsToken: Cancellable?
    private var defaultCenterObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    private var countdownTimer: Timer?
    private var lastTickDate: Date?
    private var powerPollTimer: Timer?
    private var powerPollInterval: TimeInterval?
    nonisolated(unsafe) private var powerSourceRunLoopSource: CFRunLoopSource?
    private var pointerNudgeTimer: Timer?
    private var activePointerInterval: Int?

    /// Event-driven power-source callback. Replaces the old always-on 10 s poll
    /// for plug/unplug detection; `IOPSNotificationCreateRunLoopSource` only
    /// wakes the app when the power source actually changes.
    private static let powerSourceChangedCallback: IOPowerSourceCallbackType = { context in
        guard let context else { return }
        let controller = Unmanaged<KeepAwakeController>.fromOpaque(context).takeUnretainedValue()
        MainActor.assumeIsolated {
            controller.refreshPowerState()
        }
    }

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        self.settingsToken = settingsStore.onChange { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleSettingsChanged()
            }
        }
    }

    deinit {
        // `cleanupOnTerminate()` is the normal path, but it only runs from
        // `applicationWillTerminate`. Anything that drops the controller
        // without going through it (a preview, a future re-created
        // controller) would otherwise leave three repeating timers firing on
        // the main run loop and every NotificationCenter token registered
        // forever, since the center retains observer tokens independently of
        // the closures' weak captures.
        countdownTimer?.invalidate()
        powerPollTimer?.invalidate()
        pointerNudgeTimer?.invalidate()

        for token in defaultCenterObservers {
            NotificationCenter.default.removeObserver(token)
        }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            workspaceCenter.removeObserver(token)
        }
        let distributedCenter = DistributedNotificationCenter.default()
        for token in distributedObservers {
            distributedCenter.removeObserver(token)
        }
        settingsToken?.cancel()

        if let source = powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    // MARK: - Lifecycle

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true

        environment = captureEnvironment(isScreenLocked: false)
        isClosedLidActive = Self.readSystemSleepDisabled()
        registerObservers()
        startPowerSourceObservation()

        let config = settingsStore.keepAwake
        if config.activateOnLaunch {
            state.startManual(duration: config.defaultDuration)
        }
        state.reconcileEnvironment(config: config, environment: environment)
        syncAll()
    }

    func cleanupOnTerminate() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        lastTickDate = nil

        powerPollTimer?.invalidate()
        powerPollTimer = nil
        powerPollInterval = nil
        stopPowerSourceObservation()

        pointerNudgeTimer?.invalidate()
        pointerNudgeTimer = nil
        activePointerInterval = nil

        for token in defaultCenterObservers {
            NotificationCenter.default.removeObserver(token)
        }
        defaultCenterObservers.removeAll()

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            workspaceCenter.removeObserver(token)
        }
        workspaceObservers.removeAll()

        let distributedCenter = DistributedNotificationCenter.default()
        for token in distributedObservers {
            distributedCenter.removeObserver(token)
        }
        distributedObservers.removeAll()

        settingsToken?.cancel()
        settingsToken = nil
        isMonitoring = false
        isTerminating = true

        releaseSleepAssertion()

        if isClosedLidActive || isUpdatingClosedLid {
            _ = Self.runAdminPmset(disableSleep: false, language: settingsStore.language)
            isClosedLidActive = false
        }
    }

    // MARK: - KeepAwakeManaging

    func start(duration: KeepAwakeDuration) {
        lastError = nil
        state.startManual(duration: duration)
        if environment.isScreenLocked {
            state.setScreenLocked(true, pauseWhenLocked: settingsStore.keepAwake.pauseWhenLocked)
        }
        syncAll()
    }

    func toggleDefault() {
        if state.isActive {
            stop()
        } else {
            start(duration: settingsStore.keepAwake.defaultDuration)
        }
    }

    func extend(byMinutes minutes: Int) {
        state.extend(byMinutes: minutes)
        syncAll()
    }

    func stop() {
        state.stop()
        syncAll()
    }

    func setClosedLidEnabled(_ enabled: Bool) {
        guard enabled != isClosedLidActive, !isUpdatingClosedLid, !isTerminating else { return }
        isUpdatingClosedLid = true
        lastError = nil
        let lang = settingsStore.language

        Task { [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) {
                KeepAwakeController.runAdminPmset(disableSleep: enabled, language: lang)
            }.value

            guard let self else { return }
            self.isUpdatingClosedLid = false
            if self.isTerminating {
                if case .success = outcome, enabled {
                    _ = Self.runAdminPmset(disableSleep: false, language: lang)
                }
                self.isClosedLidActive = false
                return
            }
            switch outcome {
            case .success:
                self.isClosedLidActive = enabled
            case .cancelled:
                // User cancelled the authorization prompt; keep prior state quietly.
                break
            case .failure(let message):
                self.lastError = message
            }
        }
    }

    func clearError() {
        lastError = nil
    }

    // MARK: - State, Assertion & Timer Sync

    private func handleSettingsChanged() {
        let config = settingsStore.keepAwake
        state.setScreenLocked(environment.isScreenLocked, pauseWhenLocked: config.pauseWhenLocked)
        state.reconcileEnvironment(config: config, environment: environment)
        syncAll()
    }

    /// Re-reads the hardware environment on demand. Called when the popover or
    /// Settings becomes visible so the battery readout is never a poll interval
    /// stale, which lets the idle poll stay slow.
    func refreshEnvironment() {
        refreshPowerState()
    }

    private func handleEnvironmentChanged() {
        let config = settingsStore.keepAwake
        let hitLowBattery = KeepAwakeEngine.shouldStopForLowBattery(config: config, environment: environment)
        state.reconcileEnvironment(config: config, environment: environment)
        syncAll()
        if hitLowBattery && isClosedLidActive {
            setClosedLidEnabled(false)
        }
    }

    private func handleScreenLockChanged(locked: Bool) {
        environment.isScreenLocked = locked
        state.setScreenLocked(locked, pauseWhenLocked: settingsStore.keepAwake.pauseWhenLocked)
        syncAll()
    }

    private func syncAll() {
        // Publish only real changes: every assignment to a `@Published` property
        // schedules SwiftUI invalidation, and the countdown ticks once a second.
        if isActive != state.isActive { isActive = state.isActive }
        if isPausedForLock != state.isPausedForLock { isPausedForLock = state.isPausedForLock }
        if activeDuration != state.activeDuration { activeDuration = state.activeDuration }
        if activationReason != state.activationReason { activationReason = state.activationReason }
        if remainingSeconds != state.remainingSeconds { remainingSeconds = state.remainingSeconds }
        if totalSeconds != state.totalSeconds { totalSeconds = state.totalSeconds }

        syncSleepAssertion()
        syncCountdownTimer()
        syncPointerNudgeTimer()
        syncPowerPollTimer()
    }

    private func syncSleepAssertion() {
        let desired = KeepAwakeEngine.requiredAssertions(
            isActive: state.isActive,
            isPausedForLock: state.isPausedForLock,
            allowDisplaySleep: settingsStore.keepAwake.allowDisplaySleep
        )
        guard !desired.isEmpty else {
            releaseSleepAssertion()
            return
        }

        // Release any assertion kinds no longer requested (e.g., display sleep toggled on).
        for kind in Array(activeAssertions.keys) where !desired.contains(kind) {
            if let id = activeAssertions.removeValue(forKey: kind) {
                IOPMAssertionRelease(id)
            }
        }

        // Create any missing assertions so Screen On holds BOTH System + Display sleep locks.
        for kind in desired where activeAssertions[kind] == nil {
            let cfType: CFString = switch kind {
            case .preventSystemSleep:
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString
            case .preventDisplaySleep:
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString
            }
            var newAssertionID: IOPMAssertionID = 0
            let status = IOPMAssertionCreateWithName(
                cfType,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Floew Keep Awake" as CFString,
                &newAssertionID
            )
            if status == kIOReturnSuccess {
                activeAssertions[kind] = newAssertionID
            } else {
                releaseSleepAssertion()
                state.stop()
                isActive = false
                isPausedForLock = false
                activeDuration = nil
                activationReason = nil
                remainingSeconds = nil
                totalSeconds = nil
                lastError = settingsStore.language.t(
                    "Unable to activate macOS sleep assertion (IOReturn \(status)).",
                    id: "Gagal mengaktifkan penjagaan tidur macOS (IOReturn \(status))."
                )
                return
            }
        }
    }

    private func releaseSleepAssertion() {
        guard !activeAssertions.isEmpty else { return }
        for id in activeAssertions.values {
            IOPMAssertionRelease(id)
        }
        activeAssertions.removeAll()
    }

    private func syncCountdownTimer() {
        let needsTicker = state.isActive && !state.isPausedForLock && state.remainingSeconds != nil
        if !needsTicker {
            countdownTimer?.invalidate()
            countdownTimer = nil
            lastTickDate = nil
            return
        }

        guard countdownTimer == nil else { return }
        lastTickDate = Date()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            // Timer fires on the main run loop: no hop, no Task per tick.
            MainActor.assumeIsolated {
                self?.handleCountdownTick()
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        countdownTimer = timer
    }

    private func handleCountdownTick() {
        let now = Date()
        let elapsed = lastTickDate.map { max(0, now.timeIntervalSince($0)) } ?? 1.0
        lastTickDate = now
        state.tick(elapsed: elapsed)
        syncAll()
    }

    private func syncPointerNudgeTimer() {
        let config = settingsStore.keepAwake
        let shouldNudge = state.isActive && !state.isPausedForLock && config.movePointerSlightly
        let interval = max(30, config.pointerMoveIntervalSeconds)

        if !shouldNudge {
            pointerNudgeTimer?.invalidate()
            pointerNudgeTimer = nil
            activePointerInterval = nil
            return
        }

        if pointerNudgeTimer != nil && activePointerInterval == interval {
            return
        }

        pointerNudgeTimer?.invalidate()
        activePointerInterval = interval
        let timer = Timer(timeInterval: TimeInterval(interval), repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.performSubtlePointerNudge()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pointerNudgeTimer = timer
    }

    private func performSubtlePointerNudge() {
        guard state.isActive && !state.isPausedForLock && settingsStore.keepAwake.movePointerSlightly else {
            return
        }
        guard let location = CGEvent(source: nil)?.location else { return }
        let nudged = CGPoint(x: location.x + 1, y: location.y)
        if let moveOut = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: nudged,
            mouseButton: .left
        ) {
            moveOut.post(tap: .cghidEventTap)
        }
        if let moveBack = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: location,
            mouseButton: .left
        ) {
            moveBack.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Observers & Hardware Sensors

    private func registerObservers() {
        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.environment.hasExternalDisplay = Self.detectExternalDisplay()
                self.handleEnvironmentChanged()
            }
        }
        defaultCenterObservers.append(screenObserver)

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let appNotifications: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        for name in appNotifications {
            let token = workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.environment.runningAppBundleIDs = Self.readRunningAppBundleIDs()
                    self.handleEnvironmentChanged()
                }
            }
            workspaceObservers.append(token)
        }

        let wakeToken = workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.environment = self.captureEnvironment(isScreenLocked: self.environment.isScreenLocked)
                self.handleEnvironmentChanged()
            }
        }
        workspaceObservers.append(wakeToken)

        let distributedCenter = DistributedNotificationCenter.default()
        let lockToken = distributedCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsLocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleScreenLockChanged(locked: true)
            }
        }
        let unlockToken = distributedCenter.addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleScreenLockChanged(locked: false)
            }
        }
        distributedObservers.append(contentsOf: [lockToken, unlockToken])
    }

    private func startPowerSourceObservation() {
        guard powerSourceRunLoopSource == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource(
            Self.powerSourceChangedCallback,
            context
        )?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = source
    }

    private func stopPowerSourceObservation() {
        guard let source = powerSourceRunLoopSource else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        powerSourceRunLoopSource = nil
    }

    /// Battery percentage is the only environment value that may change without
    /// a run-loop notification, so it is polled only while Keep Awake is active
    /// (fast while a low-battery cutoff is armed). Plug/unplug and capacity
    /// events always arrive via `powerSourceRunLoopSource`, and UI opens call
    /// `refreshEnvironment()`.
    private func syncPowerPollTimer() {
        guard state.isActive else {
            powerPollTimer?.invalidate()
            powerPollTimer = nil
            powerPollInterval = 0
            return
        }
        let needsFastBatteryWatch = settingsStore.keepAwake.lowBatteryCutoffPercent != nil
        let desiredInterval: TimeInterval = needsFastBatteryWatch ? 15 : 60
        if powerPollTimer != nil, powerPollInterval == desiredInterval { return }

        powerPollTimer?.invalidate()
        powerPollInterval = desiredInterval
        let timer = Timer(timeInterval: desiredInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshPowerState()
            }
        }
        timer.tolerance = desiredInterval / 5
        RunLoop.main.add(timer, forMode: .common)
        powerPollTimer = timer
    }

    private func refreshPowerState() {
        let power = Self.readPowerState()
        let changed = environment.isOnACPower != power.isOnACPower
            || environment.batteryPercent != power.batteryPercent
        environment.isOnACPower = power.isOnACPower
        environment.batteryPercent = power.batteryPercent
        if changed {
            handleEnvironmentChanged()
        }
    }

    private func captureEnvironment(isScreenLocked: Bool) -> KeepAwakeEnvironment {
        let power = Self.readPowerState()
        return KeepAwakeEnvironment(
            hasExternalDisplay: Self.detectExternalDisplay(),
            isOnACPower: power.isOnACPower,
            batteryPercent: power.batteryPercent,
            runningAppBundleIDs: Self.readRunningAppBundleIDs(),
            isScreenLocked: isScreenLocked
        )
    }

    private static func detectExternalDisplay() -> Bool {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        return NSScreen.screens.contains { screen in
            guard let number = screen.deviceDescription[key] as? NSNumber else { return false }
            let displayID = CGDirectDisplayID(number.uint32Value)
            return CGDisplayIsBuiltin(displayID) == 0
        }
    }

    private static func readRunningAppBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    nonisolated private static func readPowerState() -> (isOnACPower: Bool, batteryPercent: Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return (isOnACPower: true, batteryPercent: nil)
        }

        let providingAC = (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == (kIOPMACPowerKey as String)
        var isOnAC = providingAC
        var batteryPercent: Int? = nil
        var foundBattery = false

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            guard type == (kIOPSInternalBatteryType as String) else { continue }
            foundBattery = true

            if let powerState = desc[kIOPSPowerSourceStateKey as String] as? String,
               powerState == (kIOPMACPowerKey as String) {
                isOnAC = true
            }

            if let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
               let maximum = desc[kIOPSMaxCapacityKey as String] as? Int,
               maximum > 0 {
                let pct = Int((Double(current) / Double(maximum) * 100.0).rounded())
                batteryPercent = min(100, max(0, pct))
            }
        }

        if !foundBattery {
            return (isOnACPower: true, batteryPercent: nil)
        }
        return (isOnACPower: isOnAC, batteryPercent: batteryPercent)
    }

    // MARK: - Closed-Lid pmset Integration

    private enum AdminScriptResult: Sendable {
        case success
        case cancelled
        case failure(String)
    }

    nonisolated private static func readSystemSleepDisabled() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return false }
            for line in output.components(separatedBy: .newlines) {
                let parts = line.trimmingCharacters(in: .whitespaces).split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, parts[0] == "SleepDisabled", parts[1] == "1" {
                    return true
                }
            }
        } catch {
            return false
        }
        return false
    }

    nonisolated private static func runAdminPmset(disableSleep: Bool, language: AppLanguage) -> AdminScriptResult {
        let flag = disableSleep ? "1" : "0"
        let source = "do shell script \"/usr/bin/pmset -a disablesleep \(flag)\" with administrator privileges"
        guard let script = NSAppleScript(source: source) else {
            return .failure(
                language.t(
                    "Failed to prepare closed-lid authorization script.",
                    id: "Gagal menyiapkan otorisasi mode layar tertutup."
                )
            )
        }
        var errorDict: NSDictionary?
        _ = script.executeAndReturnError(&errorDict)
        if let errorDict {
            if let code = errorDict[NSAppleScript.errorNumber] as? Int, code == -128 {
                return .cancelled
            }
            let message = (errorDict[NSAppleScript.errorMessage] as? String)
                ?? language.t(
                    "Failed to update closed-lid sleep mode.",
                    id: "Gagal mengubah mode tidur saat laptop ditutup."
                )
            return .failure(message)
        }
        return .success
    }
}
