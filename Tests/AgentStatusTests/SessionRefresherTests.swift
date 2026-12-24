import XCTest
@testable import AgentStatus

/// On a busy Mac one read can take longer than the refresh interval; the app must not fall behind.
final class SessionRefresherTests: XCTestCase {
    @MainActor
    func test_refreshesDuringARead_areSkipped_andTheNextOneAfterItRuns() async {
        // Given a read that is still running
        let source = GatedSource()
        let refresher = SessionRefresher(source: source)
        let first = expectation(description: "first reading delivered")
        refresher.refresh { _, _ in first.fulfill() }

        // When the timer fires again and again
        for _ in 0..<5 { refresher.refresh { _, _ in XCTFail("a skipped refresh delivers nothing") } }
        source.gate.signal()
        await fulfillment(of: [first], timeout: 5)

        // Then none of them queued up behind it, and a later refresh reads again
        let second = expectation(description: "second reading delivered")
        source.gate.signal()
        refresher.refresh { _, _ in second.fulfill() }
        await fulfillment(of: [second], timeout: 5)
        XCTAssertEqual(source.reads, 2)
    }
}

private let emptyReading = SessionReading(sessions: [], lastPrompt: nil, hookInstalled: false)

/// Each read waits for one signal of `gate`.
private final class GatedSource: SessionSource, @unchecked Sendable {
    let gate = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var count = 0
    var reads: Int { lock.withLock { count } }

    func read(now: Date) -> SessionReading {
        lock.withLock { count += 1 }
        _ = gate.wait(timeout: .now() + 2)
        return emptyReading
    }
}
