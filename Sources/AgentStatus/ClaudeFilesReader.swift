import Foundation
import AgentStatusCore

/// Reads what Claude Code leaves on disk. Read-only: this app never writes into Claude's dirs.
struct ClaudeFilesReader: Sendable {
    let accounts: [AccountConfig]
    let hookEventsDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-status/events")
    private var fm: FileManager { .default }

    /// Transcripts are re-read only when their size or date changes; they can be many megabytes.
    let transcripts = TranscriptCache()
    /// Titles can sit anywhere in a transcript, so the whole file is scanned once and then only what was appended.
    let titles = TranscriptTitleCache()

    struct Snapshot {
        var accounts: [AccountSnapshot]
        var hookEvents: [HookEventRecord]
        var lastReplies: [String: String]
        var lastActivity: [String: Date]
        var usageLimits: [String: UsageLimitHit]
        var titles: [String: TranscriptTitles]
        /// Newest prompt the author sent to any session, from any device.
        var lastPrompt: Date?
    }

    func read() -> Snapshot {
        var snaps = accounts.map(readAccount)
        let desktop = readDesktopSessions().filter { $0.isArchived != true }
        // Both accounts share projects/, so look up each session's subagents and transcript once.
        let projectDirs = Set(accounts.map { URL(fileURLWithPath: $0.dir.expandingTilde).appendingPathComponent("projects").resolvingSymlinksInPath() })
            .flatMap { root in ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []) }
        let ids = Set(snaps.flatMap { $0.live.compactMap(\.sessionId) + $0.jobs.compactMap(\.sessionId) }
                      + desktop.compactMap(\.cliSessionId))
        var subagents: [String: [SubagentRecord]] = [:]
        var lastReplies: [String: String] = [:]
        var lastActivity: [String: Date] = [:]
        var usageLimits: [String: UsageLimitHit] = [:]
        var titles: [String: TranscriptTitles] = [:]
        // List each project folder once: probing every session in every folder cost thousands of
        // system calls every few seconds, while a session's files sit in one folder only.
        let entries = projectDirs.map { dir in
            (dir, Set((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []))
        }
        for id in ids {
            for (dir, names) in entries {
                if names.contains(id) {
                    let subDir = dir.appendingPathComponent(id).appendingPathComponent("subagents")
                    if fm.fileExists(atPath: subDir.path) { subagents[id, default: []] += readSubagents(subDir) }
                }
                guard names.contains(id + ".jsonl") else { continue }
                let transcript = dir.appendingPathComponent(id + ".jsonl")
                if titles[id] == nil, let found = self.titles.titles(of: transcript) { titles[id] = found }
                guard lastActivity[id] == nil, let tail = transcripts.tail(of: transcript) else { continue }
                lastActivity[id] = tail.lastActivity
                if let reply = tail.lastReply { lastReplies[id] = reply }
                if let hit = tail.limitHit { usageLimits[id] = hit }
            }
        }
        snaps.append(AccountSnapshot(account: "Desktop", subagents: subagents, desktop: desktop))
        let hooks = readHookEvents()
        let lastPrompt = hooks.filter { $0.kind == .prompt }.compactMap(\.at).max().map { Date(timeIntervalSince1970: $0) }
        return Snapshot(accounts: snaps, hookEvents: hooks, lastReplies: lastReplies, lastActivity: lastActivity,
                        usageLimits: usageLimits, titles: titles, lastPrompt: lastPrompt)
    }

    private func readAccount(_ account: AccountConfig) -> AccountSnapshot {
        let root = URL(fileURLWithPath: account.dir.expandingTilde)
        let live: [LiveSessionRecord] = jsonFiles(in: root.appendingPathComponent("sessions"))
            .compactMap { decode(LiveSessionRecord.self, $0) }
            .filter { $0.pid.map(Self.isAlive) ?? false }
        let jobsDir = root.appendingPathComponent("jobs")
        let jobs: [JobRecord] = ((try? fm.contentsOfDirectory(at: jobsDir, includingPropertiesForKeys: nil)) ?? [])
            .compactMap { decode(JobRecord.self, $0.appendingPathComponent("state.json")) }
        return AccountSnapshot(account: account.label, live: live, jobs: jobs)
    }

    /// Claude Desktop's Code tab: one `local_*.json` per session, two folder levels deep.
    private func readDesktopSessions() -> [DesktopSessionRecord] {
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var records: [DesktopSessionRecord] = []
        for case let url as URL in walker where walker.level <= 3 {
            let name = url.lastPathComponent
            if name.hasPrefix("local_"), name.hasSuffix(".json"), let record = decode(DesktopSessionRecord.self, url) {
                records.append(record)
            }
        }
        return records
    }

    private func readSubagents(_ dir: URL) -> [SubagentRecord] {
        jsonFiles(in: dir).filter { $0.lastPathComponent.hasSuffix(".meta.json") }.compactMap { url in
            guard var record = decode(SubagentRecord.self, url) else { return nil }
            record.id = url.lastPathComponent.replacingOccurrences(of: ".meta.json", with: "")
            return record
        }
    }

    private func readHookEvents() -> [HookEventRecord] {
        jsonFiles(in: hookEventsDir).compactMap { decode(HookEventRecord.self, $0) }
    }

