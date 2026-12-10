import XCTest
@testable import AgentStatusCore

final class UsageLimitTests: XCTestCase {
    let warsaw = TimeZone(identifier: "Europe/Warsaw")!

    /// 2026-12-10 at the given Warsaw time.
    func warsawTime(_ hour: Int, _ minute: Int = 0, day: Int = 10, month: Int = 12) -> Date {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = warsaw
        return c.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: reset time

    func test_resetTime_isTheNextHourInTheNamedZone() {
        let hit = warsawTime(17, 12)
        let message = "You've hit your 5-hour limit · resets 9pm (Europe/Warsaw)"
        XCTAssertEqual(UsageLimit.resetTime(in: message, after: hit), warsawTime(21))
    }

    func test_resetTime_withMinutes_andPastTheHourToday_rollsToTomorrow() {
        let hit = warsawTime(23, 40)
        XCTAssertEqual(UsageLimit.resetTime(in: "You've hit your limit · resets 1:30am (Europe/Warsaw)", after: hit),
                       warsawTime(1, 30, day: 11))
    }

    func test_resetTime_withADate_forWeeklyLimits() {
        let hit = warsawTime(10)
        XCTAssertEqual(UsageLimit.resetTime(in: "You've hit your weekly limit · resets Dec 12, 3pm (Europe/Warsaw)", after: hit),
                       warsawTime(15, day: 12))
    }

    func test_unreadableMessage_fallsBackToFiveHours() {
        let hit = UsageLimitHit(at: warsawTime(12), message: "Usage limit reached.")
        XCTAssertNil(UsageLimit.resetTime(in: hit.message, after: hit.at))
        XCTAssertEqual(UsageLimit.resetsAt(hit), warsawTime(17))
    }

    // MARK: sessions

    let assembler = SessionAssembler(retention: 72 * 3600, staleAfter: 30 * 60)

    func ms(_ date: Date) -> Double { date.timeIntervalSince1970 * 1000 }

    func test_limitedSession_keepsItsColumn_andIsNotCalledStale() {
        // Given a background job that stopped on the limit 45 min ago, without a process
        let hitAt = warsawTime(17, 12), now = warsawTime(17, 57)
        let iso = ISO8601DateFormatter().string(from: hitAt)
        let snap = AccountSnapshot(account: "konto2", jobs: [JobRecord(state: "working", sessionId: "s", updatedAt: iso)])
        let hit = UsageLimitHit(at: hitAt, message: "You've hit your 5-hour limit · resets 9pm (Europe/Warsaw)")
        // When
        let s = assembler.assemble([snap], usageLimits: ["s": hit], lastActivity: ["s": hitAt], now: now)[0]
        // Then it is paused, not failed
        XCTAssertEqual(s.status, .running)
        XCTAssertEqual(s.note, .usageLimit(resetsAt: warsawTime(21)))
        XCTAssertEqual(s.summary, "", "the raw limit text is replaced by the note")
        XCTAssertTrue(s.isPausedByLimit)
    }

    func test_afterTheReset_anUntouchedSessionIsDone_andWaitsToBeResumed() {
        let hitAt = warsawTime(17, 12), now = warsawTime(21, 5)
        let snap = AccountSnapshot(account: "konto2", live: [LiveSessionRecord(pid: 1, sessionId: "s", status: "idle", updatedAt: ms(hitAt))])
        let hit = UsageLimitHit(at: hitAt, message: "You've hit your 5-hour limit · resets 9pm (Europe/Warsaw)")
        let s = assembler.assemble([snap], usageLimits: ["s": hit], lastActivity: ["s": hitAt], now: now)[0]
        XCTAssertEqual(s.status, .done)
        XCTAssertEqual(s.note, .usageLimitOver(resetAt: warsawTime(21)))
        XCTAssertFalse(s.isPausedByLimit)
        XCTAssertTrue(s.isAffectedByLimit)
    }

    // MARK: account notices

    func session(_ id: String, _ account: String, _ note: SessionNote?, status: SessionStatus = .running) -> AgentSession {
        AgentSession(id: id, name: id, project: "p", cwd: nil, accounts: [account], kind: .background,
                     status: status, summary: "", note: note, updatedAt: warsawTime(17), subagents: [])
    }

    func test_watch_announcesEachAccountOnce_andWhenItIsLifted() {
        var watch = UsageLimitWatch()
        let reset = warsawTime(21)
        XCTAssertEqual(watch.update([session("a", "konto2", nil)]), [], "the first look only records")

        let paused = [session("a", "konto2", .usageLimit(resetsAt: reset)), session("b", "konto2", .usageLimit(resetsAt: reset)),
                      session("c", "konto1", nil)]
        XCTAssertEqual(watch.update(paused), [.reached(account: "konto2", resetsAt: reset, sessions: 2)])
        XCTAssertEqual(watch.update(paused), [], "one notice per account, not one per refresh or session")

        let over = [session("a", "konto2", .usageLimitOver(resetAt: reset), status: .done),
                    session("b", "konto2", .usageLimitOver(resetAt: reset), status: .done)]
        XCTAssertEqual(watch.update(over), [.lifted(account: "konto2", sessions: 2)])
        XCTAssertEqual(watch.update(over), [])
    }

    func test_watch_startedDuringALimit_stillAnnouncesTheEnd() {
        var watch = UsageLimitWatch()
        let reset = warsawTime(21)
        XCTAssertEqual(watch.update([session("a", "konto2", .usageLimit(resetsAt: reset))]), [])
        XCTAssertEqual(watch.update([session("a", "konto2", .usageLimitOver(resetAt: reset), status: .done)]),
                       [.lifted(account: "konto2", sessions: 1)])
    }

    func test_pausedAccountNames_countsEachAccountOnce() {
        let reset = warsawTime(21)
        let shared = AgentSession(id: "x", name: "x", project: "p", cwd: nil, accounts: ["konto1", "konto2"], kind: .background,
                                  status: .running, summary: "", note: .usageLimit(resetsAt: reset), updatedAt: reset, subagents: [])
        let sessions = [session("a", "konto2", .usageLimit(resetsAt: reset)), session("b", "konto2", .usageLimit(resetsAt: reset)),
                        shared, session("c", "konto3", nil)]
        XCTAssertEqual(UsageLimitWatch.pausedAccountNames(sessions), ["konto1", "konto2"])
    }
}
