import Foundation

// Raw shapes of the files Claude Code writes. Every field is optional on purpose:
// these formats are internal to Claude Code and may change between versions.

/// `<config>/sessions/<pid>.json`: one per running Claude process (interactive or background).
public struct LiveSessionRecord: Decodable, Equatable, Sendable {
    public var pid: Int?
    public var sessionId: String?
    public var cwd: String?
    public var kind: String?        // "interactive" | "bg"
    public var name: String?
    public var status: String?      // "busy" | "idle" | ...
    public var jobId: String?
    public var updatedAt: Double?   // epoch milliseconds
    public var nameSource: String?  // "user" (renamed by the author) | "auto" | "derived" (from the folder) | nil
    public var nameSince: Double?   // epoch milliseconds
    public var spare: Bool?         // a pre-started process waiting to become a session, not a session yet

    public init(pid: Int? = nil, sessionId: String? = nil, cwd: String? = nil, kind: String? = nil, name: String? = nil,
                status: String? = nil, jobId: String? = nil, updatedAt: Double? = nil,
                nameSource: String? = nil, nameSince: Double? = nil, spare: Bool? = nil) {
        self.pid = pid; self.sessionId = sessionId; self.cwd = cwd; self.kind = kind; self.name = name
        self.status = status; self.jobId = jobId; self.updatedAt = updatedAt
        self.nameSource = nameSource; self.nameSince = nameSince; self.spare = spare
    }
}

/// Title records Claude appends to a session transcript. The transcript lives in the shared
/// `projects/` dir, so unlike the per-account process files it has the same title for every account.
public struct TranscriptTitles: Equatable, Sendable {
    public var custom: String?      // "custom-title": set by the author (/rename)
    public var agentName: String?   // "agent-name"
    public var ai: String?          // "ai-title": generated from the conversation

    public init(custom: String? = nil, agentName: String? = nil, ai: String? = nil) {
        self.custom = custom; self.agentName = agentName; self.ai = ai
    }

    /// Takes one transcript line; later lines overwrite earlier ones.
    public mutating func apply(line: String) {
        guard line.contains("-title\"") || line.contains("\"agent-name\""),
              let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return }
        func text(_ key: String) -> String? {
            (obj[key] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }
        switch obj["type"] as? String {
        case "custom-title": custom = text("customTitle") ?? custom
        case "agent-name": agentName = text("agentName") ?? agentName
        case "ai-title": ai = text("aiTitle") ?? ai
        default: break
        }
    }
}

/// `<config>/jobs/<id>/state.json`: a background job, kept after the process ends.
public struct JobRecord: Decodable, Equatable, Sendable {
    public var state: String?       // "working" | "blocked" | "done" | "failed" ...
    public var detail: String?
    public var name: String?
    public var sessionId: String?
    public var cwd: String?
    public var updatedAt: String?   // ISO 8601
    public var result: String?

    enum CodingKeys: String, CodingKey { case state, detail, name, sessionId, cwd, updatedAt, output }
    enum OutputKeys: String, CodingKey { case result }

    public init(state: String? = nil, detail: String? = nil, name: String? = nil, sessionId: String? = nil,
                cwd: String? = nil, updatedAt: String? = nil, result: String? = nil) {
        self.state = state; self.detail = detail; self.name = name; self.sessionId = sessionId
        self.cwd = cwd; self.updatedAt = updatedAt; self.result = result
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = try? c.decodeIfPresent(String.self, forKey: .state)
        detail = try? c.decodeIfPresent(String.self, forKey: .detail)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        sessionId = try? c.decodeIfPresent(String.self, forKey: .sessionId)
        cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
        // `output` is null, a plain string or {"result": "..."} depending on version.
        if let text = try? c.decodeIfPresent(String.self, forKey: .output) {
            result = text
        } else if let out = try? c.nestedContainer(keyedBy: OutputKeys.self, forKey: .output) {
            result = try? out.decodeIfPresent(String.self, forKey: .result)
        }
    }
}

/// `<projects>/<project>/<sessionId>/subagents/agent-*.meta.json`.
public struct SubagentRecord: Decodable, Equatable, Sendable {
    public var id: String = ""      // filled from the file name by the reader
    public var agentType: String?
    public var description: String?
    public var finished: Bool?

