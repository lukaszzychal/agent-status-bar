import Foundation
import AgentStatusCore

/// Where the cards the author moved by hand are kept, by session id: UserDefaults, so a restart
/// keeps them. The demo passes nil and keeps them in memory only.
struct BoardPlacements {
    private static let key = "boardPlacements"
    /// A session that never comes back should not keep its placement forever.
    static let maxAge: TimeInterval = 30 * 24 * 3600

    var defaults: UserDefaults? = .standard

    func load() -> [String: ManualPlacement] {
        guard let data = defaults?.data(forKey: Self.key) else { return [:] }
        do {
            return try JSONDecoder().decode([String: ManualPlacement].self, from: data)
        } catch {
            NSLog("board placements: \(error.localizedDescription)")
            return [:]
        }
    }

    func save(_ items: [String: ManualPlacement]) {
        guard let defaults else { return }
        do {
            defaults.set(try JSONEncoder().encode(items), forKey: Self.key)
        } catch {
            NSLog("board placements: \(error.localizedDescription)")
        }
    }

    /// Drops placements the sessions have moved past, and very old ones. A session missing from
    /// the reading keeps its placement: it can drop out of the reading window and come back.
    static func pruned(_ items: [String: ManualPlacement], sessions: [AgentSession], now: Date) -> [String: ManualPlacement] {
        let byId = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return items.filter { id, placement in
            if now.timeIntervalSince(placement.at) > maxAge { return false }
            guard let session = byId[id] else { return true }
            return !placement.isStale(for: session)
        }
    }
}
