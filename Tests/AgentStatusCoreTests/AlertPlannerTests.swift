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

    /// Always active, fixed interval, no backoff: isolates transition logic from the schedule.
    func planner(interval: Double = 5, backoff: Backoff? = nil, days: [String: String]? = nil) -> AlertPlanner {
        let allDay = Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0.rawValue, "00:00-24:00") })
        return AlertPlanner(schedule: ReminderSchedule(intervalMinutes: interval, backoff: backoff, days: days ?? allDay),
                            calendar: calendar)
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
        let schedule = ReminderSchedule(intervalMinutes: 10, backoff: Backoff(afterMinutes: 60, factor: 2, maxMinutes: 60),
                                        days: ["wed": "07:00-22:00"])
        let since = at(8)
        func minutes(_ now: Date) -> Double? { schedule.reminderInterval(waitingSince: since, now: now, calendar: calendar).map { $0 / 60 } }
        XCTAssertEqual(minutes(at(8, 30)), 10)
        XCTAssertEqual(minutes(at(9, 30)), 20)
        XCTAssertEqual(minutes(at(10, 30)), 40)
        XCTAssertEqual(minutes(at(14)), 60, "capped at maxMinutes")
    }

    func test_backoff_restartsWithEachDaysWindow() {
        let schedule = ReminderSchedule(intervalMinutes: 10, backoff: Backoff(), days: ["wed": "07:00-22:00", "thu": "07:00-22:00"])
        let waitingSinceYesterday = at(8)
        let nextMorning = at(7, 30, dayOffset: 1)
        XCTAssertEqual(schedule.reminderInterval(waitingSince: waitingSinceYesterday, now: nextMorning, calendar: calendar), 600)
    }

    // MARK: quiet hours

    func test_nothingRingsAtNight_thenOneMorningDigestOfWhatStillWaits() {
        var p = AlertPlanner(schedule: ReminderSchedule(intervalMinutes: 10, days: ["wed": "07:00-22:00", "thu": "07:00-22:00"]),
                             calendar: calendar)
        _ = p.plan([session("a", .running), session("b", .running), session("c", .running)], now: at(21))
        // Night: a starts waiting, b fails, c starts waiting and is answered before morning.
        XCTAssertTrue(p.plan([session("a", .needsInput), session("b", .error), session("c", .needsInput)], now: at(23)).isEmpty)
        XCTAssertTrue(p.plan([session("a", .needsInput), session("b", .error), session("c", .running)], now: at(3, dayOffset: 1)).isEmpty)
        // Morning.
        let morning = p.plan([session("a", .needsInput), session("b", .error), session("c", .done)], now: at(7, 1, dayOffset: 1))
        XCTAssertEqual(morning.morningDigest.map(\.id), ["a", "b"])
        XCTAssertTrue(morning.changes.isEmpty)
        // The digest counts as the announcement: the next reminder comes one interval later.
        XCTAssertTrue(p.plan([session("a", .needsInput), session("b", .error), session("c", .done)], now: at(7, 5, dayOffset: 1)).isEmpty)
        XCTAssertEqual(p.plan([session("a", .needsInput), session("b", .error), session("c", .done)], now: at(7, 11, dayOffset: 1))
            .changes.map(\.isReminder), [true])
    }

    func test_offDay_isQuietAllDay_andTyposFallBackToDefaultWindow() {
        let schedule = ReminderSchedule(days: ["wed": "off", "thu": "7-22"])
        XCTAssertTrue(schedule.isQuiet(at: at(12), calendar: calendar))
        XCTAssertFalse(schedule.isQuiet(at: at(12, dayOffset: 1), calendar: calendar), "unreadable window -> default 07:00-22:00")
        XCTAssertTrue(schedule.isQuiet(at: at(23, dayOffset: 1), calendar: calendar))
    }

    func test_windowParsing() {
        XCTAssertEqual(DayWindow("08:30-17:00")?.text, "08:30-17:00")
        XCTAssertNotNil(DayWindow("00:00-24:00"))
        XCTAssertNil(DayWindow("22:00-07:00"), "over midnight is not supported")
        XCTAssertNil(DayWindow("off"))
        XCTAssertNil(ClockTime("25:00"))
    }

    func test_weekdayMapping() {
        XCTAssertEqual(Weekday(calendarWeekday: 1), .sun)
        XCTAssertEqual(Weekday(calendarWeekday: 2), .mon)
        XCTAssertEqual(Weekday(calendarWeekday: calendar.component(.weekday, from: at(12))), .wed)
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
}
