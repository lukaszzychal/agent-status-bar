import XCTest
@testable import AgentStatusCore

final class AlertPlannerTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func session(_ id: String, _ status: SessionStatus) -> AgentSession {
        AgentSession(id: id, name: id, project: "p", cwd: nil, accounts: ["k"], kind: .background,
                     status: status, summary: "", updatedAt: t0, subagents: [])
    }

    func test_firstRefresh_onlyRecordsState() {
        var planner = AlertPlanner()
        XCTAssertTrue(planner.changes(in: [session("a", .needsInput), session("b", .error)], now: t0).isEmpty)
    }

    func test_runningToNeedsInput_andToDone_areAnnounced_butStartingToRunIsNot() {
        var planner = AlertPlanner()
        _ = planner.changes(in: [session("a", .running), session("b", .running), session("c", .done)], now: t0)
        let changes = planner.changes(in: [session("a", .needsInput), session("b", .done), session("c", .running)], now: t0)
        XCTAssertEqual(changes.map { "\($0.session.id):\($0.to)" }, ["a:needsInput", "b:done"])
    }

    func test_newSessionAlreadyDone_isNotAnnounced_butNewWaitingOneIs() {
        var planner = AlertPlanner()
        _ = planner.changes(in: [], now: t0)
        let changes = planner.changes(in: [session("old", .done), session("new", .needsInput)], now: t0)
        XCTAssertEqual(changes.map(\.session.id), ["new"])
    }

    func test_waitingSession_isRemindedAfterInterval_onlyOncePerInterval() {
        var planner = AlertPlanner(reminderInterval: 300)
        _ = planner.changes(in: [session("a", .running)], now: t0)
        _ = planner.changes(in: [session("a", .needsInput)], now: t0)
        XCTAssertTrue(planner.changes(in: [session("a", .needsInput)], now: t0.addingTimeInterval(299)).isEmpty)
        let reminder = planner.changes(in: [session("a", .needsInput)], now: t0.addingTimeInterval(300))
        XCTAssertEqual(reminder.map(\.isReminder), [true])
        XCTAssertTrue(planner.changes(in: [session("a", .needsInput)], now: t0.addingTimeInterval(400)).isEmpty)
    }

    func test_noReminders_whenDisabled() {
        var planner = AlertPlanner(reminderInterval: nil)
        _ = planner.changes(in: [session("a", .running)], now: t0)
        _ = planner.changes(in: [session("a", .needsInput)], now: t0)
        XCTAssertTrue(planner.changes(in: [session("a", .needsInput)], now: t0.addingTimeInterval(9999)).isEmpty)
    }

    func test_menuBarSummary_picksMostUrgent_andCountsAttention() {
        let summary = MenuBarSummary([session("a", .running), session("b", .error), session("c", .done), session("d", .needsInput)])
        XCTAssertEqual(summary.status, .needsInput)
        XCTAssertEqual(summary.attentionCount, 2)
        XCTAssertEqual(summary.runningCount, 1)
        XCTAssertEqual(summary.waitingCount, 1)
        XCTAssertEqual(summary.errorCount, 1)
        XCTAssertNil(MenuBarSummary([]).status)
    }

    func test_boardLane_movesOldDoneSessionsToDormant_butNeverWaitingOnes() {
        func aged(_ status: SessionStatus, hours: Double) -> AgentSession {
            AgentSession(id: "x", name: "x", project: "p", cwd: nil, accounts: [], kind: .background, status: status,
                         summary: "", updatedAt: t0.addingTimeInterval(-hours * 3600), subagents: [])
        }
        let six = 6.0 * 3600
        XCTAssertEqual(BoardLane.of(aged(.done, hours: 2), now: t0, dormantAfter: six), .done)
        XCTAssertEqual(BoardLane.of(aged(.done, hours: 7), now: t0, dormantAfter: six), .dormant)
        XCTAssertEqual(BoardLane.of(aged(.needsInput, hours: 48), now: t0, dormantAfter: six), .needsInput)
        XCTAssertEqual(BoardLane.of(aged(.running, hours: 48), now: t0, dormantAfter: six), .running)
    }
}
