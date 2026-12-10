import Foundation
import AgentStatusCore

/// One look at the sessions, made off the main thread.
struct SessionReading: Sendable {
    var sessions: [AgentSession]
    /// Newest prompt the author sent to any session, from any device (counts as activity).
    var lastPrompt: Date?
    /// Without our hook, permission prompts stay invisible (Claude keeps saying "working").
    var hookInstalled: Bool
}

/// Where sessions come from: Claude's files, or made-up ones for the demo.
protocol SessionSource: Sendable {
    func read(now: Date) -> SessionReading
}

/// The real source: Claude Code's files of every configured account, plus our hook's events.
struct ClaudeFilesSource: SessionSource {
    let accounts: [AccountConfig]
    private let reader: ClaudeFilesReader
    private let assembler: SessionAssembler

    init(config: AppConfig) {
        accounts = config.accounts
        reader = ClaudeFilesReader(accounts: config.accounts)
        assembler = SessionAssembler(retention: config.retentionHours * 3600)
    }

    func read(now: Date) -> SessionReading {
        let snap = reader.read()
        let sessions = assembler.assemble(snap.accounts, hookEvents: snap.hookEvents, lastReplies: snap.lastReplies,
                                          usageLimits: snap.usageLimits, lastActivity: snap.lastActivity, titles: snap.titles, now: now)
        return SessionReading(sessions: sessions, lastPrompt: snap.lastPrompt, hookInstalled: hookInstalled())
    }

    private func hookInstalled() -> Bool {
        let hook = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-status/agent-status-hook.sh").path
        return accounts.contains { account in
            let settings = URL(fileURLWithPath: account.dir.expandingTilde).appendingPathComponent("settings.json")
            return (try? String(contentsOf: settings, encoding: .utf8))?.contains(hook) == true
        }
    }
}
