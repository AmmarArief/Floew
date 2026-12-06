import Combine
import Foundation
import FloewCore

/// Observable state contract shared between the Keep Awake engine (`KeepAwakeController`)
/// and Floew's interactive Popover + Settings UI views.
@MainActor
protocol KeepAwakeManaging: ObservableObject {
    var isActive: Bool { get }
    var isPausedForLock: Bool { get }
    var isClosedLidActive: Bool { get }
    var activeDuration: KeepAwakeDuration? { get }
    var activationReason: KeepAwakeActivationReason? { get }
    var remainingSeconds: TimeInterval? { get }
    var totalSeconds: TimeInterval? { get }
    var environment: KeepAwakeEnvironment { get }
    var lastError: String? { get }

    func start(duration: KeepAwakeDuration)
    func toggleDefault()
    func extend(byMinutes minutes: Int)
    func stop()
    func setClosedLidEnabled(_ enabled: Bool)
    func clearError()
}

extension KeepAwakeManaging {
    /// Progress fraction (`0.0...1.0`) remaining for timed sessions; `1.0` for indefinite.
    var remainingFraction: Double {
        guard isActive else { return 0 }
        guard let rem = remainingSeconds, let total = totalSeconds, total > 0 else {
            return 1.0
        }
        return min(max(rem / total, 0), 1)
    }

    /// Compact countdown text for menu bar or circular dial center (`1h 24m`, `14:05`, `∞`).
    var formattedRemaining: String {
        guard isActive else { return "Off" }
        guard let rem = remainingSeconds else { return "∞" }
        let clamped = max(0, Int(ceil(rem)))
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    /// Compact menu bar badge text (`1h 24m`, `14m`, `∞`).
    var menuBarBadgeText: String? {
        guard isActive && !isPausedForLock else { return nil }
        guard let rem = remainingSeconds else { return "∞" }
        let clamped = max(1, Int(ceil(rem)))
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        if h > 0 {
            return m > 0 ? "\(h)h \(m)m" : "\(h)h"
        }
        if m > 0 {
            return "\(m)m"
        }
        return "\(clamped)s"
    }
}
