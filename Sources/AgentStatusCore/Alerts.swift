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

/// What to send after one refresh.
public struct AlertPlan: Equatable, Sendable {
    public var changes: [StatusChange] = []
    /// Sent once when quiet hours end: everything that still needs the author.
    public var morningDigest: [AgentSession] = []

    public var isEmpty: Bool { changes.isEmpty && morningDigest.isEmpty }
}

/// Decides which changes become notifications. Keeps the previous statuses and reminder times,
/// so the caller only passes in the newest list of sessions.
public struct AlertPlanner: Sendable {
    public var schedule: ReminderSchedule
    public var calendar: Calendar

    private var previous: [String: SessionStatus]?
    private var waitingSince: [String: Date] = [:]
    private var lastAnnounced: [String: Date] = [:]
    private var wasQuiet: Bool?

    public init(schedule: ReminderSchedule = ReminderSchedule(), calendar: Calendar = .current) {
        self.schedule = schedule
        self.calendar = calendar
    }

    /// The first call only records the state: starting the app must not replay old events.
    public mutating func plan(_ sessions: [AgentSession], now: Date) -> AlertPlan {
        let quiet = schedule.isQuiet(at: now, calendar: calendar)
        defer {
            previous = Dictionary(sessions.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
            let waiting = Set(sessions.filter { $0.status == .needsInput }.map(\.id))
            lastAnnounced = lastAnnounced.filter { waiting.contains($0.key) }
            waitingSince = waitingSince.filter { waiting.contains($0.key) }
            wasQuiet = quiet
        }
        for s in sessions where s.status == .needsInput && waitingSince[s.id] == nil {
            waitingSince[s.id] = previous == nil ? s.updatedAt : now
        }
        guard let previous else {
            for s in sessions where s.status == .needsInput { lastAnnounced[s.id] = now }
            return AlertPlan()
        }

        // Quiet hours: remember what happened, ring nothing.
        if quiet { return AlertPlan() }

        var plan = AlertPlan()
        if wasQuiet == true {
            plan.morningDigest = sessions.filter { $0.status.needsAttention }
            for s in plan.morningDigest where s.status == .needsInput { lastAnnounced[s.id] = now }
            return plan
        }

        for s in sessions {
            let before = previous[s.id]
            if before != s.status, s.status != .running {
                // A brand-new session that is already done is just history, not news.
                if before == nil, s.status == .done { continue }
                plan.changes.append(StatusChange(session: s, from: before, to: s.status))
                if s.status == .needsInput { lastAnnounced[s.id] = now }
            } else if s.status == .needsInput,
                      let since = waitingSince[s.id],
                      let interval = schedule.reminderInterval(waitingSince: since, now: now, calendar: calendar) {
                // Waiting since before the app saw it (or since the night): remind from now on.
                let last = lastAnnounced[s.id] ?? .distantPast
                if now.timeIntervalSince(last) >= interval {
                    plan.changes.append(StatusChange(session: s, from: before, to: s.status, isReminder: true))
                    lastAnnounced[s.id] = now
                }
            }
        }
        return plan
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
