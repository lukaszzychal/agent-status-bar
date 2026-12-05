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
            .assemble(snap.accounts, hookEvents: snap.hookEvents, lastReplies: snap.lastReplies, lastActivity: snap.lastActivity, now: Date())
        print("accounts: " + config.accounts.map { "\($0.label)=\($0.dir)" }.joined(separator: ", "))
        for s in sessions {
            let lane = BoardLane.of(s, now: Date(), dormantAfter: (config.dormantAfterHours ?? 6) * 3600)
            let age = Int(Date().timeIntervalSince(s.updatedAt) / 60)
            print("[\(lane.rawValue), \(age) min] \(s.name) | \(s.project) | \(s.accounts.joined(separator: "+")) | \(s.kind.rawValue) | subagents: \(s.subagents.count)")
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
                // A dark ring keeps the yellow dot readable on light and blue menu bars.
                NSColor.black.withAlphaComponent(status == .needsInput ? 0.55 : 0.2).setStroke()
                circle.lineWidth = 1
                circle.stroke()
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

/// Colours the author can change in config.json (`needsInputColor`, e.g. "#FF2D92").
enum Palette {
    static var needsInput = Color(hex: "#FFD60A")!   // yellow: the orange was hard to see on the menu bar
}

extension Color {
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

extension SessionStatus {
    var color: Color {
        switch self {
        case .needsInput: return Palette.needsInput
        case .error: return .red
        case .running: return .blue
        case .done: return .green
        }
    }
}
