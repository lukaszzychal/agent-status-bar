import Foundation

/// After the author has ignored a waiting session for a while, remind less often.
/// The count restarts whenever the author comes back.
public struct Backoff: Codable, Equatable, Sendable {
    /// Every this many minutes of waiting, the interval is multiplied by `factor`.
    public var afterMinutes: Double = 60
    public var factor: Double = 2
    /// The interval never grows beyond this.
    public var maxMinutes: Double = 60

    public init(afterMinutes: Double = 60, factor: Double = 2, maxMinutes: Double = 60) {
        self.afterMinutes = afterMinutes; self.factor = factor; self.maxMinutes = maxMinutes
    }
}

/// What happens while the author is away from the Mac.
public enum AwayMode: String, Codable, CaseIterable, Sendable {
    /// Keep reminding (on the phone), with backoff.
    case notify
    /// Ring nothing; one summary when the author is back.
    case quiet
}

/// How often to remind about waiting sessions, and what to do while the author is away.
/// No clock hours: shift work, days off and nights differ too much, so it follows activity.
public struct ReminderSchedule: Codable, Equatable, Sendable {
    /// 0 turns repeated reminders off (the first notification still comes).
    public var intervalMinutes: Double = 10
    public var backoff: Backoff? = Backoff()
    /// No input on the Mac and no prompt to Claude for this long = the author is away.
    public var awayAfterMinutes: Double = 30
    public var whenAway: AwayMode = .notify

    public init(intervalMinutes: Double = 10, backoff: Backoff? = Backoff(), awayAfterMinutes: Double = 30,
                whenAway: AwayMode = .notify) {
        self.intervalMinutes = intervalMinutes
        self.backoff = backoff
        self.awayAfterMinutes = awayAfterMinutes
        self.whenAway = whenAway
    }

    /// Missing keys keep their defaults, so a hand-edited config with one field left out still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        intervalMinutes = (try? c.decodeIfPresent(Double.self, forKey: .intervalMinutes)) ?? 10
        backoff = (try? c.decodeIfPresent(Backoff.self, forKey: .backoff)) ?? nil
        awayAfterMinutes = (try? c.decodeIfPresent(Double.self, forKey: .awayAfterMinutes)) ?? 30
        whenAway = (try? c.decodeIfPresent(AwayMode.self, forKey: .whenAway)) ?? .notify
    }

    /// Time until the next reminder for a session waiting since `waitingSince`;
    /// `countFrom` restarts the backoff (the moment the author came back). nil = repeats off.
    public func reminderInterval(waitingSince: Date, countFrom: Date?, now: Date) -> TimeInterval? {
        guard intervalMinutes > 0 else { return nil }
        let base = intervalMinutes * 60
        guard let backoff, backoff.afterMinutes > 0, backoff.factor > 1 else { return base }
        let from = max(waitingSince, countFrom ?? waitingSince)
        let steps = floor(max(0, now.timeIntervalSince(from)) / (backoff.afterMinutes * 60))
        return min(base * pow(backoff.factor, steps), max(base, backoff.maxMinutes * 60))
    }
}

/// Is the author around, and did they ask for silence? Filled in by the app on each refresh.
public struct Presence: Equatable, Sendable {
    /// Last keyboard or mouse input on the Mac, or prompt to Claude (from any device).
    public var lastActivity: Date?
    /// "Mute for 1 h / 8 h": silent until then.
    public var mutedUntil: Date?
    /// "Mute until I'm back": silent until activity newer than `mutedAt`.
    public var mutedUntilReturnSince: Date?

    public init(lastActivity: Date? = nil, mutedUntil: Date? = nil, mutedUntilReturnSince: Date? = nil) {
        self.lastActivity = lastActivity; self.mutedUntil = mutedUntil; self.mutedUntilReturnSince = mutedUntilReturnSince
    }

    public func isAway(now: Date, after minutes: Double) -> Bool {
        guard let lastActivity else { return true }
        return now.timeIntervalSince(lastActivity) >= minutes * 60
    }

    public func isMuted(now: Date) -> Bool {
        if let until = mutedUntil, now < until { return true }
        if let since = mutedUntilReturnSince { return (lastActivity ?? .distantPast) <= since }
        return false
    }
}
