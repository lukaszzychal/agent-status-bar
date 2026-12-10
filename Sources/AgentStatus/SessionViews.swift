import SwiftUI
import AppKit
import AgentStatusCore

struct StatusDot: View {
    let status: SessionStatus
    var size: CGFloat = 9

    var body: some View {
        Circle().fill(status.color)
            .overlay(Circle().strokeBorder(.black.opacity(status == .needsInput ? 0.45 : 0.15), lineWidth: 1))
            .frame(width: size, height: size)
            .accessibilityLabel(status.title)
    }
}

/// "project · konto2 · background · 5 min ago"
struct SessionMeta: View {
    let session: AgentSession

    var body: some View {
        let parts = [session.project, session.accounts.joined(separator: "+"),
                     session.kind.title, relative(session.updatedAt)]
        Text(parts.filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }
}

/// Actions shared by the popover rows and the board cards.
enum SessionActions {
    static func copyResumeCommand(_ s: AgentSession) {
        var cmd = "claude --resume \(shellQuote(s.id))"
        if let cwd = s.cwd { cmd = "cd \(shellQuote(cwd)) && " + cmd }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
    }

    static func openInTerminal(_ s: AgentSession) {
        guard let cwd = s.cwd else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", "Terminal", cwd]
        try? process.run()
    }

    static func revealInFinder(_ s: AgentSession) {
        guard let cwd = s.cwd else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: cwd))
    }

    private static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// A hand-made move offered in a card's menu, e.g. "Put to sleep".
struct LaneAction {
    let title: String
    let perform: () -> Void
}

struct SessionContextMenu: View {
    let session: AgentSession
    var laneAction: LaneAction?

    var body: some View {
        if let laneAction {
            Button(laneAction.title, action: laneAction.perform)
            Divider()
        }
        Button(tr("Kopiuj komendę wznowienia", "Copy resume command")) { SessionActions.copyResumeCommand(session) }
        Button(tr("Otwórz katalog w Terminalu", "Open folder in Terminal")) { SessionActions.openInTerminal(session) }
        Button(tr("Pokaż w Finderze", "Show in Finder")) { SessionActions.revealInFinder(session) }
    }
}

/// Subagents indented under their parent, each with its own dot.
struct SubagentList: View {
    let subagents: [Subagent]
    var limit = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(subagents.prefix(limit)) { sub in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    StatusDot(status: sub.status, size: 6)
                    Text(sub.type).font(.caption2.weight(.semibold))
                    Text(sub.description).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            if subagents.count > limit {
                Text(tr("+ \(subagents.count - limit) więcej", "+ \(subagents.count - limit) more")).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 1) }
    }
}

/// One line per account paused by its usage limit, e.g. "konto2: limit until 21:00 (3 sessions paused)".
struct PausedAccountsNote: View {
    @ObservedObject var store: StatusStore

    var body: some View {
        ForEach(store.pausedAccounts, id: \.account) { paused in
            Label {
                Text(tr("\(paused.account): limit do \(clockTime(paused.resetsAt)) (wstrzymane sesje: \(paused.sessions))",
                        "\(paused.account): limit until \(clockTime(paused.resetsAt)) (paused sessions: \(paused.sessions))"))
            } icon: {
                Image(systemName: "pause.circle.fill")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}
