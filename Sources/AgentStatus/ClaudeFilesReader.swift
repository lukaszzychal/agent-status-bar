import Foundation
import AgentStatusCore

/// Reads what Claude Code leaves on disk. Read-only: this app never writes into Claude's dirs.
struct ClaudeFilesReader: Sendable {
    let accounts: [AccountConfig]
    let hookEventsDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-status/events")
    private var fm: FileManager { .default }

    /// Transcripts are re-read only when their size or date changes; they can be many megabytes.
    let transcripts = TranscriptCache()

    struct Snapshot {
        var accounts: [AccountSnapshot]
        var hookEvents: [HookEventRecord]
        var lastReplies: [String: String]
        var lastActivity: [String: Date]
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
        for id in ids {
            for dir in projectDirs {
                let subDir = dir.appendingPathComponent(id).appendingPathComponent("subagents")
                if fm.fileExists(atPath: subDir.path) { subagents[id, default: []] += readSubagents(subDir) }
                let transcript = dir.appendingPathComponent(id + ".jsonl")
                guard lastActivity[id] == nil, let tail = transcripts.tail(of: transcript) else { continue }
                lastActivity[id] = tail.lastActivity
                if let reply = tail.lastReply { lastReplies[id] = reply }
            }
        }
        snaps.append(AccountSnapshot(account: "Desktop", subagents: subagents, desktop: desktop))
        let hooks = readHookEvents()
        let lastPrompt = hooks.filter { $0.event == "prompt" }.compactMap(\.at).max().map { Date(timeIntervalSince1970: $0) }
        return Snapshot(accounts: snaps, hookEvents: hooks, lastReplies: lastReplies, lastActivity: lastActivity, lastPrompt: lastPrompt)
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
    }

    private var cache: [String: (stamp: String, tail: Tail)] = [:]
    private let lock = NSLock()

    func tail(of url: URL) -> Tail? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let stamp = "\((attrs[.size] as? Int) ?? 0)-\((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        lock.lock(); defer { lock.unlock() }
        if let hit = cache[url.path], hit.stamp == stamp { return hit.tail }
        let tail = Self.read(url)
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
        for line in text.split(separator: "\n").reversed() {
            guard line.contains("\"user\"") || line.contains("\"assistant\""),
                  let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let type = obj["type"] as? String, type == "user" || type == "assistant" else { continue }
            if result.lastActivity == nil, let ts = obj["timestamp"] as? String { result.lastActivity = iso.date(from: ts) }
            if result.lastReply == nil, type == "assistant",
               let content = (obj["message"] as? [String: Any])?["content"] as? [[String: Any]] {
                let texts = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                result.lastReply = texts.last { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
            if result.lastActivity != nil, result.lastReply != nil { break }
        }
        return result
    }
}
