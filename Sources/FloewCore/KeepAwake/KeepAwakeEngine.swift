import Foundation

/// Pure calculation helpers for Keep Awake scheduling and automation rules.
public enum KeepAwakeEngine: Sendable {
    /// Computes positive seconds until the next local `hour:minute` occurrence.
    /// Rolls forward to the next day when today's target is at or before `now`.
    public static func secondsUntil(
        hour: Int,
        minute: Int,
        from now: Date = Date(),
        calendar: Calendar = .current
    ) -> TimeInterval {
        let clampedHour = min(max(hour, 0), 23)
        let clampedMinute = min(max(minute, 0), 59)

        var comps = calendar.dateComponents([.year, .month, .day], from: now)
        comps.hour = clampedHour
        comps.minute = clampedMinute
        comps.second = 0

        if let todayTarget = calendar.date(from: comps), todayTarget > now {
            return todayTarget.timeIntervalSince(now)
        }

        if let todayTarget = calendar.date(from: comps),
           let tomorrowTarget = calendar.date(byAdding: .day, value: 1, to: todayTarget),
           tomorrowTarget > now {
            return tomorrowTarget.timeIntervalSince(now)
        }

        return 60
    }

    /// Resolves total duration in seconds for timed sessions; returns `nil` for `.indefinite`.
    public static func resolveTotalSeconds(
        for duration: KeepAwakeDuration,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TimeInterval? {
        switch duration {
        case .minutes(let minutes):
            return TimeInterval(max(1, minutes) * 60)
        case .indefinite:
            return nil
        case .until(let hour, let minute):
            return secondsUntil(hour: hour, minute: minute, from: now, calendar: calendar)
        }
    }

    /// Evaluates enabled automation triggers in deterministic priority order:
    /// external display -> AC power -> configured running app.
    public static func automationReason(
        config: KeepAwakeConfig,
        environment: KeepAwakeEnvironment
    ) -> KeepAwakeActivationReason? {
        if config.triggerOnExternalDisplay && environment.hasExternalDisplay {
            return .externalDisplay
        }
        if config.triggerOnACPower && environment.isOnACPower {
            return .acPower
        }
        for bundleID in config.triggerAppBundleIDs where !bundleID.isEmpty {
            if environment.runningAppBundleIDs.contains(bundleID) {
                return .runningApp(bundleID)
            }
        }
        return nil
    }

    /// Returns `true` only when running on battery power with a configured cutoff
    /// and a known battery level at or below that threshold.
    public static func shouldStopForLowBattery(
        config: KeepAwakeConfig,
        environment: KeepAwakeEnvironment
    ) -> Bool {
        guard !environment.isOnACPower,
              let threshold = config.lowBatteryCutoffPercent,
              let batteryPercent = environment.batteryPercent else {
            return false
        }
        return batteryPercent <= threshold
    }

    /// Resolves the set of macOS power assertions Keep Awake must hold.
    ///
    /// When active with `allowDisplaySleep == false`, holds BOTH
    /// `.preventSystemSleep` and `.preventDisplaySleep` (matching `caffeinate -di`)
    /// so the system stays awake even if the display dims or locks.
    public static func requiredAssertions(
        isActive: Bool,
        isPausedForLock: Bool,
        allowDisplaySleep: Bool
    ) -> Set<KeepAwakeAssertionKind> {
        guard isActive, !isPausedForLock else { return [] }
        return allowDisplaySleep
            ? [.preventSystemSleep]
            : [.preventSystemSleep, .preventDisplaySleep]
    }
}

/// Logical macOS IOKit power assertions managed by `KeepAwakeController`.
public enum KeepAwakeAssertionKind: Hashable, Sendable {
    case preventSystemSleep
    case preventDisplaySleep
}

/// Pure, testable state machine for Keep Awake sessions and automation reconciliation.
public struct KeepAwakeSessionState: Equatable, Sendable {
    public private(set) var isActive: Bool = false
    public private(set) var isPausedForLock: Bool = false
    public private(set) var activeDuration: KeepAwakeDuration? = nil
    public private(set) var activationReason: KeepAwakeActivationReason? = nil
    public private(set) var remainingSeconds: TimeInterval? = nil
    public private(set) var totalSeconds: TimeInterval? = nil

