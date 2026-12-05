import Foundation

/// A status change worth telling the author about.
public struct StatusChange: Equatable, Sendable {
    public let session: AgentSession
    public let from: SessionStatus?
    public let to: SessionStatus
    public let isReminder: Bool

    public init(session: AgentSession, from: SessionStatus?, to: SessionStatus, isReminder: Bool = false) {
        self.session = session; self.from = from; self.to = to; self.isReminder = isReminder
    }
}

/// Decides which changes become notifications. Keeps the previous statuses and reminder times,
/// so the caller only passes in the newest list of sessions.
public struct AlertPlanner: Sendable {
    /// How often a session still waiting for the author is announced again. nil = never.
    public var reminderInterval: TimeInterval?

    private var previous: [String: SessionStatus]?
    private var lastAnnounced: [String: Date] = [:]

    public init(reminderInterval: TimeInterval? = 5 * 60) {
        self.reminderInterval = reminderInterval
    }

    /// The first call only records the state: starting the app must not replay old events.
    public mutating func changes(in sessions: [AgentSession], now: Date) -> [StatusChange] {
        defer {
            previous = Dictionary(sessions.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
            lastAnnounced = lastAnnounced.filter { id, _ in sessions.contains { $0.id == id && $0.status == .needsInput } }
        }
        guard let previous else {
            for s in sessions where s.status == .needsInput { lastAnnounced[s.id] = now }
            return []
        }

        var result: [StatusChange] = []
        for s in sessions {
            let before = previous[s.id]
            if before != s.status, s.status != .running {
                // A brand-new session that is already done is just history, not news.
                if before == nil, s.status == .done { continue }
                result.append(StatusChange(session: s, from: before, to: s.status))
                if s.status == .needsInput { lastAnnounced[s.id] = now }
            } else if s.status == .needsInput, let interval = reminderInterval,
                      let last = lastAnnounced[s.id], now.timeIntervalSince(last) >= interval {
                result.append(StatusChange(session: s, from: before, to: s.status, isReminder: true))
                lastAnnounced[s.id] = now
            }
        }
        return result
    }
}

/// Board columns. "Dormant" holds finished sessions nobody touched for a while, so "done"
/// shows only recent results. Waiting and failed sessions never go dormant: they need the author.
public enum BoardLane: String, CaseIterable, Sendable {
    case running, needsInput, done, error, dormant

    public static func of(_ session: AgentSession, now: Date, dormantAfter: TimeInterval) -> BoardLane {
        switch session.status {
        case .running: return .running
        case .needsInput: return .needsInput
        case .error: return .error
        case .done: return now.timeIntervalSince(session.updatedAt) > dormantAfter ? .dormant : .done
        }
    }
}

/// What the menu bar icon shows.
public struct MenuBarSummary: Equatable, Sendable {
    /// Most urgent status among the sessions, nil when there are none.
    public let status: SessionStatus?
    /// Sessions that need the author (waiting or failed). The icon shows a number only when > 0.
    public let attentionCount: Int
    public let waitingCount: Int
    public let errorCount: Int
    public let runningCount: Int

    public init(_ sessions: [AgentSession]) {
        status = sessions.min { $0.status.urgency < $1.status.urgency }?.status
        attentionCount = sessions.filter { $0.status.needsAttention }.count
        waitingCount = sessions.filter { $0.status == .needsInput }.count
        errorCount = sessions.filter { $0.status == .error }.count
        runningCount = sessions.filter { $0.status == .running }.count
    }
}
