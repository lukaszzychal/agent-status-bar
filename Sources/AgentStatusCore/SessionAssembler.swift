import Foundation

/// Turns raw records from all accounts into one deduplicated list of sessions.
/// Both Claude accounts share `projects/`, so the same session can show up under each; the
/// session id is the key that joins them.
public struct SessionAssembler: Sendable {
    /// Finished sessions whose process is gone disappear after this long.
    public var retention: TimeInterval
    /// A background job that says "working" but has no process and no update for this long is
    /// reported as an error: the process most likely died without writing a final state.
    public var staleAfter: TimeInterval

    public init(retention: TimeInterval = 72 * 3600, staleAfter: TimeInterval = 30 * 60) {
        self.retention = retention
        self.staleAfter = staleAfter
    }

    public func assemble(_ snapshots: [AccountSnapshot], hookEvents: [HookEventRecord] = [],
                         lastReplies: [String: String] = [:], now: Date) -> [AgentSession] {
        var parts: [String: Parts] = [:]
        for snap in snapshots {
            for job in snap.jobs {
                guard let sid = job.sessionId else { continue }
                parts[sid, default: Parts()].add(job: job, account: snap.account)
            }
            for live in snap.live {
                guard let sid = live.sessionId else { continue }
                parts[sid, default: Parts()].add(live: live, account: snap.account)
            }
        }
        // Attach after all accounts are read: subagent files live in the shared projects dir,
        // so they may come from a different account than the session's process.
        for snap in snapshots {
            for (sid, subs) in snap.subagents where parts[sid] != nil {
                parts[sid]?.subagents.merge(subs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            }
        }
        let hooks = Dictionary(hookEvents.compactMap { e in e.sessionId.map { ($0, e) } },
                               uniquingKeysWith: { a, b in (a.at ?? 0) >= (b.at ?? 0) ? a : b })

        return parts.compactMap { sid, p in
            session(id: sid, parts: p, hook: hooks[sid], lastReply: lastReplies[sid], now: now)
        }
        .sorted {
            $0.status.urgency != $1.status.urgency ? $0.status.urgency < $1.status.urgency : $0.updatedAt > $1.updatedAt
        }
    }

    private func session(id: String, parts p: Parts, hook: HookEventRecord?, lastReply: String?, now: Date) -> AgentSession? {
        let isAlive = p.live != nil
        let updatedAt = [p.job.flatMap { Self.parseISO($0.updatedAt) },
                         p.live?.updatedAt.map { Date(timeIntervalSince1970: $0 / 1000) }]
            .compactMap { $0 }.max() ?? .distantPast

        var status: SessionStatus
        var summary: String
        if let job = p.job {
            status = Self.status(forJobState: job.state)
            summary = (status == .done ? job.result : nil) ?? job.detail ?? ""
            if status == .running, !isAlive, now.timeIntervalSince(updatedAt) > staleAfter {
                status = .error
                summary = "Brak sygnału od \(Self.minutes(now.timeIntervalSince(updatedAt))) min. Proces mógł się zakończyć. " + summary
            }
        } else {
            status = Self.status(forLiveStatus: p.live?.status)
            summary = lastReply ?? ""
        }
        // Only our hook can tell that an interactive session waits on a permission prompt.
        if isAlive, hook?.event == "needs_input", status != .error {
            status = .needsInput
            summary = hook?.message ?? summary
        }

        if !isAlive, now.timeIntervalSince(updatedAt) > retention { return nil }

        let cwd = p.job?.cwd ?? p.live?.cwd
        let subagents = p.subagents.values
            .map { r in
                Subagent(id: r.id, type: r.agentType ?? "agent", description: r.description ?? "",
                         status: r.finished == true ? .done : (status == .running || status == .needsInput ? .running : .done))
            }
            .sorted { $0.id < $1.id }

        return AgentSession(
            id: id,
            name: p.job?.name ?? p.live?.name ?? Self.projectName(cwd) ?? String(id.prefix(8)),
            project: Self.projectName(cwd) ?? "",
            cwd: cwd,
            accounts: p.accounts.sorted(),
            kind: (p.job != nil || p.live?.kind == "bg") ? .background : .interactive,
            status: status,
            summary: Self.oneLine(summary),
            updatedAt: updatedAt,
            subagents: subagents
        )
    }

    public static func status(forJobState state: String?) -> SessionStatus {
        switch state?.lowercased() {
        case "blocked", "needs_input", "waiting": return .needsInput
        case "done", "completed", "finished": return .done
        case "failed", "error", "crashed", "killed": return .error
        default: return .running
        }
    }

    public static func status(forLiveStatus status: String?) -> SessionStatus {
        switch status?.lowercased() {
        case "busy", "working", "running": return .running
        case "waiting", "blocked", "needs_input": return .needsInput
        case "error", "failed": return .error
        default: return .done   // "idle": the agent finished its turn and waits for the next prompt
        }
    }

    /// "/x/Portfolio360/.claude/worktrees/lumi-a3" -> "Portfolio360 · lumi-a3"
    public static func projectName(_ cwd: String?) -> String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        let comps = cwd.split(separator: "/").map(String.init)
        if let i = comps.firstIndex(of: ".claude"), i > 0, comps.count > i + 2, comps[i + 1] == "worktrees" {
            return "\(comps[i - 1]) · \(comps[i + 2])"
        }
        return comps.last
    }

    /// Agent replies are Markdown; a one-line card wants plain text.
    static func oneLine(_ text: String, limit: Int = 280) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map { line -> String in
            var l = line.trimmingCharacters(in: .whitespaces)
            while l.hasPrefix("#") || l.hasPrefix(">") { l.removeFirst() }
            if l.hasPrefix("- ") || l.hasPrefix("* ") { l.removeFirst(2) }
            return l.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
                .trimmingCharacters(in: .whitespaces)
        }
        let flat = lines.filter { !$0.isEmpty && !$0.allSatisfy { $0 == "-" || $0 == "|" } }.joined(separator: " ")
        return flat.count > limit ? String(flat.prefix(limit - 1)) + "…" : flat
    }

    static func minutes(_ interval: TimeInterval) -> Int { Int(interval / 60) }

    static func parseISO(_ text: String?) -> Date? {
        guard let text else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    private struct Parts {
        var job: JobRecord?
        var live: LiveSessionRecord?
        var accounts: Set<String> = []
        var subagents: [String: SubagentRecord] = [:]

        mutating func add(job new: JobRecord, account: String) {
            accounts.insert(account)
            if let current = job, (parseISO(current.updatedAt) ?? .distantPast) >= (parseISO(new.updatedAt) ?? .distantPast) { return }
            job = new
        }

        mutating func add(live new: LiveSessionRecord, account: String) {
            accounts.insert(account)
            if let current = live, (current.updatedAt ?? 0) >= (new.updatedAt ?? 0) { return }
            live = new
        }
    }
}
