import SwiftUI
import AppKit
import AgentStatusCore

@main
struct AgentStatusApp: App {
    @StateObject private var store = StatusStore()

    init() {
        if CommandLine.arguments.contains("--dump") { Self.dumpAndExit() }
    }

    /// `AgentStatus --dump`: prints what the app sees, for checking without the menu bar.
    static func dumpAndExit() -> Never {
        let config = AppConfig.load()
        let snap = ClaudeFilesReader(accounts: config.accounts).read()
        let sessions = SessionAssembler(retention: config.retentionHours * 3600)
            .assemble(snap.accounts, hookEvents: snap.hookEvents, lastReplies: snap.lastReplies, now: Date())
        print("accounts: " + config.accounts.map { "\($0.label)=\($0.dir)" }.joined(separator: ", "))
        for s in sessions {
            print("[\(s.status.rawValue)] \(s.name) | \(s.project) | \(s.accounts.joined(separator: "+")) | \(s.kind.rawValue) | subagents: \(s.subagents.count)")
            if !s.summary.isEmpty { print("    \(s.summary.prefix(140))") }
        }
        exit(0)
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store)
        } label: {
            MenuBarLabel(summary: store.summary)
        }
        .menuBarExtraStyle(.window)

        Window("Tablica agentów", id: "board") {
            BoardView(store: store)
        }
        .defaultSize(width: 1180, height: 680)
    }
}

/// One coloured dot for the most urgent state; a number only when something needs the author.
struct MenuBarLabel: View {
    let summary: MenuBarSummary

    var body: some View {
        HStack(spacing: 3) {
            Image(nsImage: Self.dot(summary.status))
            if summary.attentionCount > 0 {
                Text("\(summary.attentionCount)").monospacedDigit()
            }
        }
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let status = summary.status else { return "Agenci: brak sesji" }
        return "Agenci: \(status.label), wymaga uwagi: \(summary.attentionCount)"
    }

    /// Menu bar images are tinted monochrome unless they are non-template bitmaps.
    static func dot(_ status: SessionStatus?) -> NSImage {
        let size = NSSize(width: 13, height: 13)
        let image = NSImage(size: size, flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
            if let status {
                NSColor(status.color).setFill()
                circle.fill()
            } else {
                NSColor.secondaryLabelColor.setStroke()
                circle.lineWidth = 1.5
                circle.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension SessionStatus {
    var color: Color {
        switch self {
        case .needsInput: return .orange
        case .error: return .red
        case .running: return .blue
        case .done: return .green
        }
    }
}
