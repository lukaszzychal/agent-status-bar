import Foundation
import AgentStatusCore

/// Reads what Claude Code leaves on disk. Read-only: this app never writes into Claude's dirs.
struct ClaudeFilesReader: Sendable {
    let accounts: [AccountConfig]
    let hookEventsDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-status/events")
    private var fm: FileManager { .default }

    struct Snapshot {
        var accounts: [AccountSnapshot]
        var hookEvents: [HookEventRecord]
        var lastReplies: [String: String]
    }

    func read() -> Snapshot {
        var snaps = accounts.map(readAccount)
        // Both accounts share projects/, so look up each session's subagents and transcript once.
        let projectDirs = Set(accounts.map { URL(fileURLWithPath: $0.dir.expandingTilde).appendingPathComponent("projects").resolvingSymlinksInPath() })
            .flatMap { root in ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []) }
        let ids = Set(snaps.flatMap { $0.live.compactMap(\.sessionId) + $0.jobs.compactMap(\.sessionId) })
        var subagents: [String: [SubagentRecord]] = [:]
        var lastReplies: [String: String] = [:]
        let interactiveIds = Set(snaps.flatMap { $0.live.filter { $0.jobId == nil }.compactMap(\.sessionId) })
        for id in ids {
            for dir in projectDirs {
                let subDir = dir.appendingPathComponent(id).appendingPathComponent("subagents")
                if fm.fileExists(atPath: subDir.path) { subagents[id, default: []] += readSubagents(subDir) }
                if interactiveIds.contains(id), lastReplies[id] == nil {
                    let transcript = dir.appendingPathComponent(id + ".jsonl")
                    if let reply = lastAssistantText(transcript) { lastReplies[id] = reply }
                }
            }
        }
        let desktop = readDesktopSessions()
        snaps.append(AccountSnapshot(account: "Desktop", subagents: subagents, desktop: desktop))
        for record in desktop {
            guard let id = record.cliSessionId, record.isArchived != true, subagents[id] == nil else { continue }
            for dir in projectDirs {
                let subDir = dir.appendingPathComponent(id).appendingPathComponent("subagents")
                if fm.fileExists(atPath: subDir.path) { snaps[snaps.count - 1].subagents[id, default: []] += readSubagents(subDir) }
            }
        }
        return Snapshot(accounts: snaps, hookEvents: readHookEvents(), lastReplies: lastReplies)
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

    /// The last text the agent wrote in an interactive session: the "what was done" line.
    /// Reads only the end of the transcript, which can be many megabytes.
    private func lastAssistantText(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        try? handle.seek(toOffset: size > 262_144 ? size - 262_144 : 0)
        guard let data = try? handle.readToEnd(), let text = String(data: data, encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n").reversed() {
            guard line.contains("\"assistant\""),
                  let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  obj["type"] as? String == "assistant",
                  let content = (obj["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            let texts = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            if let last = texts.last(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { return last }
        }
        return nil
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
