import XCTest
@testable import AgentStatusCore

final class AlertPlannerTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Wednesday 2026-12-09 at the given UTC time.
    func at(_ hour: Int, _ minute: Int = 0, dayOffset: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 9 + dayOffset, hour: hour, minute: minute))!
    }

    func session(_ id: String, _ status: SessionStatus, updatedAt: Date? = nil) -> AgentSession {
        AgentSession(id: id, name: id, project: "p", cwd: nil, accounts: ["k"], kind: .background,
                     status: status, summary: "", updatedAt: updatedAt ?? at(12), subagents: [])
    }

    /// Fixed interval, no backoff, author treated as present unless a test says otherwise.
    func planner(interval: Double = 5, backoff: Backoff? = nil, whenAway: AwayMode = .notify) -> AlertPlanner {
        AlertPlanner(schedule: ReminderSchedule(intervalMinutes: interval, backoff: backoff, awayAfterMinutes: 30, whenAway: whenAway))
    }

    // MARK: transitions

    func test_firstRefresh_onlyRecordsState() {
        var p = planner()
        XCTAssertTrue(p.plan([session("a", .needsInput), session("b", .error)], now: at(12)).isEmpty)
    }

    func test_runningToNeedsInput_andToDone_areAnnounced_butStartingToRunIsNot() {
        var p = planner()
        _ = p.plan([session("a", .running), session("b", .running), session("c", .done)], now: at(12))
        let plan = p.plan([session("a", .needsInput), session("b", .done), session("c", .running)], now: at(12))
        XCTAssertEqual(plan.changes.map { "\($0.session.id):\($0.to)" }, ["a:needsInput", "b:done"])
    }

    func test_newSessionAlreadyDone_isNotAnnounced_butNewWaitingOneIs() {
        var p = planner()
        _ = p.plan([], now: at(12))
        let plan = p.plan([session("old", .done), session("new", .needsInput)], now: at(12))
        XCTAssertEqual(plan.changes.map(\.session.id), ["new"])
    }

    // MARK: reminders

    func test_waitingSession_isRemindedAfterInterval_onlyOncePerInterval() {
        var p = planner(interval: 10)
        _ = p.plan([session("a", .running)], now: at(12))
        _ = p.plan([session("a", .needsInput)], now: at(12))
        XCTAssertTrue(p.plan([session("a", .needsInput)], now: at(12, 9)).isEmpty)
        XCTAssertEqual(p.plan([session("a", .needsInput)], now: at(12, 10)).changes.map(\.isReminder), [true])
        XCTAssertTrue(p.plan([session("a", .needsInput)], now: at(12, 15)).isEmpty)
    }

    func test_noReminders_whenIntervalIsZero() {
        var p = planner(interval: 0)
        _ = p.plan([session("a", .running)], now: at(12))
        _ = p.plan([session("a", .needsInput)], now: at(12))
        XCTAssertTrue(p.plan([session("a", .needsInput)], now: at(18)).isEmpty)
    }

    func test_backoff_doublesIntervalEveryHour_upToMax() {
        let schedule = ReminderSchedule(intervalMinutes: 10, backoff: Backoff(afterMinutes: 60, factor: 2, maxMinutes: 60))
        func minutes(_ now: Date) -> Double? { schedule.reminderInterval(waitingSince: at(8), countFrom: nil, now: now).map { $0 / 60 } }
        XCTAssertEqual(minutes(at(8, 30)), 10)
        XCTAssertEqual(minutes(at(9, 30)), 20)
        XCTAssertEqual(minutes(at(10, 30)), 40)
        XCTAssertEqual(minutes(at(14)), 60, "capped at maxMinutes")
    }

    func test_backoff_restartsWhenAuthorComesBack() {
        let schedule = ReminderSchedule(intervalMinutes: 10, backoff: Backoff())
        XCTAssertEqual(schedule.reminderInterval(waitingSince: at(8), countFrom: at(14), now: at(14, 30)), 600)
    }

    // MARK: presence

    func test_away_withNotify_keepsReminding() {
        var p = planner(interval: 10, whenAway: .notify)
        let away = Presence(lastActivity: at(9))
        _ = p.plan([session("a", .running)], presence: away, now: at(12))
        XCTAssertEqual(p.plan([session("a", .needsInput)], presence: away, now: at(12)).changes.count, 1)
        XCTAssertEqual(p.plan([session("a", .needsInput)], presence: away, now: at(12, 10)).changes.map(\.isReminder), [true])
    }

    func test_away_withQuiet_ringsNothing_thenOneDigestOnReturn() {
        var p = planner(interval: 10, whenAway: .quiet)
        let here = Presence(lastActivity: at(21))
        _ = p.plan([session("a", .running), session("b", .running), session("c", .running)], presence: here, now: at(21))
        // Gone to bed (or to a shift): a starts waiting, b fails, c waits and is answered from the phone later.
        let gone = Presence(lastActivity: at(21))
        XCTAssertTrue(p.plan([session("a", .needsInput), session("b", .error), session("c", .needsInput)], presence: gone, now: at(23)).isEmpty)
        XCTAssertTrue(p.plan([session("a", .needsInput), session("b", .error), session("c", .done)], presence: gone, now: at(14, dayOffset: 1)).isEmpty)
        // Back at the Mac.
        let back = Presence(lastActivity: at(14, 5, dayOffset: 1))
        let plan = p.plan([session("a", .needsInput), session("b", .error), session("c", .done)], presence: back, now: at(14, 6, dayOffset: 1))
        XCTAssertEqual(plan.digest.map(\.id), ["a", "b"])
        XCTAssertTrue(plan.changes.isEmpty)
        // The digest counts as the announcement: the next reminder comes one interval later.
        XCTAssertTrue(p.plan([session("a", .needsInput), session("b", .error)], presence: back, now: at(14, 10, dayOffset: 1)).isEmpty)
        XCTAssertEqual(p.plan([session("a", .needsInput), session("b", .error)], presence: back, now: at(14, 16, dayOffset: 1))
            .changes.map(\.isReminder), [true])
    }

    func test_promptFromPhone_countsAsBeingBack() {
        var p = planner(interval: 10, whenAway: .quiet)
        _ = p.plan([session("a", .running)], presence: Presence(lastActivity: at(8)), now: at(8))
        XCTAssertTrue(p.plan([session("a", .needsInput)], presence: Presence(lastActivity: at(8)), now: at(12)).isEmpty)
        // The author writes to Claude from the phone: lastActivity is that prompt.
        XCTAssertEqual(p.plan([session("a", .needsInput)], presence: Presence(lastActivity: at(12, 1)), now: at(12, 2)).digest.map(\.id), ["a"])
    }

    func test_muteForHours_silencesEvenWhenPresent_thenDigest() {
        var p = planner(interval: 10)
        let here = Presence(lastActivity: at(12), mutedUntil: at(13))
        _ = p.plan([session("a", .running)], presence: here, now: at(12))
        XCTAssertTrue(p.plan([session("a", .needsInput)], presence: Presence(lastActivity: at(12, 30), mutedUntil: at(13)), now: at(12, 30)).isEmpty)
        let after = p.plan([session("a", .needsInput)], presence: Presence(lastActivity: at(13), mutedUntil: at(13)), now: at(13))
        XCTAssertEqual(after.digest.map(\.id), ["a"])
    }

    func test_muteUntilReturn_endsWithFirstActivityAfterMuting() {
        let muted = Presence(lastActivity: at(22), mutedUntilReturnSince: at(22))
        XCTAssertTrue(muted.isMuted(now: at(23)))
        XCTAssertFalse(Presence(lastActivity: at(9, dayOffset: 1), mutedUntilReturnSince: at(22)).isMuted(now: at(9, dayOffset: 1)))
    }

    func test_noActivityKnown_meansAway() {
        XCTAssertTrue(Presence().isAway(now: at(12), after: 30))
        XCTAssertFalse(Presence(lastActivity: at(11, 45)).isAway(now: at(12), after: 30))
    }

    // MARK: menu bar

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
        let t0 = at(12)
        func aged(_ status: SessionStatus, hours: Double) -> AgentSession {
            session("x", status, updatedAt: t0.addingTimeInterval(-hours * 3600))
        }
        let six = 6.0 * 3600
        XCTAssertEqual(BoardLane.of(aged(.done, hours: 2), now: t0, dormantAfter: six), .done)
        XCTAssertEqual(BoardLane.of(aged(.done, hours: 7), now: t0, dormantAfter: six), .dormant)
        XCTAssertEqual(BoardLane.of(aged(.needsInput, hours: 48), now: t0, dormantAfter: six), .needsInput)
        XCTAssertEqual(BoardLane.of(aged(.running, hours: 48), now: t0, dormantAfter: six), .running)
    }

    // MARK: moved by hand

    func test_manualPlacement_putsAnySessionToSleep_untilItShowsNewActivity() {
        let t0 = at(12), six = 6.0 * 3600
        let waiting = session("w", .needsInput, updatedAt: t0.addingTimeInterval(-600))
        let slept = ManualPlacement(lane: .dormant, at: t0)
        XCTAssertEqual(BoardLane.of(waiting, now: t0, dormantAfter: six, placement: slept), .dormant)

        let resumed = session("w", .running, updatedAt: t0.addingTimeInterval(60))
        XCTAssertEqual(BoardLane.of(resumed, now: t0.addingTimeInterval(60), dormantAfter: six, placement: slept), .running,
                       "new activity after the move wins over the hand-made placement")
    }

    func test_wakingAnAutoDormantSession_keepsItInDone() {
        let t0 = at(12), six = 6.0 * 3600
        let old = session("d", .done, updatedAt: t0.addingTimeInterval(-7 * 3600))
        XCTAssertEqual(BoardLane.of(old, now: t0, dormantAfter: six), .dormant)
        let woken = ManualPlacement.waking(old, now: t0, dormantAfter: six)
        XCTAssertEqual(woken, ManualPlacement(lane: .done, at: t0))
        XCTAssertEqual(BoardLane.of(old, now: t0.addingTimeInterval(3600), dormantAfter: six, placement: woken), .done)
    }

    func test_wakingAHandSleptSession_justDropsThePlacement() {
        let t0 = at(12), six = 6.0 * 3600
        let waiting = session("w", .needsInput, updatedAt: t0.addingTimeInterval(-600))
        XCTAssertNil(ManualPlacement.waking(waiting, now: t0, dormantAfter: six), "it goes back to its own column")
    }

    func test_onlyMovesToAndFromDormantAreAllowed() {
        let waiting = session("w", .needsInput), done = session("d", .done)
        XCTAssertTrue(BoardLane.canMove(waiting, from: .needsInput, to: .dormant))
        XCTAssertTrue(BoardLane.canMove(session("e", .error), from: .error, to: .dormant))
        XCTAssertTrue(BoardLane.canMove(done, from: .dormant, to: .done))
        XCTAssertFalse(BoardLane.canMove(done, from: .dormant, to: .error), "a card wakes up only in its own column")
        XCTAssertFalse(BoardLane.canMove(session("r", .running), from: .running, to: .dormant), "a working agent is not asleep")
        XCTAssertFalse(BoardLane.canMove(done, from: .done, to: .error), "other columns show real state")
        XCTAssertFalse(BoardLane.canMove(done, from: .dormant, to: .dormant))
    }

    func test_placement_isStale_onceTheSessionMovesOn() {
        let t0 = at(12)
        let p = ManualPlacement(lane: .dormant, at: t0)
        XCTAssertFalse(p.isStale(for: session("x", .done, updatedAt: t0)))
        XCTAssertTrue(p.isStale(for: session("x", .running, updatedAt: t0.addingTimeInterval(1))))
    }
}
