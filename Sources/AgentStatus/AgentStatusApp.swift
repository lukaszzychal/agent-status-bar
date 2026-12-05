import SwiftUI
import AppKit
import AgentStatusCore

@main
struct AgentStatusApp: App {
    @NSApplicationDelegateAdaptor(MenuBarController.self) private var controller

    init() {
        if CommandLine.arguments.contains("--dump") { Self.dumpAndExit() }
    }

    /// `AgentStatus --dump`: prints what the app sees, for checking without the menu bar.
    static func dumpAndExit() -> Never {
        let config = AppConfig.load()
        let snap = ClaudeFilesReader(accounts: config.accounts).read()
        let sessions = SessionAssembler(retention: config.retentionHours * 3600)
            .assemble(snap.accounts, hookEvents: snap.hookEvents, lastReplies: snap.lastReplies, lastActivity: snap.lastActivity, titles: snap.titles, now: Date())
        print("accounts: " + config.accounts.map { "\($0.label)=\($0.dir)" }.joined(separator: ", "))
        for s in sessions {
            let lane = BoardLane.of(s, now: Date(), dormantAfter: (config.dormantAfterHours ?? 6) * 3600)
            let age = Int(Date().timeIntervalSince(s.updatedAt) / 60)
            print("[\(lane.rawValue), \(age) min] \(s.name) | \(s.project) | \(s.accounts.joined(separator: "+")) | \(s.kind.rawValue) | subagents: \(s.subagents.count)")
            if !s.summary.isEmpty { print("    \(s.summary.prefix(140))") }
        }
        exit(0)
    }

    /// The menu bar item and the board are AppKit (MenuBarController): SwiftUI's MenuBarExtra
    /// cannot choose its place, and on a notched MacBook with a full bar a new item lands under the notch.
    var body: some Scene {
        Settings { EmptyView() }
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
    /// Menu bar badge: "dot count" for each non-zero state (waiting, error, running), e.g. 🟡1 🔵2.
    /// With nothing waiting or running it falls back to a single dot (green = all done).
    static func badge(_ summary: MenuBarSummary) -> NSImage {
        let groups: [(SessionStatus, Int)] = [(.needsInput, summary.waitingCount), (.error, summary.errorCount),
                                              (.running, summary.runningCount)].filter { $0.1 > 0 }
        guard !groups.isEmpty else { return dot(summary.status) }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .regular) + 1, weight: .medium)
        let dotSize: CGFloat = 11, gap: CGFloat = 3, groupGap: CGFloat = 7, height: CGFloat = 18
        let texts = groups.map { NSAttributedString(string: "\($0.1)", attributes: [.font: font]) }
        let width = zip(groups, texts).reduce(CGFloat(0)) { $0 + dotSize + gap + ceil($1.1.size().width) } + groupGap * CGFloat(groups.count - 1)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for ((status, count), text) in zip(groups, texts) {
                let circle = NSBezierPath(ovalIn: NSRect(x: x + 0.5, y: (height - dotSize) / 2, width: dotSize - 1, height: dotSize - 1))
                NSColor(status.color).setFill()
                circle.fill()
                NSColor.black.withAlphaComponent(status == .needsInput ? 0.55 : 0.2).setStroke()
                circle.lineWidth = 1
                circle.stroke()
                x += dotSize + gap
                // labelColor resolves when the bar draws, so the digits follow a light or dark menu bar.
                let label = NSAttributedString(string: "\(count)", attributes: [.font: font, .foregroundColor: NSColor.labelColor])
                let size = label.size()
                label.draw(at: NSPoint(x: x, y: (height - size.height) / 2))
                x += ceil(text.size().width) + groupGap
            }
            return true
        }
        image.isTemplate = false
        return image
    }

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
