import Foundation

/// Claude wrote a usage-limit error ("You've hit your 5-hour limit · resets 9pm (Europe/Warsaw)")
/// as the session's newest message: the account is paused until the reset.
public struct UsageLimitHit: Equatable, Sendable {
    public let at: Date
    public let message: String

    public init(at: Date, message: String) {
        self.at = at; self.message = message
    }
}

public enum UsageLimit {
    /// When the message names no reset time we can read: the length of the shortest limit window.
    public static let fallbackDuration: TimeInterval = 5 * 3600

    public static func resetsAt(_ hit: UsageLimitHit) -> Date {
        resetTime(in: hit.message, after: hit.at) ?? hit.at.addingTimeInterval(fallbackDuration)
    }

    /// Reads "resets 9pm", "resets 1:30am" or "resets Dec 12, 3pm", with an optional "(Time/Zone)".
    /// Without a date it is the first such time after the hit.
    public static func resetTime(in message: String, after hit: Date) -> Date? {
        let pattern = #"resets\s+(?:at\s+)?(?:([A-Za-z]{3})[a-z]*\.?\s+(\d{1,2}),?\s+(?:at\s+)?)?(\d{1,2})(?::(\d{2}))?\s*([ap]m)(?:\s*\(([^)]+)\))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: message, range: NSRange(message.startIndex..., in: message)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: message).map { String(message[$0]) } }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = group(6).flatMap(TimeZone.init(identifier:)) ?? .current
        guard let hour12 = group(3).flatMap(Int.init), (1...12).contains(hour12) else { return nil }
        let hour = hour12 % 12 + (group(5)?.lowercased() == "pm" ? 12 : 0)
        let minute = group(4).flatMap(Int.init) ?? 0

        if let monthName = group(1), let day = group(2).flatMap(Int.init) {
            let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
            guard let month = months.firstIndex(of: monthName.lowercased()).map({ $0 + 1 }) else { return nil }
            let year = calendar.component(.year, from: hit)
            for y in [year, year + 1] {
                if let date = calendar.date(from: DateComponents(year: y, month: month, day: day, hour: hour, minute: minute)),
                   date > hit { return date }
            }
            return nil
        }
        return calendar.nextDate(after: hit, matching: DateComponents(hour: hour, minute: minute, second: 0),
                                 matchingPolicy: .nextTime)
    }
}

/// What the author hears about limits: once per account when it hits one, and once when it is over.
public enum UsageLimitEvent: Equatable, Sendable {
    case reached(account: String, resetsAt: Date, sessions: Int)
    case lifted(account: String, sessions: Int)
}

/// Turns per-session limit notes into per-account notices. The first look only records the state,
/// like the alert planner: starting the app must not replay old news.
public struct UsageLimitWatch: Sendable {
    private var paused: [String: Date]?

    public init() {}

    public mutating func update(_ sessions: [AgentSession]) -> [UsageLimitEvent] {
        let current = Self.pausedAccounts(sessions)
        defer { paused = current.mapValues(\.resetsAt) }
        guard let before = paused else { return [] }
        var events: [UsageLimitEvent] = []
        for (account, limit) in current.sorted(by: { $0.key < $1.key }) where before[account] == nil {
            events.append(.reached(account: account, resetsAt: limit.resetsAt, sessions: limit.sessions))
        }
        for account in before.keys.sorted() where current[account] == nil {
            let waiting = sessions.filter {
                if case .usageLimitOver = $0.note { return $0.limitAccount == account }
                return false
            }
            events.append(.lifted(account: account, sessions: waiting.count))
        }
        return events
    }

    /// Single accounts paused right now. A session both accounts know names both; each is counted once.
    public static func pausedAccountNames(_ sessions: [AgentSession]) -> Set<String> {
        Set(sessions.filter(\.isPausedByLimit).flatMap(\.accounts))
    }

    /// Accounts paused right now, with the latest reset among their sessions.
    public static func pausedAccounts(_ sessions: [AgentSession]) -> [String: (resetsAt: Date, sessions: Int)] {
        var result: [String: (resetsAt: Date, sessions: Int)] = [:]
        for s in sessions {
            guard case .usageLimit(let resetsAt) = s.note else { continue }
            let old = result[s.limitAccount]
            result[s.limitAccount] = (max(old?.resetsAt ?? resetsAt, resetsAt), (old?.sessions ?? 0) + 1)
        }
        return result
    }
}

extension AgentSession {
    /// The limit belongs to an account; a session both accounts know is shown under both names.
    public var limitAccount: String { accounts.joined(separator: " + ") }

    /// Stopped by the limit right now: nothing to do but wait, so it asks for no attention.
    public var isPausedByLimit: Bool {
        if case .usageLimit = note { return true }
        return false
    }

    /// Paused now, or stopped by a limit that is already over (news about it comes per account).
    public var isAffectedByLimit: Bool {
        switch note {
        case .usageLimit, .usageLimitOver: return true
        default: return false
        }
    }
}
