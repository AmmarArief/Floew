import Foundation

/// Notification the Radar bell state machine wants the UI to fire.
public enum RadarBellEvent: Equatable, Sendable {
    /// An armed agent went from busy to sustained idle: one turn finished.
    case finished(pid: Int32, title: String)
    /// An armed agent's process disappeared before it reported idle.
    case exited(pid: Int32, title: String, isBuild: Bool)
}

/// Pure, deterministic bell state machine for Radar's Agents & Builds tab.
///
/// The bell is armed per PID on user request and stays armed across turns, so
/// it keeps notifying for future turns until the user disarms it. Busy/idle
/// hysteresis (several consecutive polls) absorbs CPU blips and short idle
/// flutters: exactly one `.finished` is emitted per turn, not one per poll.
public struct RadarBellTracker: Sendable {
    public private(set) var armedPIDs: Set<Int32> = []
    public private(set) var readyPIDs: Set<Int32> = []
    public private(set) var readyTitles: [Int32: String] = [:]

    public var armedCount: Int { armedPIDs.count }

    private var states: [Int32: BellState] = [:]

    private let busyPollsRequiredForCPU: Int
    private let idlePollsRequiredToFinish: Int

    public init(busyPollsRequiredForCPU: Int = 2, idlePollsRequiredToFinish: Int = 2) {
        self.busyPollsRequiredForCPU = max(1, busyPollsRequiredForCPU)
        self.idlePollsRequiredToFinish = max(1, idlePollsRequiredToFinish)
    }

    // MARK: - Arm state

    public func isArmed(_ pid: Int32) -> Bool {
        armedPIDs.contains(pid)
    }

    public func isReady(_ pid: Int32) -> Bool {
        readyPIDs.contains(pid)
    }

    /// Arms an idle bell or disarms an armed one. Returns `true` when armed.
    @discardableResult
    public mutating func toggle(agent: RadarAgentEntry) -> Bool {
        if isArmed(agent.pid) {
            disarm(agent.pid)
            return false
        }
        arm(agent: agent)
        return true
    }

    /// Arms `agent`; a no-op when its PID is already armed.
    public mutating func arm(agent: RadarAgentEntry) {
        guard armedPIDs.insert(agent.pid).inserted else { return }
        states[agent.pid] = BellState(
            title: agent.displayTitle,
            isBuild: agent.kind.isBuild,
            wasBusy: agent.status.isBusy,
            consecutiveBusyPolls: 0,
            consecutiveIdlePolls: 0
        )
    }

    /// Clears a ready badge while keeping the bell armed for future turns.
    public mutating func acknowledgeReady(pid: Int32) {
        readyPIDs.remove(pid)
        readyTitles[pid] = nil
    }

    /// Clears every ready badge while keeping every bell armed.
    public mutating func clearAllReady() {
        readyPIDs.removeAll()
        readyTitles.removeAll()
    }

    /// Drops all armed and ready state, e.g. when Radar shuts down.
    public mutating func clearAll() {
        armedPIDs.removeAll()
        readyPIDs.removeAll()
        readyTitles.removeAll()
        states.removeAll()
    }

    // MARK: - Polling

    /// Folds one live process poll into the machine and returns the bells that
    /// should fire. Emits `.finished` once per busy→idle turn and `.exited`
    /// once when an armed process vanishes.
    public mutating func evaluate(against liveAgents: [RadarAgentEntry]) -> [RadarBellEvent] {
        guard !armedPIDs.isEmpty else { return [] }

        var events: [RadarBellEvent] = []

        for pid in armedPIDs.sorted() {
            guard var state = states[pid] else { continue }

            guard let current = liveAgents.first(where: { $0.pid == pid }) else {
                armedPIDs.remove(pid)
                states[pid] = nil
                acknowledgeReady(pid: pid)
                events.append(.exited(pid: pid, title: state.title, isBuild: state.isBuild))
                continue
            }

            state.title = current.displayTitle

            switch current.status {
            case .working, .building:
                // Authoritative busy: a new turn started right away.
                state.wasBusy = true
                state.consecutiveIdlePolls = 0
                acknowledgeReady(pid: pid)

            case .active:
                state.consecutiveBusyPolls += 1
                state.consecutiveIdlePolls = 0
                if state.consecutiveBusyPolls >= busyPollsRequiredForCPU {
                    state.wasBusy = true
                    acknowledgeReady(pid: pid)
                }

            case .idle:
                state.consecutiveBusyPolls = 0
                if state.wasBusy {
                    state.consecutiveIdlePolls += 1
                    if state.consecutiveIdlePolls >= idlePollsRequiredToFinish {
                        state.wasBusy = false
                        state.consecutiveIdlePolls = 0
                        readyPIDs.insert(pid)
                        readyTitles[pid] = current.displayTitle
                        events.append(.finished(pid: pid, title: current.displayTitle))
                    }
                }
            }

            states[pid] = state
        }

        return events
    }

    // MARK: - Internals

    private mutating func disarm(_ pid: Int32) {
        armedPIDs.remove(pid)
        states[pid] = nil
        acknowledgeReady(pid: pid)
    }

    private struct BellState: Sendable {
        var title: String
        var isBuild: Bool
        var wasBusy: Bool
        var consecutiveBusyPolls: Int
        var consecutiveIdlePolls: Int
    }
}
