import Foundation

/// "07:30"; "24:00" is allowed as the end of a day.
public struct ClockTime: Comparable, Hashable, Sendable {
    public let hour: Int
    public let minute: Int

    public init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour) && (0...59).contains(minute) || (hour == 24 && minute == 0) else { return nil }
        self.hour = hour
        self.minute = minute
    }

    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
        self.init(hour: h, minute: m)
    }

    public var minutesOfDay: Int { hour * 60 + minute }
    public var text: String { String(format: "%02d:%02d", hour, minute) }

    public static func < (a: ClockTime, b: ClockTime) -> Bool { a.minutesOfDay < b.minutesOfDay }
}

/// Hours of one day when notifications may ring, e.g. "07:00-22:00". Outside them it is quiet.
public struct DayWindow: Equatable, Sendable {
    public let start: ClockTime
    public let end: ClockTime

    public init?(start: ClockTime, end: ClockTime) {
        guard start < end else { return nil }   // windows over midnight are not supported: split the days instead
        self.start = start
        self.end = end
    }

    /// "07:00-22:00"; "off" (or anything unreadable) gives nil.
    public init?(_ text: String) {
        let parts = text.split(separator: "-")
        guard parts.count == 2, let s = ClockTime(String(parts[0])), let e = ClockTime(String(parts[1])) else { return nil }
        self.init(start: s, end: e)
    }

    public var text: String { "\(start.text)-\(end.text)" }
}

public enum Weekday: String, CaseIterable, Codable, Sendable {
    case mon, tue, wed, thu, fri, sat, sun

    /// `Calendar.component(.weekday)` counts from Sunday = 1.
    public init(calendarWeekday: Int) {
        self = [.sun, .mon, .tue, .wed, .thu, .fri, .sat][(calendarWeekday - 1 + 7) % 7]
    }
}

/// After the author has ignored a waiting session for a while, remind less often.
/// The count restarts with each day's window.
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

/// When and how often to remind about sessions that wait for the author.
/// Stored in config.json as plain text so it stays editable by hand:
/// `"days": {"mon": "07:00-22:00", ..., "sun": "off"}`.
public struct ReminderSchedule: Codable, Equatable, Sendable {
    /// 0 turns repeated reminders off (the first notification still comes).
    public var intervalMinutes: Double = 10
    public var backoff: Backoff? = Backoff()
    /// Per weekday: "HH:MM-HH:MM" or "off" for a fully quiet day.
    public var days: [String: String] = Dictionary(uniqueKeysWithValues: Weekday.allCases.map { ($0.rawValue, ReminderSchedule.defaultWindowText) })

    public static let defaultWindowText = "07:00-22:00"

    /// Missing keys keep their defaults, so a hand-edited config with one field left out still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        intervalMinutes = (try? c.decodeIfPresent(Double.self, forKey: .intervalMinutes)) ?? 10
        backoff = (try? c.decodeIfPresent(Backoff.self, forKey: .backoff)) ?? nil
        if let d = try? c.decodeIfPresent([String: String].self, forKey: .days) { days = d }
    }

    public init(intervalMinutes: Double = 10, backoff: Backoff? = Backoff(), days: [String: String]? = nil) {
        self.intervalMinutes = intervalMinutes
        self.backoff = backoff
        if let days { self.days = days }
    }

    /// The window for a weekday. "off" means quiet all day; a typo falls back to the default
    /// rather than silencing a whole day by accident. A missing day uses the default too.
    public func window(for day: Weekday) -> DayWindow? {
        guard let text = days[day.rawValue]?.trimmingCharacters(in: .whitespaces) else { return DayWindow(Self.defaultWindowText) }
        if text.lowercased() == "off" { return nil }
        return DayWindow(text) ?? DayWindow(Self.defaultWindowText)
    }

    /// Today's window as dates, or nil on a quiet day.
    public func activeWindow(on date: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        guard let window = window(for: Weekday(calendarWeekday: calendar.component(.weekday, from: date))) else { return nil }
        let midnight = calendar.startOfDay(for: date)
        return (midnight.addingTimeInterval(TimeInterval(window.start.minutesOfDay * 60)),
                midnight.addingTimeInterval(TimeInterval(window.end.minutesOfDay * 60)))
    }

    public func isQuiet(at date: Date, calendar: Calendar) -> Bool {
        guard let w = activeWindow(on: date, calendar: calendar) else { return true }
        return date < w.start || date >= w.end
    }

    /// Time until the next reminder for a session waiting since `waitingSince`.
    /// nil when repeated reminders are off.
    public func reminderInterval(waitingSince: Date, now: Date, calendar: Calendar) -> TimeInterval? {
        guard intervalMinutes > 0 else { return nil }
        let base = intervalMinutes * 60
        guard let backoff, backoff.afterMinutes > 0, backoff.factor > 1 else { return base }
        // Waiting counts from the start of today's window, so yesterday's wait does not slow today.
        let from = max(waitingSince, activeWindow(on: now, calendar: calendar)?.start ?? waitingSince)
        let steps = floor(max(0, now.timeIntervalSince(from)) / (backoff.afterMinutes * 60))
        return min(base * pow(backoff.factor, steps), max(base, backoff.maxMinutes * 60))
    }
}
