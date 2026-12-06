import Foundation

/// Selectable duration preset for a Keep Awake session.
public enum KeepAwakeDuration: Codable, Equatable, Hashable, Sendable {
    case minutes(Int)
    case indefinite
    /// Keeps awake until the next occurrence of `hour:minute` (24h local time).
    case until(hour: Int, minute: Int)

    public static let quickPresets: [KeepAwakeDuration] = [
        .minutes(15),
        .minutes(30),
        .minutes(60),
        .minutes(120),
        .minutes(240),
        .minutes(480),
        .indefinite,
    ]

    public static let defaultDurationChoices: [KeepAwakeDuration] = [
        .minutes(30),
        .minutes(60),
        .minutes(120),
        .minutes(480),
        .indefinite,
    ]

    public var totalSeconds: TimeInterval? {
        switch self {
        case .minutes(let m):
            return TimeInterval(max(1, m) * 60)
        case .indefinite:
            return nil
        case .until:
            return nil
        }
    }

    public var shortLabel: String {
        switch self {
        case .minutes(let m):
            if m >= 60 && m % 60 == 0 { return "\(m / 60)h" }
            return "\(m)m"
        case .indefinite:
            return "∞"
        case .until(let h, let m):
            return String(format: "%02d:%02d", h, m)
        }
    }

    public func displayLabel(in lang: AppLanguage) -> String {
        switch self {
        case .minutes(let m):
            if m >= 60 && m % 60 == 0 {
                let hrs = m / 60
                return lang.t(hrs == 1 ? "1 hour" : "\(hrs) hours", id: "\(hrs) jam")
            }
            return lang.t("\(m) minutes", id: "\(m) menit")
        case .indefinite:
            return lang.t("Indefinite", id: "Tanpa batas")
        case .until(let h, let m):
            let clock = String(format: "%02d:%02d", h, m)
            return lang.t("Until \(clock)", id: "Sampai \(clock)")
        }
    }
}

/// Menu bar icon glyph shown while Keep Awake is active.
public enum KeepAwakeIconStyle: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case floew
    case coffee
    case sun
    case eye
    case flame

    public var id: String { rawValue }

    public var symbolName: String? {
        switch self {
        case .floew:  return nil // Uses Floew's MenuBarIcon asset
        case .coffee: return "cup.and.saucer.fill"
        case .sun:    return "sun.max.fill"
        case .eye:    return "eye.fill"
        case .flame:  return "flame.fill"
        }
    }

    public func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .floew:  return "Floew"
        case .coffee: return lang.t("Coffee", id: "Kopi")
        case .sun:    return lang.t("Sun", id: "Matahari")
        case .eye:    return lang.t("Eye", id: "Mata")
        case .flame:  return lang.t("Flame", id: "Api")
        }
    }
}

/// Accent tint applied to the menu bar icon while Keep Awake is active.
public enum KeepAwakeIconColor: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case amber
    case cobalt
    case emerald
    case coral
    case violet

    public var id: String { rawValue }

    public var rgb: (r: Double, g: Double, b: Double) {
        switch self {
        case .amber:   return (0.98, 0.65, 0.16)
        case .cobalt:  return (0.22, 0.57, 1.00)
        case .emerald: return (0.20, 0.82, 0.52)
        case .coral:   return (0.98, 0.39, 0.36)
        case .violet:  return (0.68, 0.45, 0.98)
        }
    }

    public func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .amber:   return lang.t("Amber", id: "Oranye")
        case .cobalt:  return lang.t("Cobalt", id: "Biru")
        case .emerald: return lang.t("Emerald", id: "Hijau")
        case .coral:   return lang.t("Coral", id: "Merah")
        case .violet:  return lang.t("Violet", id: "Ungu")
        }
    }
}

