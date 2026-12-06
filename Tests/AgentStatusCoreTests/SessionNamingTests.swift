import XCTest
@testable import AgentStatusCore

final class SessionNamingTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let assembler = SessionAssembler(retention: 72 * 3600, staleAfter: 30 * 60)

    func iso(_ secondsAgo: TimeInterval) -> String {
        ISO8601DateFormatter().string(from: now.addingTimeInterval(-secondsAgo))
    }

    func ms(_ secondsAgo: TimeInterval) -> Double { (now.timeIntervalSince1970 - secondsAgo) * 1000 }

    func live(_ sid: String, name: String?, source: String?, since: TimeInterval = 60, spare: Bool? = nil) -> LiveSessionRecord {
        LiveSessionRecord(pid: 1, sessionId: sid, cwd: "/u/P/Portfolio360", kind: "interactive", name: name, status: "idle",
                          updatedAt: ms(10), nameSource: source, nameSince: ms(since), spare: spare)
    }

    func test_sharedSession_withDerivedNameInOtherAccount_usesTranscriptTitle() {
        // Given the other account only knows a name derived from the folder
        let other = AccountSnapshot(account: "konto2", live: [live("s", name: "portfolio360-f9", source: "derived")])
        let titles = ["s": TranscriptTitles(ai: "Sesja Lumi i stan A2")]
        // When
        let s = assembler.assemble([other], titles: titles, now: now)[0]
        // Then
        XCTAssertEqual(s.name, "Sesja Lumi i stan A2")
    }

    func test_customTitle_beatsNewerDerivedNameFromOtherAccount() {
        // Given a background job named in one account and a newer derived name in the other
        let main = AccountSnapshot(account: "główne", live: [live("s", name: "lz-trading-tools-mt5-cd", source: "derived", since: 10)])
        let second = AccountSnapshot(account: "konto2", jobs: [JobRecord(state: "blocked", name: "sklep-www (2)", sessionId: "s", updatedAt: iso(60))])
        let titles = ["s": TranscriptTitles(custom: "sklep-www (2)", ai: "Zatrzymane prace i ich stan")]
        // When
        let s = assembler.assemble([main, second], titles: titles, now: now)[0]
        // Then
        XCTAssertEqual(s.name, "sklep-www (2)")
    }

    func test_userRename_winsOverEverything() {
        let snap = AccountSnapshot(account: "k", live: [live("s", name: "Mój tytuł", source: "user")],
                                   jobs: [JobRecord(state: "working", name: "auto-name", sessionId: "s", updatedAt: iso(1))])
        let titles = ["s": TranscriptTitles(custom: "stary tytuł", agentName: "agent", ai: "ai")]
        XCTAssertEqual(assembler.assemble([snap], titles: titles, now: now)[0].name, "Mój tytuł")
    }

    func test_newestUserRename_winsAcrossAccounts() {
        let a = AccountSnapshot(account: "a", live: [live("s", name: "Starsza", source: "user", since: 600)])
        let b = AccountSnapshot(account: "b", live: [live("s", name: "Nowsza", source: "user", since: 60)])
        XCTAssertEqual(assembler.assemble([a, b], now: now)[0].name, "Nowsza")
    }

    func test_jobName_beatsAiTitle() {
        let snap = AccountSnapshot(account: "k", jobs: [JobRecord(state: "working", name: "beszel hub agent vps", sessionId: "s", updatedAt: iso(1))])
        let titles = ["s": TranscriptTitles(ai: "Monitoring serwera")]
        XCTAssertEqual(assembler.assemble([snap], titles: titles, now: now)[0].name, "beszel hub agent vps")
    }

    func test_derivedName_isStillUsed_whenNothingBetterExists() {
        let snap = AccountSnapshot(account: "k", live: [live("s", name: "moviemind-api-public-98", source: "derived")])
        XCTAssertEqual(assembler.assemble([snap], now: now)[0].name, "moviemind-api-public-98")
    }

    func test_nameThatIsJustTheSessionId_fallsBackToProject() {
        let snap = AccountSnapshot(account: "k", live: [live("1cc65408-aaaa", name: "1cc65408", source: nil)])
        XCTAssertEqual(assembler.assemble([snap], now: now)[0].name, "Portfolio360")
    }

    func test_spareProcess_isNotASession() {
        let snap = AccountSnapshot(account: "k", live: [live("spare-id", name: "spare-id", source: nil, spare: true)])
        XCTAssertTrue(assembler.assemble([snap], now: now).isEmpty)
    }

    func test_oldWaitingJobWithoutProcess_staysVisibleAsFinished_withoutAlerting() {
        // Given a job that asked the author a question 10 days ago and whose process is gone
        let snap = AccountSnapshot(account: "k", jobs: [JobRecord(state: "blocked", detail: "Pytanie o plan", name: "linkguard",
                                                                   sessionId: "s", updatedAt: iso(10 * 86400))])
        // When
        let sessions = assembler.assemble([snap], now: now)
        // Then it is listed (it lands in the dormant lane), but it does not count as waiting
        XCTAssertEqual(sessions.map(\.name), ["linkguard"])
        XCTAssertEqual(sessions[0].status, .done)
        XCTAssertEqual(sessions[0].note, .waitedProcessGone)
        XCTAssertEqual(sessions[0].summary, "Pytanie o plan")
        XCTAssertEqual(BoardLane.of(sessions[0], now: now, dormantAfter: 6 * 3600), .dormant)
    }

    func test_transcriptTitles_parseTheThreeTitleRecords_newestWins() {
        var t = TranscriptTitles()
        t.apply(line: #"{"type":"ai-title","aiTitle":"Pierwszy","sessionId":"s"}"#)
        t.apply(line: #"{"type":"ai-title","aiTitle":"Drugi","sessionId":"s"}"#)
        t.apply(line: #"{"type":"custom-title","customTitle":"Ręczny","sessionId":"s"}"#)
        t.apply(line: #"{"type":"agent-name","agentName":"Agent","sessionId":"s"}"#)
        t.apply(line: #"{"type":"user","message":{"content":"custom-title"}}"#)
        t.apply(line: "not json -title")
        XCTAssertEqual(t, TranscriptTitles(custom: "Ręczny", agentName: "Agent", ai: "Drugi"))
    }

    func test_liveRecord_decodesNamingAndSpareFields() throws {
        let json = #"{"sessionId":"s","name":"n","nameSource":"derived","nameSince":1796510657603,"spare":true}"#
        let r = try JSONDecoder().decode(LiveSessionRecord.self, from: Data(json.utf8))
        XCTAssertEqual(r.nameSource, "derived")
        XCTAssertEqual(r.nameSince, 1796510657603)
        XCTAssertEqual(r.spare, true)
    }
}
