import XCTest
@testable import AgentStatusCore

final class SessionAssemblerTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let assembler = SessionAssembler(retention: 72 * 3600, staleAfter: 30 * 60)

    func iso(_ secondsAgo: TimeInterval) -> String {
        ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo))
    }

    func ms(_ secondsAgo: TimeInterval) -> Double { (now.timeIntervalSince1970 - secondsAgo) * 1000 }

    func test_sessionSeenByBothAccounts_appearsOnceWithBothAccountLabels() {
        // Given the same session id in both config dirs
        let a = AccountSnapshot(account: "konto1", live: [LiveSessionRecord(pid: 1, sessionId: "s1", status: "busy", updatedAt: ms(10))])
        let b = AccountSnapshot(account: "konto2", jobs: [JobRecord(state: "working", name: "Lumi", sessionId: "s1", updatedAt: iso(5))])
        // When
        let sessions = assembler.assemble([a, b], now: now)
        // Then
        XCTAssertEqual(sessions.count, 1)
        XCTAssertEqual(sessions[0].accounts, ["konto1", "konto2"])
        XCTAssertEqual(sessions[0].name, "Lumi")
        XCTAssertEqual(sessions[0].status, .running)
    }

    func test_jobStates_mapToColours() {
        XCTAssertEqual(SessionAssembler.status(forJobState: "blocked"), .needsInput)
        XCTAssertEqual(SessionAssembler.status(forJobState: "done"), .done)
        XCTAssertEqual(SessionAssembler.status(forJobState: "failed"), .error)
        XCTAssertEqual(SessionAssembler.status(forJobState: "working"), .running)
        XCTAssertEqual(SessionAssembler.status(forJobState: nil), .running)
    }

    func test_idleInteractiveSession_isDone_andBusyIsRunning() {
        XCTAssertEqual(SessionAssembler.status(forLiveStatus: "idle"), .done)
        XCTAssertEqual(SessionAssembler.status(forLiveStatus: "busy"), .running)
    }

    func test_doneJob_usesResultAsSummary() {
        let snap = AccountSnapshot(account: "k", jobs: [JobRecord(state: "done", detail: "Reading x", sessionId: "s",
                                                                   updatedAt: iso(60), result: "Wdrożono.\nWszystko działa.")])
        let s = assembler.assemble([snap], now: now)[0]
        XCTAssertEqual(s.summary, "Wdrożono. Wszystko działa.")
    }

    func test_workingJobWithoutProcess_turnsIntoErrorAfterStaleTime() {
        let snap = AccountSnapshot(account: "k", jobs: [JobRecord(state: "working", sessionId: "s", updatedAt: iso(45 * 60))])
        let s = assembler.assemble([snap], now: now)[0]
        XCTAssertEqual(s.status, .error)
        // The core says why in a typed note; the app words it in the author's language.
        XCTAssertEqual(s.note, .noSignal(minutes: 45))
    }

    func test_workingJobWithLiveProcess_staysRunningEvenWhenQuiet() {
        let snap = AccountSnapshot(account: "k", live: [LiveSessionRecord(pid: 1, sessionId: "s", status: "busy", updatedAt: ms(3600))],
                                   jobs: [JobRecord(state: "working", sessionId: "s", updatedAt: iso(3600))])
        XCTAssertEqual(assembler.assemble([snap], now: now)[0].status, .running)
    }

    func test_oldFinishedSessionWithoutProcess_isHidden() {
        let snap = AccountSnapshot(account: "k", jobs: [JobRecord(state: "done", sessionId: "s", updatedAt: iso(73 * 3600))])
        XCTAssertTrue(assembler.assemble([snap], now: now).isEmpty)
    }

    func test_hookNeedsInput_overridesLiveSession_butNotDeadOne() {
        let live = AccountSnapshot(account: "k", live: [LiveSessionRecord(pid: 1, sessionId: "a", status: "busy", updatedAt: ms(5))],
                                   jobs: [JobRecord(state: "done", sessionId: "b", updatedAt: iso(5))])
        let hooks = [HookEventRecord(sessionId: "a", event: "needs_input", message: "Zgoda na Bash", at: 1),
                     HookEventRecord(sessionId: "b", event: "needs_input", message: "x", at: 1)]
        let byId = Dictionary(uniqueKeysWithValues: assembler.assemble([live], hookEvents: hooks, now: now).map { ($0.id, $0) })
        XCTAssertEqual(byId["a"]?.status, .needsInput)
        XCTAssertEqual(byId["a"]?.summary, "Zgoda na Bash")
        XCTAssertEqual(byId["b"]?.status, .done)
    }

    func test_permissionHook_givesItsTarget_andAPermissionNote() {
        // Given a live session and a hook record of a permission prompt (new hook format)
        let live = AccountSnapshot(account: "k", live: [LiveSessionRecord(pid: 1, sessionId: "a", status: "busy", updatedAt: ms(5))])
        let hooks = [HookEventRecord(sessionId: "a", event: "needs_input", permission: "Bash: npm test", at: 1)]
        // When
        let s = assembler.assemble([live], hookEvents: hooks, now: now)[0]
        // Then
        XCTAssertEqual(s.status, .needsInput)
        XCTAssertEqual(s.note, .permissionRequest)
        XCTAssertEqual(s.summary, "Bash: npm test")
    }

    func test_hookEventKind_readsKnownNames_andIgnoresOthers() {
        XCTAssertEqual(HookEventRecord(event: "needs_input").kind, .needsInput)
        XCTAssertEqual(HookEventRecord(event: "prompt").kind, .prompt)
        XCTAssertNil(HookEventRecord(event: "clear").kind)
        XCTAssertTrue(HookEvent.prompt.meansWorking)
        XCTAssertFalse(HookEvent.idle.meansWorking)
    }

    func test_mostUrgentFirst_ordersByUrgency_thenNewest() {
        func s(_ id: String, _ status: SessionStatus, _ age: Double) -> AgentSession {
            AgentSession(id: id, name: id, project: "", cwd: nil, accounts: [], kind: .background, status: status,
                         summary: "", updatedAt: now.addingTimeInterval(-age), subagents: [])
        }
        let sorted = [s("old-run", .running, 60), s("wait", .needsInput, 600), s("new-run", .running, 1)]
            .sorted(by: AgentSession.mostUrgentFirst)
        XCTAssertEqual(sorted.map(\.id), ["wait", "new-run", "old-run"])
    }

    func test_newestHookEventWins() {
        let live = AccountSnapshot(account: "k", live: [LiveSessionRecord(pid: 1, sessionId: "a", status: "busy", updatedAt: ms(5))])
        let hooks = [HookEventRecord(sessionId: "a", event: "needs_input", at: 10),
                     HookEventRecord(sessionId: "a", event: "clear", at: 20)]
        XCTAssertEqual(assembler.assemble([live], hookEvents: hooks, now: now)[0].status, .running)
    }

    func test_subagents_areAttachedFromAnyAccount_andUnfinishedOnesRunOnlyWhileParentRuns() {
        let a = AccountSnapshot(account: "konto1", live: [LiveSessionRecord(pid: 1, sessionId: "s", status: "busy", updatedAt: ms(1))])
        let b = AccountSnapshot(account: "konto2", subagents: ["s": [SubagentRecord(id: "x", agentType: "Explore", description: "Szukaj", finished: false),
                                                                    SubagentRecord(id: "y", agentType: "Plan", finished: true)]])
        let s = assembler.assemble([a, b], now: now)[0]
        XCTAssertEqual(s.subagents.map(\.status), [.running, .done])

        let idle = AccountSnapshot(account: "konto1", live: [LiveSessionRecord(pid: 1, sessionId: "s", status: "idle", updatedAt: ms(1))])
        XCTAssertEqual(assembler.assemble([idle, b], now: now)[0].subagents.map(\.status), [.done, .done])
    }

    func test_sortsMostUrgentFirst() {
        let snap = AccountSnapshot(account: "k", jobs: [
            JobRecord(state: "done", sessionId: "d", updatedAt: iso(1)),
            JobRecord(state: "blocked", sessionId: "b", updatedAt: iso(100)),
            JobRecord(state: "failed", sessionId: "f", updatedAt: iso(1)),
        ])
        XCTAssertEqual(assembler.assemble([snap], now: now).map(\.id), ["b", "f", "d"])
    }

    func test_projectName_handlesWorktrees() {
        XCTAssertEqual(SessionAssembler.projectName("/u/P/Portfolio360/.claude/worktrees/lumi-a3"), "Portfolio360 · lumi-a3")
        XCTAssertEqual(SessionAssembler.projectName("/u/P/LinkGuard"), "LinkGuard")
        XCTAssertNil(SessionAssembler.projectName(nil))
    }

    func test_jobRecord_decodesOutputAsObjectStringOrNull() throws {
        let dec = JSONDecoder()
        XCTAssertEqual(try dec.decode(JobRecord.self, from: Data(#"{"output":{"result":"ok"}}"#.utf8)).result, "ok")
        XCTAssertEqual(try dec.decode(JobRecord.self, from: Data(#"{"output":"txt"}"#.utf8)).result, "txt")
        XCTAssertNil(try dec.decode(JobRecord.self, from: Data(#"{"output":null,"children":[{"id":"1"}]}"#.utf8)).result)
    }

    func test_summary_dropsMarkdownMarkers() {
        let text = "Gotowe.\n\n## Zrobione\n- **Gałęzie** w `lumi` usunięte\n---"
        XCTAssertEqual(SessionAssembler.oneLine(text), "Gotowe. Zrobione Gałęzie w lumi usunięte")
    }

    func test_summary_isCutToLimit() {
        XCTAssertEqual(SessionAssembler.oneLine(String(repeating: "a", count: 10), limit: 5), "aaaa…")
    }

    func test_desktopSession_usesPostTurnSummaryAndTitle() {
        let snap = AccountSnapshot(account: "Desktop", desktop: [
            DesktopSessionRecord(cliSessionId: "d1", title: "NotebookLM", cwd: "/u/P/X", lastActivityAt: ms(60),
                                 statusCategory: "blocked", statusDetail: "Czeka na logowanie Google"),
            DesktopSessionRecord(cliSessionId: "d2", title: "Stare", lastActivityAt: ms(60), isArchived: true, statusCategory: "completed"),
        ])
        let sessions = assembler.assemble([snap], now: now)
        XCTAssertEqual(sessions.map(\.id), ["d1"])
        XCTAssertEqual(sessions[0].name, "NotebookLM")
        XCTAssertEqual(sessions[0].kind, .desktop)
        XCTAssertEqual(sessions[0].status, .needsInput)
        XCTAssertEqual(sessions[0].summary, "Czeka na logowanie Google")
    }

    func test_desktopSession_runsWhileHookSaysWorking_andWaitsOnPermission() {
        let snap = AccountSnapshot(account: "Desktop", desktop: [
            DesktopSessionRecord(cliSessionId: "d", lastActivityAt: ms(600), statusCategory: "completed")])
        let working = [HookEventRecord(sessionId: "d", event: "working", at: now.timeIntervalSince1970 - 5)]
        XCTAssertEqual(assembler.assemble([snap], hookEvents: working, now: now)[0].status, .running)
        let asking = [HookEventRecord(sessionId: "d", event: "needs_input", message: "Zgoda: Bash", at: now.timeIntervalSince1970 - 5)]
        XCTAssertEqual(assembler.assemble([snap], hookEvents: asking, now: now)[0].status, .needsInput)
        let idle = [HookEventRecord(sessionId: "d", event: "idle", at: now.timeIntervalSince1970 - 5)]
        XCTAssertEqual(assembler.assemble([snap], hookEvents: idle, now: now)[0].status, .done)
    }

    func test_desktopCategories_mapToColours() {
        XCTAssertEqual(SessionAssembler.status(forDesktopCategory: "blocked"), .needsInput)
        XCTAssertEqual(SessionAssembler.status(forDesktopCategory: "failed"), .error)
        XCTAssertEqual(SessionAssembler.status(forDesktopCategory: "review_ready"), .done)
        XCTAssertEqual(SessionAssembler.status(forDesktopCategory: "waiting"), .running)
    }

    func test_blockedJob_turnsRunning_whenProcessIsBusy() {
        let snap = AccountSnapshot(account: "k", live: [LiveSessionRecord(pid: 1, sessionId: "s", status: "busy", updatedAt: ms(5))],
                                   jobs: [JobRecord(state: "blocked", sessionId: "s", updatedAt: iso(1))])
        XCTAssertEqual(assembler.assemble([snap], now: now)[0].status, .running)
        let asking = [HookEventRecord(sessionId: "s", event: "needs_input", at: now.timeIntervalSince1970)]
        XCTAssertEqual(assembler.assemble([snap], hookEvents: asking, now: now)[0].status, .needsInput)
    }

    func test_blockedJob_turnsRunning_whenHookReportsWorkAfterIt() {
        let snap = AccountSnapshot(account: "k", live: [LiveSessionRecord(pid: 1, sessionId: "s", status: "idle", updatedAt: ms(5))],
                                   jobs: [JobRecord(state: "blocked", sessionId: "s", updatedAt: iso(60))])
        let later = [HookEventRecord(sessionId: "s", event: "working", at: now.timeIntervalSince1970 - 10)]
        XCTAssertEqual(assembler.assemble([snap], hookEvents: later, now: now)[0].status, .running)
        let earlier = [HookEventRecord(sessionId: "s", event: "working", at: now.timeIntervalSince1970 - 120)]
        XCTAssertEqual(assembler.assemble([snap], hookEvents: earlier, now: now)[0].status, .needsInput)
    }

    func test_transcriptActivity_isShownInsteadOfFileHeartbeat_butHeartbeatStillDetectsDeadJobs() {
        let snap = AccountSnapshot(account: "k", jobs: [
            JobRecord(state: "done", sessionId: "a", updatedAt: iso(1)),       // file rewritten a second ago
            JobRecord(state: "working", sessionId: "b", updatedAt: iso(60)),   // still beating
        ])
        let activity = ["a": now.addingTimeInterval(-5 * 3600), "b": now.addingTimeInterval(-2 * 3600)]
        let byId = Dictionary(uniqueKeysWithValues: assembler.assemble([snap], lastActivity: activity, now: now).map { ($0.id, $0) })
        XCTAssertEqual(byId["a"]?.updatedAt, now.addingTimeInterval(-5 * 3600))
        XCTAssertEqual(byId["b"]?.status, .running, "a quiet transcript is not a dead process")
    }
}
