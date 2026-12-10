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

    public static let defaultStaleAfter: TimeInterval = 30 * 60

    public init(retention: TimeInterval = 72 * 3600, staleAfter: TimeInterval = SessionAssembler.defaultStaleAfter) {
        self.retention = retention
        self.staleAfter = staleAfter
    }

    public func assemble(_ snapshots: [AccountSnapshot], hookEvents: [HookEventRecord] = [],
                         lastReplies: [String: String] = [:], usageLimits: [String: UsageLimitHit] = [:],
                         lastActivity: [String: Date] = [:],
                         titles: [String: TranscriptTitles] = [:], now: Date) -> [AgentSession] {
        var parts: [String: Parts] = [:]
        for snap in snapshots {
            for job in snap.jobs {
                guard let sid = job.sessionId else { continue }
                parts[sid, default: Parts()].add(job: job, account: snap.account)
            }
            for live in snap.live where live.spare != true {
                guard let sid = live.sessionId else { continue }
                parts[sid, default: Parts()].add(live: live, account: snap.account)
            }
            for desk in snap.desktop where desk.isArchived != true {
                guard let sid = desk.cliSessionId else { continue }
                parts[sid, default: Parts()].add(desktop: desk, account: snap.account)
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
            session(id: sid, parts: p, hook: hooks[sid], lastReply: lastReplies[sid], limit: usageLimits[sid],
                    activity: lastActivity[sid], titles: titles[sid], now: now)
        }
        .sorted(by: AgentSession.mostUrgentFirst)
    }

    /// Status, summary and note of one session, before it becomes an `AgentSession`.
    private struct Verdict {
        var status: SessionStatus
        var summary: String
        var note: SessionNote? = nil
    }

    private func session(id: String, parts p: Parts, hook: HookEventRecord?, lastReply: String?, limit: UsageLimitHit?,
                         activity: Date?, titles: TranscriptTitles?, now: Date) -> AgentSession? {
        let isAlive = p.live != nil
        let heartbeat = Self.heartbeat(p, hook: hook)
        // Claude Desktop keeps no process file we can read; its session counts as open while it is recent.
        let canWait = isAlive || (p.desktop != nil && now.timeIntervalSince(heartbeat) <= retention)
        // Last real message in the transcript; falls back to the heartbeat when there is none.
        let updatedAt = activity ?? heartbeat

        let limitResetsAt = limit.map(UsageLimit.resetsAt)
        let pausedByLimit = limitResetsAt.map { now < $0 } ?? false

        var verdict: Verdict
        if let job = p.job {
            verdict = jobVerdict(job, parts: p, hook: hook, heartbeat: heartbeat, expectSilence: pausedByLimit, now: now)
        } else if p.live == nil, let desk = p.desktop {
            verdict = desktopVerdict(desk, hook: hook, lastReply: lastReply, now: now)
        } else {
            verdict = Verdict(status: Self.status(forLiveStatus: p.live?.status), summary: lastReply ?? "")
        }
        // Only our hook can tell that a session waits on a permission prompt.
        if canWait, let hook, hook.kind == .needsInput, verdict.status != .error {
            verdict = hook.permission.map { Verdict(status: .needsInput, summary: $0, note: .permissionRequest) }
                ?? Verdict(status: .needsInput, summary: hook.message ?? verdict.summary)
        }
        // The limit message is the newest thing in the transcript (see the reader): while the account is
        // paused the card keeps its column with a note instead of the raw text; once the limit is over,
        // nothing will happen until the author resumes it, so it counts as finished.
        if let limitResetsAt {
            verdict = pausedByLimit
                ? Verdict(status: verdict.status, summary: "", note: .usageLimit(resetsAt: limitResetsAt))
                : Verdict(status: .done, summary: "", note: .usageLimitOver(resetAt: limitResetsAt))
        }

        if !isAlive, now.timeIntervalSince(updatedAt) > retention {
            // A job that asked a question and then lost its process is still worth seeing, but it is history
            // now: shown as finished (so it sleeps on the board and sends no reminders) instead of vanishing.
            guard p.job != nil, verdict.status == .needsInput else { return nil }
            verdict = Verdict(status: .done, summary: verdict.summary, note: .waitedProcessGone)
        }

        let cwd = p.job?.cwd ?? p.live?.cwd ?? p.desktop?.cwd
        return AgentSession(
            id: id,
            name: Self.name(id: id, parts: p, titles: titles, cwd: cwd),
            project: Self.projectName(cwd) ?? "",
            cwd: cwd,
            accounts: p.accounts.sorted(),
            kind: Self.kind(p),
            status: verdict.status,
            summary: Self.oneLine(verdict.summary),
            note: verdict.note,
            updatedAt: updatedAt,
            subagents: Self.subagents(p, parentStatus: verdict.status)
        )
    }

    /// When any file last changed. Claude rewrites job files without real activity, so this is only
    /// good for "is the process still there", not for "when did work happen".
    private static func heartbeat(_ p: Parts, hook: HookEventRecord?) -> Date {
        [p.job.flatMap { parseISO($0.updatedAt) },
         p.live?.updatedAt.map { Date(timeIntervalSince1970: $0 / 1000) },
         p.desktop?.lastActivityAt.map { Date(timeIntervalSince1970: $0 / 1000) },
         p.desktop != nil ? hook?.at.map { Date(timeIntervalSince1970: $0) } : nil]
            .compactMap { $0 }.max() ?? .distantPast
    }

    /// A background job (`jobs/<id>/state.json`).
    /// `expectSilence`: the account is paused by its usage limit, so a quiet job has not died.
    private func jobVerdict(_ job: JobRecord, parts p: Parts, hook: HookEventRecord?, heartbeat: Date, expectSilence: Bool,
                            now: Date) -> Verdict {
        let status = Self.status(forJobState: job.state)
        var verdict = Verdict(status: status, summary: (status == .done ? job.result : nil) ?? job.detail ?? "")
        // The job file lags behind: after the author answers, it can still say "blocked" while the
        // agent works again. A busy process (or a later "working" from our hook) wins; a real
        // permission prompt is caught by the hook check in `session`.
        let processBusy = Self.status(forLiveStatus: p.live?.status) == .running
        let hookWorkingLater = hook?.kind?.meansWorking == true
            && (hook?.at ?? 0) > (Self.parseISO(job.updatedAt)?.timeIntervalSince1970 ?? .infinity)
        if verdict.status == .needsInput, p.live != nil, processBusy || hookWorkingLater {
            verdict.status = .running
        }
        let silence = now.timeIntervalSince(heartbeat)
        if verdict.status == .running, p.live == nil, silence > staleAfter, !expectSilence {
            verdict.status = .error
            verdict.note = .noSignal(minutes: Int(silence / 60))
        }
        return verdict
    }

    /// A Claude Desktop session with no CLI process.
    private func desktopVerdict(_ desk: DesktopSessionRecord, hook: HookEventRecord?, lastReply: String?, now: Date) -> Verdict {
        var verdict = Verdict(status: Self.status(forDesktopCategory: desk.statusCategory),
                              summary: desk.statusDetail ?? lastReply ?? "")
        // The post-turn summary describes the previous turn; our hook knows a new one has started.
        if hook?.kind?.meansWorking == true, let at = hook?.at, now.timeIntervalSince1970 - at < staleAfter {
            verdict.status = .running
        }
        return verdict
    }

    private static func kind(_ p: Parts) -> SessionKind {
        if p.job != nil || p.live?.kind == "bg" { return .background }
        return p.live == nil && p.desktop != nil ? .desktop : .interactive
    }

    /// Unfinished subagents run while their parent is busy or asking, and count as done otherwise.
    private static func subagents(_ p: Parts, parentStatus: SessionStatus) -> [Subagent] {
        let parentActive = parentStatus == .running || parentStatus == .needsInput
        return p.subagents.values
            .map { r in
                Subagent(id: r.id, type: r.agentType ?? "agent", description: r.description ?? "",
                         status: r.finished == true ? .done : (parentActive ? .running : .done))
            }
            .sorted { $0.id < $1.id }
    }

    /// Each account keeps its own process file with its own name, and the account that did not start
    /// the session often has only a name derived from the folder ("portfolio360-f9"). The shared
    /// transcript knows the real title, so it ranks above any name that was not set by hand.
    private static func name(id: String, parts p: Parts, titles: TranscriptTitles?, cwd: String?) -> String {
        let shortId = String(id.prefix(8))
        func usable(_ name: String?) -> String? {
            guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, name != shortId, name != id
            else { return nil }
            return name
        }
        let byNewest = p.liveNames.sorted { ($0.nameSince ?? 0) > ($1.nameSince ?? 0) }
        let renamed = byNewest.first { $0.nameSource == "user" && usable($0.name) != nil }?.name
        let own = byNewest.first { $0.nameSource != "derived" && usable($0.name) != nil }?.name
        let derived = byNewest.first { usable($0.name) != nil }?.name
        let candidates: [String?] = [renamed, titles?.custom, titles?.agentName, p.job?.name, own, titles?.ai,
                                     p.desktop?.title, derived, projectName(cwd)]
        return candidates.lazy.compactMap(usable).first ?? shortId
    }

    public static func status(forJobState state: String?) -> SessionStatus {
        switch state?.lowercased() {
        case "blocked", "needs_input", "waiting": return .needsInput
        case "done", "completed", "finished": return .done
        case "failed", "error", "crashed", "killed": return .error
        default: return .running
        }
    }

    public static func status(forDesktopCategory category: String?) -> SessionStatus {
        switch category?.lowercased() {
        case "blocked": return .needsInput
        case "failed": return .error
        case "completed", "review_ready": return .done
        case "waiting": return .running   // waits on its own background work, not on the author
        default: return .done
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
        var desktop: DesktopSessionRecord?
        /// Every account's process file, not only the newest: each may carry a different name.
        var liveNames: [LiveSessionRecord] = []

        mutating func add(desktop new: DesktopSessionRecord, account: String) {
            accounts.insert(account)
            if let current = desktop, (current.lastActivityAt ?? 0) >= (new.lastActivityAt ?? 0) { return }
            desktop = new
        }

        mutating func add(job new: JobRecord, account: String) {
            accounts.insert(account)
            if let current = job, (parseISO(current.updatedAt) ?? .distantPast) >= (parseISO(new.updatedAt) ?? .distantPast) { return }
            job = new
        }

        mutating func add(live new: LiveSessionRecord, account: String) {
            accounts.insert(account)
            liveNames.append(new)
            if let current = live, (current.updatedAt ?? 0) >= (new.updatedAt ?? 0) { return }
            live = new
        }
    }
}