/// Persisted user preferences for Floew's Keep Awake feature.
public struct KeepAwakeConfig: Codable, Equatable, Sendable {
    public var defaultDuration: KeepAwakeDuration
    public var activateOnLaunch: Bool
    public var allowDisplaySleep: Bool
    public var pauseWhenLocked: Bool
    public var triggerOnExternalDisplay: Bool
    public var triggerOnACPower: Bool
    public var triggerAppBundleIDs: [String]
    public var lowBatteryCutoffPercent: Int?
    public var rightClickMenuBarToToggle: Bool
    public var showRemainingTimeInMenuBar: Bool
    public var movePointerSlightly: Bool
    public var pointerMoveIntervalSeconds: Int
    public var activeIconStyle: KeepAwakeIconStyle
    public var activeIconColor: KeepAwakeIconColor

    public static let `default` = KeepAwakeConfig(
        defaultDuration: .indefinite,
        activateOnLaunch: false,
        allowDisplaySleep: false,
        pauseWhenLocked: false,
        triggerOnExternalDisplay: false,
        triggerOnACPower: false,
        triggerAppBundleIDs: [],
        lowBatteryCutoffPercent: nil,
        rightClickMenuBarToToggle: false,
        showRemainingTimeInMenuBar: false,
        movePointerSlightly: false,
        pointerMoveIntervalSeconds: 180,
        activeIconStyle: .floew,
        activeIconColor: .cobalt
    )

    public init(
        defaultDuration: KeepAwakeDuration = .indefinite,
        activateOnLaunch: Bool = false,
        allowDisplaySleep: Bool = false,
        pauseWhenLocked: Bool = false,
        triggerOnExternalDisplay: Bool = false,
        triggerOnACPower: Bool = false,
        triggerAppBundleIDs: [String] = [],
        lowBatteryCutoffPercent: Int? = nil,
        rightClickMenuBarToToggle: Bool = false,
        showRemainingTimeInMenuBar: Bool = false,
        movePointerSlightly: Bool = false,
        pointerMoveIntervalSeconds: Int = 180,
        activeIconStyle: KeepAwakeIconStyle = .floew,
        activeIconColor: KeepAwakeIconColor = .cobalt
    ) {
        self.defaultDuration = defaultDuration
        self.activateOnLaunch = activateOnLaunch
        self.allowDisplaySleep = allowDisplaySleep
        self.pauseWhenLocked = pauseWhenLocked
        self.triggerOnExternalDisplay = triggerOnExternalDisplay
        self.triggerOnACPower = triggerOnACPower
        self.triggerAppBundleIDs = triggerAppBundleIDs
        self.lowBatteryCutoffPercent = lowBatteryCutoffPercent
        self.rightClickMenuBarToToggle = rightClickMenuBarToToggle
        self.showRemainingTimeInMenuBar = showRemainingTimeInMenuBar
        self.movePointerSlightly = movePointerSlightly
        self.pointerMoveIntervalSeconds = max(30, pointerMoveIntervalSeconds)
        self.activeIconStyle = activeIconStyle
        self.activeIconColor = activeIconColor
    }
}

/// Explains why Keep Awake is currently running.
public enum KeepAwakeActivationReason: Equatable, Sendable {
    case manual
    case externalDisplay
    case acPower
    case runningApp(String)
}

/// Live hardware/environment snapshot used for automation evaluation and UI badges.
public struct KeepAwakeEnvironment: Equatable, Sendable {
    public var hasExternalDisplay: Bool
    public var isOnACPower: Bool
    public var batteryPercent: Int?
    public var runningAppBundleIDs: Set<String>
    public var isScreenLocked: Bool

    public static let unknown = KeepAwakeEnvironment(
        hasExternalDisplay: false,
        isOnACPower: true,
        batteryPercent: nil,
        runningAppBundleIDs: [],
        isScreenLocked: false
    )

    public init(
        hasExternalDisplay: Bool,
        isOnACPower: Bool,
        batteryPercent: Int?,
        runningAppBundleIDs: Set<String>,
        isScreenLocked: Bool
    ) {
        self.hasExternalDisplay = hasExternalDisplay
        self.isOnACPower = isOnACPower
        self.batteryPercent = batteryPercent
        self.runningAppBundleIDs = runningAppBundleIDs
        self.isScreenLocked = isScreenLocked
    }
}