    private func jsonFiles(in dir: URL) -> [URL] {
        ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// kill(pid, 0) checks existence without sending a signal; EPERM still means "exists".
    static func isAlive(_ pid: Int) -> Bool {
        kill(pid_t(pid), 0) == 0 || errno == EPERM
    }
}

/// The end of a session transcript: when the last message happened and what the agent last said.
final class TranscriptCache: @unchecked Sendable {
    struct Tail {
        var lastActivity: Date?
        var lastReply: String?
        /// Set when the newest message is Claude's usage-limit error: the session is paused, not finished.
        var limitHit: UsageLimitHit?
    }

    private var cache: [String: (stamp: String, tail: Tail)] = [:]
    private let lock = NSLock()

    func tail(of url: URL) -> Tail? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let stamp = "\((attrs[.size] as? Int) ?? 0)-\((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[url.path], hit.stamp == stamp { return hit.tail }
        // JSONSerialization hands back autoreleased objects; free them per file, not per refresh.
        let tail = autoreleasepool { Self.read(url) }
        cache[url.path] = (stamp, tail)
        return tail
    }

    /// Reads only the last 256 KB and walks lines backwards.
    private static func read(_ url: URL) -> Tail {
        var result = Tail()
        guard let handle = try? FileHandle(forReadingFrom: url) else { return result }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 262_144 ? size - 262_144 : 0)
        guard let data = try? handle.readToEnd(), let text = String(data: data, encoding: .utf8) else { return result }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var limitChecked = false
        for line in text.split(separator: "\n").reversed() {
            guard line.contains("\"user\"") || line.contains("\"assistant\""),
                  let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let type = obj["type"] as? String, type == "user" || type == "assistant" else { continue }
            if result.lastActivity == nil { result.lastActivity = (obj["timestamp"] as? String).flatMap(iso.date(from:)) }
            // The newest message decides about the limit. A subagent's report, which Claude queues as a
            // user message, resumes nothing, so the limit error before it still stands.
            if !limitChecked, !Self.isTaskNotification(obj) {
                limitChecked = true
                if let ts = obj["timestamp"] as? String { result.limitHit = limitHit(obj, at: iso.date(from: ts)) }
            }
            if result.lastReply == nil, type == "assistant",
               let content = (obj["message"] as? [String: Any])?["content"] as? [[String: Any]] {
                let texts = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                result.lastReply = texts.last { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
            if result.lastActivity != nil, result.lastReply != nil, limitChecked { break }
        }
        return result
    }

    private static func isTaskNotification(_ obj: [String: Any]) -> Bool {
        guard obj["type"] as? String == "user", let content = (obj["message"] as? [String: Any])?["content"] as? String
        else { return false }
        return content.hasPrefix("<task-notification>")
    }

    /// Claude Code writes the limit as a synthetic assistant message flagged as an API error.
    private static func limitHit(_ obj: [String: Any], at date: Date?) -> UsageLimitHit? {
        guard obj["isApiErrorMessage"] as? Bool == true, obj["error"] as? String == "rate_limit", let date,
              let content = (obj["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return nil }
        let text = content.compactMap { $0["text"] as? String }.joined(separator: " ")
        return UsageLimitHit(at: date, message: text)
    }
}

/// Title records of each transcript, kept up to date by reading only the bytes appended since the last pass.
final class TranscriptTitleCache: @unchecked Sendable {
    private var cache: [String: (offset: UInt64, titles: TranscriptTitles)] = [:]
    private let lock = NSLock()
    private static let chunk = 4 << 20

    func titles(of url: URL) -> TranscriptTitles? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        lock.lock(); defer { lock.unlock() }
        var (offset, titles) = cache[url.path] ?? (0, TranscriptTitles())
        if size < offset { (offset, titles) = (0, TranscriptTitles()) }   // file was rewritten
        try? handle.seek(toOffset: offset)
        var pending = Data()
        var reading = true
        while reading {
            // Each chunk is bridged from an autoreleased NSData: without a pool per chunk the first pass
            // over every transcript (gigabytes) kept all of them alive until the refresh ended.
            autoreleasepool {
                guard let data = try? handle.read(upToCount: Self.chunk), !data.isEmpty else { reading = false; return }
                pending.append(data)
                // Only whole lines: an unfinished last line is read again next time.
                guard let lastNewline = pending.lastIndex(of: 0x0A) else { return }
                let complete = pending[pending.startIndex...lastNewline]
                for line in complete.split(separator: 0x0A) where Self.mayHoldTitle(line) {
                    titles.apply(line: String(decoding: line, as: UTF8.self))
                }
                offset += UInt64(complete.count)
                pending = Data(pending[(lastNewline + 1)...])
            }
        }
        cache[url.path] = (offset, titles)
        return titles == TranscriptTitles() ? nil : titles
    }

    /// Cheap byte check before decoding a line as text: most lines are long tool output.
    private static let markers = ["-title\"", "\"agent-name\""].map { Data($0.utf8) }
    private static func mayHoldTitle(_ line: Data.SubSequence) -> Bool {
        line.prefix(200).range(of: markers[0]) != nil || line.prefix(200).range(of: markers[1]) != nil
    }
}
