import Foundation
import AgentStatusCore

/// The author's mute, kept in UserDefaults so it survives a restart. Expired mutes are forgotten,
/// so the popover does not keep showing them.
struct MuteSettings {
    private enum Key {
        static let until = "mutedUntil"
        static let untilReturnSince = "mutedUntilReturnSince"
    }

    var defaults: UserDefaults = .standard

    /// nil hours = until the author is back. A minute of grace, so the click itself (and moving
    /// away from the Mac) does not count as coming back.
    func mute(hours: Double?, now: Date = Date()) {
        if let hours {
            defaults.set(now.addingTimeInterval(hours * 3600), forKey: Key.until)
        } else {
            defaults.set(now.addingTimeInterval(60), forKey: Key.untilReturnSince)
        }
    }

    func unmute() {
        defaults.removeObject(forKey: Key.until)
        defaults.removeObject(forKey: Key.untilReturnSince)
    }

    /// The author's presence now: last activity plus the mutes still in force.
    func presence(lastActivity: Date?, now: Date) -> Presence {
        var until = defaults.object(forKey: Key.until) as? Date
        var since = defaults.object(forKey: Key.untilReturnSince) as? Date
        if let u = until, u <= now { defaults.removeObject(forKey: Key.until); until = nil }
        if let s = since, let lastActivity, lastActivity > s { defaults.removeObject(forKey: Key.untilReturnSince); since = nil }
        return Presence(lastActivity: lastActivity, mutedUntil: until, mutedUntilReturnSince: since)
    }
}