    enum CodingKeys: String, CodingKey { case agentType, description, finished }

    public init(id: String, agentType: String? = nil, description: String? = nil, finished: Bool? = nil) {
        self.id = id; self.agentType = agentType; self.description = description; self.finished = finished
    }
}

/// `~/.agent-status/events/<sessionId>.json`, written by our own hook (scripts/hooks).
/// Lets interactive sessions report "waiting for permission", which Claude Code does not store anywhere.
public struct HookEventRecord: Decodable, Equatable, Sendable {
    public var sessionId: String?
    public var event: String?       // raw name, see `kind`; unknown names (e.g. "clear" from old hooks) are ignored
    public var message: String?
    /// Permission prompts only: tool and target, e.g. "Bash: npm test" (hook versions from 2026-12).
    public var permission: String?
    public var at: Double?          // epoch seconds

    public init(sessionId: String? = nil, event: String? = nil, message: String? = nil, permission: String? = nil,
                at: Double? = nil) {
        self.sessionId = sessionId; self.event = event; self.message = message; self.permission = permission; self.at = at
    }

    public var kind: HookEvent? { event.flatMap(HookEvent.init(rawValue:)) }
}

/// What our hook (scripts/hooks/agent-status-hook.sh) writes for each Claude event.
public enum HookEvent: String, Sendable {
    case needsInput = "needs_input"
    case working
    /// The author sent a prompt: they are active, and the agent starts working.
    case prompt
    case idle

    public var meansWorking: Bool { self == .working || self == .prompt }
}

/// Claude Desktop (Code tab): `~/Library/Application Support/Claude/claude-code-sessions/*/*/local_*.json`.
/// The app writes a post-turn summary with its own status category after every turn.
public struct DesktopSessionRecord: Decodable, Equatable, Sendable {
    public var cliSessionId: String?
    public var title: String?
    public var cwd: String?
    public var lastActivityAt: Double?   // epoch milliseconds
    public var isArchived: Bool?
    public var statusCategory: String?   // blocked | waiting | completed | review_ready | failed
    public var statusDetail: String?

    enum CodingKeys: String, CodingKey { case cliSessionId, title, cwd, lastActivityAt, isArchived, postTurnSummary }
    enum SummaryKeys: String, CodingKey { case status_category, status_detail }

    public init(cliSessionId: String? = nil, title: String? = nil, cwd: String? = nil, lastActivityAt: Double? = nil,
                isArchived: Bool? = nil, statusCategory: String? = nil, statusDetail: String? = nil) {
        self.cliSessionId = cliSessionId; self.title = title; self.cwd = cwd; self.lastActivityAt = lastActivityAt
        self.isArchived = isArchived; self.statusCategory = statusCategory; self.statusDetail = statusDetail
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cliSessionId = try? c.decodeIfPresent(String.self, forKey: .cliSessionId)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
        lastActivityAt = try? c.decodeIfPresent(Double.self, forKey: .lastActivityAt)
        isArchived = try? c.decodeIfPresent(Bool.self, forKey: .isArchived)
        if let summary = try? c.nestedContainer(keyedBy: SummaryKeys.self, forKey: .postTurnSummary) {
            statusCategory = try? summary.decodeIfPresent(String.self, forKey: .status_category)
            statusDetail = try? summary.decodeIfPresent(String.self, forKey: .status_detail)
        }
    }
}

/// Everything read from one Claude config dir (one account) in one pass.
public struct AccountSnapshot: Sendable {
    public var account: String
    public var live: [LiveSessionRecord]          // only processes that are still alive
    public var jobs: [JobRecord]
    public var subagents: [String: [SubagentRecord]]  // by session id
    public var desktop: [DesktopSessionRecord]

    public init(account: String, live: [LiveSessionRecord] = [], jobs: [JobRecord] = [],
                subagents: [String: [SubagentRecord]] = [:], desktop: [DesktopSessionRecord] = []) {
        self.account = account; self.live = live; self.jobs = jobs; self.subagents = subagents; self.desktop = desktop
    }
}
