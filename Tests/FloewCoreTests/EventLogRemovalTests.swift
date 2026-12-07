import XCTest
@testable import FloewCore

/// Regression: `EventLog` had no way to drop its buffered entries, so turning
/// diagnostic logging off deleted the on-disk artifacts while
/// `recentEntriesSnapshot()` kept handing back the last ~200 events — the
/// exported bundle and the "clear logs" promise disagreed with each other.
final class EventLogRemovalTests: XCTestCase {
    private func entry(_ secondsSinceEpoch: TimeInterval) -> DiagnosticEntry {
        DiagnosticEntry(
            ts: Date(timeIntervalSince1970: secondsSinceEpoch),
            event: .axPermissionChanged(.init(granted: true))
        )
    }

    func testRemoveAllEmptiesTheBuffer() {
        let log = EventLog(capacity: 5)
        for i in 0..<3 { log.append(entry(Double(i))) }
        XCTAssertEqual(log.count, 3)

        log.removeAll()

        XCTAssertEqual(log.count, 0)
        XCTAssertEqual(log.snapshot(), [])
    }

    func testAppendAfterRemoveAllUsesFullCapacityAgain() {
        let log = EventLog(capacity: 3)
        for i in 0..<3 { log.append(entry(Double(i))) }
        log.removeAll()

        for i in 10..<13 { log.append(entry(Double(i))) }

        XCTAssertEqual(log.count, 3)
        XCTAssertEqual(log.snapshot().map(\.ts.timeIntervalSince1970), [10, 11, 12])
    }

    func testRemoveAllKeepsObserversRegistered() {
        let log = EventLog(capacity: 3)
        var seen: [TimeInterval] = []
        let token = log.onAppend { seen.append($0.ts.timeIntervalSince1970) }

        log.append(entry(1))
        log.removeAll()
        log.append(entry(2))

        XCTAssertEqual(seen, [1, 2], "clearing the buffer must not unregister observers")
        token.cancel()
    }
}
