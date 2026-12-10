import AppKit
import AgentStatusCore

/// The menu bar image: "dot count" for each non-zero state (waiting, error, running), e.g. 🟡1 🔵2,
/// then a grey pause sign when an account is paused by its usage limit (with the number of such
/// accounts when there is more than one account). With nothing of that it falls back to a single dot
/// (green = all done). Menu bar images are tinted monochrome unless they are non-template bitmaps.
enum MenuBarBadge {
    /// Accounts paused by their usage limit; `count` is nil for a single-account setup, where a number says nothing.
    struct LimitSign: Equatable {
        let count: Int?
    }

    private enum Mark {
        case status(SessionStatus)
        case limit
    }

    static func image(_ summary: MenuBarSummary, limit: LimitSign? = nil) -> NSImage {
        var groups: [(Mark, String)] = [(SessionStatus.needsInput, summary.waitingCount), (.error, summary.errorCount),
                                        (.running, summary.runningCount)]
            .filter { $0.1 > 0 }.map { (.status($0.0), "\($0.1)") }
        if let limit { groups.append((.limit, limit.count.map { "\($0)" } ?? "")) }
        guard !groups.isEmpty else { return dot(summary.status) }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .regular) + 1, weight: .medium)
        let dotSize: CGFloat = 11, gap: CGFloat = 3, groupGap: CGFloat = 7, height: CGFloat = 18
        // labelColor resolves when the bar draws, so the digits follow a light or dark menu bar.
        let labels = groups.map { NSAttributedString(string: $0.1, attributes: [.font: font, .foregroundColor: NSColor.labelColor]) }
        let widths = labels.map { $0.length == 0 ? dotSize : dotSize + gap + ceil($0.size().width) }
        let width = widths.reduce(0, +) + groupGap * CGFloat(groups.count - 1)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (((mark, _), label), groupWidth) in zip(zip(groups, labels), widths) {
                let rect = NSRect(x: x + 0.5, y: (height - dotSize) / 2, width: dotSize - 1, height: dotSize - 1)
                switch mark {
                case .status(let status): drawDot(status, in: rect)
                case .limit: drawPause(in: rect)
                }
                if label.length > 0 {
                    let size = label.size()
                    label.draw(at: NSPoint(x: x + dotSize + gap, y: (height - size.height) / 2))
                }
                x += groupWidth + groupGap
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    static func dot(_ status: SessionStatus?) -> NSImage {
        let image = NSImage(size: NSSize(width: 13, height: 13), flipped: false) { rect in
            if let status {
                drawDot(status, in: rect.insetBy(dx: 1.5, dy: 1.5))
            } else {
                let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
                NSColor.secondaryLabelColor.setStroke()
                circle.lineWidth = 1.5
                circle.stroke()
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// A dark ring keeps the yellow dot readable on light and blue menu bars.
    private static func drawDot(_ status: SessionStatus, in rect: NSRect) {
        let circle = NSBezierPath(ovalIn: rect)
        NSColor(status.color).setFill()
        circle.fill()
        NSColor.black.withAlphaComponent(status == .needsInput ? 0.55 : 0.2).setStroke()
        circle.lineWidth = 1
        circle.stroke()
    }

    /// Grey, not a warning colour: a limit is a pause the author can only wait out.
    private static func drawPause(in rect: NSRect) {
        let circle = NSBezierPath(ovalIn: rect)
        NSColor.systemGray.setFill()
        circle.fill()
        NSColor.black.withAlphaComponent(0.2).setStroke()
        circle.lineWidth = 1
        circle.stroke()
        let barWidth = rect.width * 0.14, barHeight = rect.height * 0.46
        let y = rect.midY - barHeight / 2
        NSColor.white.setFill()
        for dx in [-barWidth * 1.4, barWidth * 0.4] {
            NSBezierPath(rect: NSRect(x: rect.midX + dx, y: y, width: barWidth, height: barHeight)).fill()
        }
    }

    /// Tooltip and VoiceOver text of the menu bar item; paused accounts are named with their reset time.
    static func description(_ summary: MenuBarSummary, paused: [String] = []) -> String {
        let counts = tr("Agenci: czeka na Ciebie \(summary.waitingCount), błąd \(summary.errorCount), w trakcie \(summary.runningCount)",
                        "Agents: waiting for you \(summary.waitingCount), error \(summary.errorCount), in progress \(summary.runningCount)")
        return ([counts] + paused).joined(separator: "\n")
    }
}