    private var lastObservedAutomationReason: KeepAwakeActivationReason? = nil
    private var suppressedAutomationReason: KeepAwakeActivationReason? = nil

    public init() {}

    /// Starts or replaces the current session with a user-initiated manual session.
    public mutating func startManual(
        duration: KeepAwakeDuration,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        let resolved = KeepAwakeEngine.resolveTotalSeconds(for: duration, now: now, calendar: calendar)
        isActive = true
        isPausedForLock = false
        activeDuration = duration
        activationReason = .manual
        totalSeconds = resolved
        remainingSeconds = resolved
        suppressedAutomationReason = nil
    }

    /// Adds minutes to both remaining and total duration for an active timed session,
    /// keeping `activeDuration` aligned with the extended target.
    /// No-op when inactive, indefinite, or non-positive.
    public mutating func extend(byMinutes minutes: Int) {
        guard isActive,
              minutes > 0,
              let currentRemaining = remainingSeconds,
              let currentTotal = totalSeconds else {
            return
        }
        let delta = TimeInterval(minutes * 60)
        remainingSeconds = currentRemaining + delta
        totalSeconds = currentTotal + delta

        switch activeDuration {
        case .minutes(let existing):
            activeDuration = .minutes(existing + minutes)
        case .until(let hour, let minute):
            let totalMinutes = (hour * 60 + minute + minutes) % (24 * 60)
            activeDuration = .until(hour: totalMinutes / 60, minute: totalMinutes % 60)
        case .indefinite, .none:
            break
        }
    }

    /// Advances the countdown by `elapsed` seconds when active and not paused for lock.
    /// Automatically stops the session when remaining time reaches zero.
    public mutating func tick(elapsed: TimeInterval) {
        guard isActive,
              !isPausedForLock,
              elapsed > 0,
              let currentRemaining = remainingSeconds else {
            return
        }
        let next = currentRemaining - elapsed
        if next <= 0 {
            clearSession()
        } else {
            remainingSeconds = next
        }
    }

    /// Updates lock-pause state. Pausing preserves the exact remaining countdown until unlocked.
    public mutating func setScreenLocked(_ locked: Bool, pauseWhenLocked: Bool) {
        guard isActive else {
            isPausedForLock = false
            return
        }
        isPausedForLock = locked && pauseWhenLocked
    }

    /// Reconciles live hardware/app environment against Keep Awake rules:
    /// - Stops any session and blocks auto-start when low-battery cutoff is reached.
    /// - Auto-starts an indefinite automation session when a rule matches (unless manually stopped for that match).
    /// - Auto-stops automation sessions when all rules clear, while keeping manual sessions running.
    public mutating func reconcileEnvironment(
        config: KeepAwakeConfig,
        environment: KeepAwakeEnvironment,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        _ = (now, calendar)
        let matched = KeepAwakeEngine.automationReason(config: config, environment: environment)
        lastObservedAutomationReason = matched
        if matched == nil {
            suppressedAutomationReason = nil
        }

        if KeepAwakeEngine.shouldStopForLowBattery(config: config, environment: environment) {
            clearSession()
            return
        }

        if isActive {
            if activationReason == .manual {
                return
            }
            if let matched {
                activationReason = matched
            } else {
                clearSession()
            }
        } else if let matched, matched != suppressedAutomationReason {
            isActive = true
            isPausedForLock = environment.isScreenLocked && config.pauseWhenLocked
            activeDuration = .indefinite
            activationReason = matched
            remainingSeconds = nil
            totalSeconds = nil
        }
    }

    /// Stops any active session and suppresses immediate automation re-trigger
    /// while the currently matching automation condition remains continuously true.
    public mutating func stop() {
        if let reason = activationReason, reason != .manual {
            suppressedAutomationReason = reason
        } else if let last = lastObservedAutomationReason {
            suppressedAutomationReason = last
        }
        clearSession()
    }

    private mutating func clearSession() {
        isActive = false
        isPausedForLock = false
        activeDuration = nil
        activationReason = nil
        remainingSeconds = nil
        totalSeconds = nil
    }
}
