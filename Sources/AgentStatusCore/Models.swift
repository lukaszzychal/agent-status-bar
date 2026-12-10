import Foundation

/// What a session needs from the author right now. Order of `urgency` drives the menu bar dot.
public enum SessionStatus: String, Codable, CaseIterable, Sendable {
    case needsInput
    case error
    case running
    case done

    /// Lower number = more urgent.
    public var urgency: Int {
        switch self {
        case .needsInput: return 0
        case .error: return 1
        case .running: return 2
        case .done: return 3
        }
    }

    /// Statuses that mean "the author should look at this".
    public var needsAttention: Bool { self == .needsInput || self == .error }
}

/// Why a session got its status, when the summary alone would not say it. The app words it
/// in the author's language; the core keeps no UI text.
public enum SessionNote: Equatable, Sendable {
    /// A background job says "working", but nothing was heard from it for this long.
    case noSignal(minutes: Int)
    /// It waited for the author, then its process ended; kept as history, without reminders.
    case waitedProcessGone
    /// Waits on a permission prompt; the summary names the tool and its target.
    case permissionRequest
    /// The account hit its usage limit; the session continues only after the reset.
    case usageLimit(resetsAt: Date)
    /// Stopped on a limit that is over now; it waits to be resumed.
    case usageLimitOver(resetAt: Date)
}

public enum SessionKind: String, Codable, Sendable {
    case background
    case interactive
    case desktop
}

public struct Subagent: Identifiable, Equatable, Sendable {
    public let id: String
    public let type: String
    public let description: String
    public let status: SessionStatus

    public init(id: String, type: String, description: String, status: SessionStatus) {
        self.id = id
        self.type = type
        self.description = description
        self.status = status
    }
}

public struct AgentSession: Identifiable, Equatable, Sendable {
    public let id: String          // Claude session id; shared by both accounts, so it is the dedupe key
    public let name: String
    public let project: String
    public let cwd: String?
    public let accounts: [String]  // config dirs that know this session, e.g. ["konto1", "konto2"]
    public let kind: SessionKind
    public let status: SessionStatus
    public let summary: String     // what it does now, or the result line when finished
    public let note: SessionNote?
    public let updatedAt: Date
    public let subagents: [Subagent]

    public init(id: String, name: String, project: String, cwd: String?, accounts: [String], kind: SessionKind,
                status: SessionStatus, summary: String, note: SessionNote? = nil, updatedAt: Date, subagents: [Subagent]) {
        self.id = id
        self.name = name
        self.project = project
        self.cwd = cwd
        self.accounts = accounts
        self.kind = kind
        self.status = status
        self.summary = summary
        self.note = note
        self.updatedAt = updatedAt
        self.subagents = subagents
    }

    /// Order of every list: what needs the author first, then the newest.
    public static func mostUrgentFirst(_ a: AgentSession, _ b: AgentSession) -> Bool {
        a.status.urgency != b.status.urgency ? a.status.urgency < b.status.urgency : a.updatedAt > b.updatedAt
    }
}
