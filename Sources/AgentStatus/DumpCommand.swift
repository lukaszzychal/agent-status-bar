import Foundation
import AgentStatusCore

/// `AgentStatus --dump`: prints what the app sees, for checking without the menu bar.
enum DumpCommand {
    static func run() -> Never {
        let config = AppConfig.load()
        let now = Date()
        let reading = ClaudeFilesSource(config: config).read(now: now)
        print("accounts: " + config.accounts.map { "\($0.label)=\($0.dir)" }.joined(separator: ", "))
        print("permission hook installed: \(reading.hookInstalled)")
        for s in reading.sessions {
            let lane = BoardLane.of(s, now: now, dormantAfter: config.dormantAfter)
            let age = Int(now.timeIntervalSince(s.updatedAt) / 60)
            print("[\(lane.rawValue), \(age) min] \(s.name) | \(s.project) | \(s.accounts.joined(separator: "+")) | \(s.kind.rawValue) | subagents: \(s.subagents.count)")
            if !s.displaySummary.isEmpty { print("    \(s.displaySummary.prefix(140))") }
        }
        exit(0)
    }
}
