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
            .accessibilityLabel(status.label)
    }
}

/// "project · konto2 · 5 min temu"
struct SessionMeta: View {
    let session: AgentSession

    var body: some View {
        let parts = [session.project, session.accounts.joined(separator: "+"),
                     session.kind.label, relative(session.updatedAt)]
        Text(parts.filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }
}

extension SessionKind {
    var label: String {
        switch self {
        case .background: return "w tle"
        case .interactive: return "terminal"
        case .desktop: return "Claude Desktop"
        }
    }
}

func relative(_ date: Date) -> String {
    guard date > .distantPast else { return "" }
    let f = RelativeDateTimeFormatter()
    f.locale = Locale(identifier: "pl_PL")
    f.unitsStyle = .short
    return f.localizedString(for: date, relativeTo: Date())
}

/// Actions shared by the popover rows and the board cards.
enum SessionActions {
    static func copyResumeCommand(_ s: AgentSession) {
        var cmd = "claude --resume \(s.id)"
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

struct SessionContextMenu: View {
    let session: AgentSession

    var body: some View {
        Button("Kopiuj komendę wznowienia") { SessionActions.copyResumeCommand(session) }
        Button("Otwórz katalog w Terminalu") { SessionActions.openInTerminal(session) }
        Button("Pokaż w Finderze") { SessionActions.revealInFinder(session) }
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
                Text("+ \(subagents.count - limit) więcej").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) { Rectangle().fill(.quaternary).frame(width: 1) }
    }
}
