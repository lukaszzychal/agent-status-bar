import XCTest
@testable import AgentStatus

/// The caches read Claude's transcripts, which grow while a session runs. Real temporary files, no mocks.
final class TranscriptCacheTests: XCTestCase {
    private var file: URL!

    override func setUpWithError() throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-\(UUID().uuidString).jsonl")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: file)
    }

    private func write(_ text: String) throws { try text.write(to: file, atomically: false, encoding: .utf8) }

    private func append(_ text: String) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private func title(_ type: String, _ key: String, _ value: String) -> String {
        #"{"type":"\#(type)","\#(key)":"\#(value)"}"# + "\n"
    }

    func test_titles_areFound_andLaterLinesWin() throws {
        // Given a transcript with an AI title and, later, a hand rename
        try write(title("ai-title", "aiTitle", "First") + #"{"type":"user"}"# + "\n" + title("custom-title", "customTitle", "Renamed"))
        // When
        let titles = TranscriptTitleCache().titles(of: file)
        // Then
        XCTAssertEqual(titles?.ai, "First")
        XCTAssertEqual(titles?.custom, "Renamed")
    }

    func test_unfinishedLastLine_isReadOnlyOnceComplete() throws {
        // Given a title line still being written (no newline yet)
        let cache = TranscriptTitleCache()
        try write(title("ai-title", "aiTitle", "Old"))
        XCTAssertEqual(cache.titles(of: file)?.ai, "Old")
        try append(#"{"type":"ai-title","aiTitle":"Ne"#)
        // When it is read half-written, then finished
        XCTAssertEqual(cache.titles(of: file)?.ai, "Old", "half a line must not be parsed")
        try append(#"w"}"# + "\n")
        // Then the finished line counts
        XCTAssertEqual(cache.titles(of: file)?.ai, "New")
    }

    func test_rewrittenShorterFile_isReadFromTheStart() throws {
        let cache = TranscriptTitleCache()
        try write(title("ai-title", "aiTitle", "A long title from the first version of the file"))
        _ = cache.titles(of: file)
        // When the file is replaced by a shorter one
        try write(title("ai-title", "aiTitle", "Short"))
        // Then the old offset is not used
        XCTAssertEqual(cache.titles(of: file)?.ai, "Short")
    }

    func test_missingFile_hasNoTitles() {
        XCTAssertNil(TranscriptTitleCache().titles(of: file))
        XCTAssertNil(TranscriptCache().tail(of: file))
    }

    func test_tail_givesLastActivity_andLastNonEmptyReply() throws {
        try write("""
        {"type":"user","timestamp":"2026-12-06T10:00:00.000Z","message":{"content":"hi"}}
        {"type":"assistant","timestamp":"2026-12-06T10:01:00.000Z","message":{"content":[{"type":"text","text":"Done: 3 files."},{"type":"text","text":"  "}]}}
        {"type":"system","timestamp":"2026-12-06T11:00:00.000Z"}

        """)
        let tail = TranscriptCache().tail(of: file)
        XCTAssertEqual(tail?.lastReply, "Done: 3 files.")
        XCTAssertEqual(tail?.lastActivity, ISO8601DateFormatter().date(from: "2026-12-06T10:01:00Z"), "system lines are not activity")
    }

    // MARK: usage limit

    private let limitLine = #"{"type":"assistant","timestamp":"2026-12-10T16:12:00.000Z","isApiErrorMessage":true,"error":"rate_limit","message":{"role":"assistant","content":[{"type":"text","text":"You've hit your 5-hour limit · resets 9pm (Europe/Warsaw)"}]}}"# + "\n"
    private let promptLine = #"{"type":"user","timestamp":"2026-12-10T20:05:00.000Z","message":{"role":"user","content":"go on"}}"# + "\n"

    func test_limitError_asTheNewestMessage_isReported() throws {
        try write(promptLine.replacingOccurrences(of: "20:05", with: "16:00") + limitLine)
        let hit = TranscriptCache().tail(of: file)?.limitHit
        XCTAssertEqual(hit?.message, "You've hit your 5-hour limit · resets 9pm (Europe/Warsaw)")
        XCTAssertEqual(hit?.at, ISO8601DateFormatter().date(from: "2026-12-10T16:12:00Z"))
    }

    func test_limitError_followedByANewPrompt_isOver() throws {
        try write(limitLine + promptLine)
        XCTAssertNil(TranscriptCache().tail(of: file)?.limitHit, "the author resumed the session")
    }

    func test_subagentReportAfterTheLimit_doesNotEndIt() throws {
        let report = #"{"type":"user","timestamp":"2026-12-10T16:20:00.000Z","message":{"role":"user","content":"<task-notification>\n<task-id>a1</task-id>"}}"# + "\n"
        try write(limitLine + report)
        let tail = TranscriptCache().tail(of: file)
        XCTAssertNotNil(tail?.limitHit, "Claude queued the report but could not answer it")
        XCTAssertEqual(tail?.lastActivity, ISO8601DateFormatter().date(from: "2026-12-10T16:20:00Z"))
    }
}
