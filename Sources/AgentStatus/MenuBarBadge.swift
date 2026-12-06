import AppKit
import AgentStatusCore

/// The menu bar image: "dot count" for each non-zero state (waiting, error, running), e.g. 🟡1 🔵2.
/// With nothing waiting or running it falls back to a single dot (green = all done).
/// Menu bar images are tinted monochrome unless they are non-template bitmaps.
enum MenuBarBadge {
    static func image(_ summary: MenuBarSummary) -> NSImage {
        let groups: [(SessionStatus, Int)] = [(.needsInput, summary.waitingCount), (.error, summary.errorCount),
                                              (.running, summary.runningCount)].filter { $0.1 > 0 }
        guard !groups.isEmpty else { return dot(summary.status) }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .regular) + 1, weight: .medium)
        let dotSize: CGFloat = 11, gap: CGFloat = 3, groupGap: CGFloat = 7, height: CGFloat = 18
        // labelColor resolves when the bar draws, so the digits follow a light or dark menu bar.
        let labels = groups.map { NSAttributedString(string: "\($0.1)", attributes: [.font: font, .foregroundColor: NSColor.labelColor]) }
        let width = labels.reduce(CGFloat(0)) { $0 + dotSize + gap + ceil($1.size().width) } + groupGap * CGFloat(groups.count - 1)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for ((status, _), label) in zip(groups, labels) {
                drawDot(status, in: NSRect(x: x + 0.5, y: (height - dotSize) / 2, width: dotSize - 1, height: dotSize - 1))
                x += dotSize + gap
                let size = label.size()
                label.draw(at: NSPoint(x: x, y: (height - size.height) / 2))
                x += ceil(size.width) + groupGap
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

    /// Tooltip and VoiceOver text of the menu bar item.
    static func description(_ summary: MenuBarSummary) -> String {
        tr("Agenci: czeka na Ciebie \(summary.waitingCount), błąd \(summary.errorCount), w trakcie \(summary.runningCount)",
           "Agents: waiting for you \(summary.waitingCount), error \(summary.errorCount), in progress \(summary.runningCount)")
    }
}
