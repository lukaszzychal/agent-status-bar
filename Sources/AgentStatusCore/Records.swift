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

    public init(pid: Int? = nil, sessionId: String? = nil, cwd: String? = nil, kind: String? = nil, name: String? = nil,
                status: String? = nil, jobId: String? = nil, updatedAt: Double? = nil) {
        self.pid = pid; self.sessionId = sessionId; self.cwd = cwd; self.kind = kind; self.name = name
        self.status = status; self.jobId = jobId; self.updatedAt = updatedAt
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
    public var event: String?       // "needs_input" | "clear"
    public var message: String?
    public var at: Double?          // epoch seconds

    public init(sessionId: String? = nil, event: String? = nil, message: String? = nil, at: Double? = nil) {
        self.sessionId = sessionId; self.event = event; self.message = message; self.at = at
    }
}

/// Everything read from one Claude config dir (one account) in one pass.
public struct AccountSnapshot: Sendable {
    public var account: String
    public var live: [LiveSessionRecord]          // only processes that are still alive
    public var jobs: [JobRecord]
    public var subagents: [String: [SubagentRecord]]  // by session id

    public init(account: String, live: [LiveSessionRecord] = [], jobs: [JobRecord] = [],
                subagents: [String: [SubagentRecord]] = [:]) {
        self.account = account; self.live = live; self.jobs = jobs; self.subagents = subagents
    }
}
