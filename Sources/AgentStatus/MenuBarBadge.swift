import AppKit
import AgentStatusCore

/// How the menu bar item shows the counts. Chosen in the settings panel; dots are the default.
enum MenuBarStyle: String, CaseIterable, Identifiable {
    /// 🟡1 🔴1 🔵5 ⏸2
    case dots
    /// The numbers on small coloured tiles: narrower, readable on any menu bar colour.
    case pills
    /// 1 1 5 2 in their colours: the narrowest.
    case numbersSpaced
    /// 1/1/5/2 in their colours.
    case numbersSlashed
    /// Only the most urgent group, e.g. 🟡1; the rest is in the panel.
    case mostUrgent
    /// One group at a time, changing every few seconds.
    case rotating

    var id: String { rawValue }

    /// How long each group stays in `rotating`.
    static let rotationInterval: TimeInterval = 4
}

/// The menu bar image. Groups come in order of urgency: waiting, error, running, then a grey pause
/// sign when an account is paused by its usage limit (with the number of such accounts when there is
/// more than one account). With none of them it falls back to a single dot (green = all done).
/// Menu bar images are tinted monochrome unless they are non-template bitmaps.
enum MenuBarBadge {
    /// Accounts paused by their usage limit; `count` is nil for a single-account setup, where a number says nothing.
    struct LimitSign: Equatable {
        let count: Int?
    }

    enum Mark: Equatable {
        case status(SessionStatus)
        case limit
    }

    struct Group: Equatable {
        let mark: Mark
        /// Empty for the pause sign of a single account.
        let label: String
    }

    /// What there is to show, most urgent first; states with nothing in them are left out.
    static func groups(_ summary: MenuBarSummary, limit: LimitSign?) -> [Group] {
        var groups = [(SessionStatus.needsInput, summary.waitingCount), (.error, summary.errorCount), (.running, summary.runningCount)]
            .filter { $0.1 > 0 }
            .map { Group(mark: .status($0.0), label: "\($0.1)") }
        if let limit { groups.append(Group(mark: .limit, label: limit.count.map { "\($0)" } ?? "")) }
        return groups
    }

    /// The groups a style puts on screen now. `frame` counts rotation steps (only `rotating` uses it).
    static func visible(_ groups: [Group], style: MenuBarStyle, frame: Int) -> [Group] {
        guard !groups.isEmpty else { return [] }
        switch style {
        case .mostUrgent: return [groups[0]]
        case .rotating: return [groups[frame % groups.count]]
        default: return groups
        }
    }

    static func image(_ summary: MenuBarSummary, limit: LimitSign? = nil, style: MenuBarStyle = .dots, frame: Int = 0) -> NSImage {
        let all = groups(summary, limit: limit)
        let shown = visible(all, style: style, frame: frame)
        guard !shown.isEmpty else { return dot(summary.status) }
        let layout: Layout
        switch style {
        case .pills: layout = PillsLayout()
        case .numbersSpaced: layout = NumbersLayout(separator: nil)
        case .numbersSlashed: layout = NumbersLayout(separator: "/")
        case .dots, .mostUrgent, .rotating: layout = DotsLayout()
        }
        // While rotating, keep the widest group's width so the icons next to ours do not jump.
        let width = style == .rotating ? all.map { layout.width([$0]) }.max() ?? 0 : layout.width(shown)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            layout.draw(shown)
            return true
        }
        image.isTemplate = false
        return image
    }

    static func dot(_ status: SessionStatus?) -> NSImage {
        let image = NSImage(size: NSSize(width: 13, height: 13), flipped: false) { rect in
            if let status {
                drawDot(.status(status), in: rect.insetBy(dx: 1.5, dy: 1.5))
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

    /// Tooltip and VoiceOver text of the menu bar item; paused accounts are named with their reset time.
    static func description(_ summary: MenuBarSummary, paused: [String] = []) -> String {
        let counts = tr("Agenci: czeka na Ciebie \(summary.waitingCount), błąd \(summary.errorCount), w trakcie \(summary.runningCount)",
                        "Agents: waiting for you \(summary.waitingCount), error \(summary.errorCount), in progress \(summary.runningCount)")
        return ([counts] + paused).joined(separator: "\n")
    }

    // MARK: Drawing

    fileprivate static let height: CGFloat = 18
    fileprivate static let dotSize: CGFloat = 11
    fileprivate static let groupGap: CGFloat = 7

    fileprivate static func color(_ mark: Mark) -> NSColor {
        switch mark {
        case .status(let status): return NSColor(status.color)
        case .limit: return .systemGray   // not a warning colour: a limit is a pause the author can only wait out
        }
    }

    /// A dark ring keeps the yellow dot readable on light and blue menu bars.
    fileprivate static func drawDot(_ mark: Mark, in rect: NSRect) {
        let circle = NSBezierPath(ovalIn: rect)
        color(mark).setFill()
        circle.fill()
        NSColor.black.withAlphaComponent(mark == .status(.needsInput) ? 0.55 : 0.2).setStroke()
        circle.lineWidth = 1
        circle.stroke()
        if mark == .limit { drawPauseBars(in: rect, color: .white) }
    }

    fileprivate static func drawPauseBars(in rect: NSRect, color: NSColor) {
        let barWidth = rect.width * 0.14, barHeight = rect.height * 0.46
        let y = rect.midY - barHeight / 2
        color.setFill()
        for dx in [-barWidth * 1.4, barWidth * 0.4] {
            NSBezierPath(rect: NSRect(x: rect.midX + dx, y: y, width: barWidth, height: barHeight)).fill()
        }
    }

    fileprivate static func text(_ string: String, color: NSColor, weight: NSFont.Weight = .medium,
                                 size: CGFloat = NSFont.systemFontSize(for: .regular) + 1, outline: Bool = false) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
                                                         .foregroundColor: color]
        // A thin dark edge keeps coloured digits apart from a coloured (e.g. blue) menu bar.
        if outline { attributes[.strokeColor] = NSColor.black.withAlphaComponent(0.5); attributes[.strokeWidth] = -2.5 }
        return NSAttributedString(string: string, attributes: attributes)
    }
}

private protocol Layout {
    func width(_ groups: [MenuBarBadge.Group]) -> CGFloat
    func draw(_ groups: [MenuBarBadge.Group])
}

/// 🟡1 🔴1: a dot, then the number in the menu bar's text colour.
private struct DotsLayout: Layout {
    let gap: CGFloat = 3

    // labelColor resolves when the bar draws, so the digits follow a light or dark menu bar.
    private func label(_ g: MenuBarBadge.Group) -> NSAttributedString { MenuBarBadge.text(g.label, color: .labelColor) }

    private func groupWidth(_ g: MenuBarBadge.Group) -> CGFloat {
        g.label.isEmpty ? MenuBarBadge.dotSize : MenuBarBadge.dotSize + gap + ceil(label(g).size().width)
    }

    func width(_ groups: [MenuBarBadge.Group]) -> CGFloat {
        groups.map(groupWidth).reduce(0, +) + MenuBarBadge.groupGap * CGFloat(max(groups.count - 1, 0))
    }

    func draw(_ groups: [MenuBarBadge.Group]) {
        let h = MenuBarBadge.height, d = MenuBarBadge.dotSize
        var x: CGFloat = 0
        for g in groups {
            MenuBarBadge.drawDot(g.mark, in: NSRect(x: x + 0.5, y: (h - d) / 2, width: d - 1, height: d - 1))
            if !g.label.isEmpty {
                let s = label(g)
                s.draw(at: NSPoint(x: x + d + gap, y: (h - s.size().height) / 2))
            }
            x += groupWidth(g) + MenuBarBadge.groupGap
        }
    }
}

/// The numbers on small coloured tiles; the pause tile of a single account shows the pause bars.
private struct PillsLayout: Layout {
    let gap: CGFloat = 3, minWidth: CGFloat = 16, tileHeight: CGFloat = 15

    private func label(_ g: MenuBarBadge.Group) -> NSAttributedString {
        let ink: NSColor = g.mark == .status(.needsInput) ? .black : .white
        return MenuBarBadge.text(g.label, color: ink, weight: .bold, size: NSFont.systemFontSize(for: .small))
    }

    private func tileWidth(_ g: MenuBarBadge.Group) -> CGFloat {
        g.label.isEmpty ? minWidth : max(minWidth, ceil(label(g).size().width) + 8)
    }

    func width(_ groups: [MenuBarBadge.Group]) -> CGFloat {
        groups.map(tileWidth).reduce(0, +) + gap * CGFloat(max(groups.count - 1, 0))
    }

    func draw(_ groups: [MenuBarBadge.Group]) {
        var x: CGFloat = 0
        for g in groups {
            let w = tileWidth(g)
            let rect = NSRect(x: x, y: (MenuBarBadge.height - tileHeight) / 2, width: w, height: tileHeight)
            MenuBarBadge.color(g.mark).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4.5, yRadius: 4.5).fill()
            if g.label.isEmpty {
                MenuBarBadge.drawPauseBars(in: rect.insetBy(dx: (w - tileHeight) / 2, dy: 0), color: .white)
            } else {
                let s = label(g)
                s.draw(at: NSPoint(x: rect.midX - s.size().width / 2, y: rect.midY - s.size().height / 2))
            }
            x += w + gap
        }
    }
}

/// 1 1 5 2 (or 1/1/5/2) in the groups' colours; the pause sign of a single account is a small grey dot.
private struct NumbersLayout: Layout {
    let separator: String?
    let space: CGFloat = 6

    private func label(_ g: MenuBarBadge.Group) -> NSAttributedString {
        MenuBarBadge.text(g.label, color: MenuBarBadge.color(g.mark), weight: .bold, outline: true)
    }

    private var separatorText: NSAttributedString? {
        separator.map { MenuBarBadge.text($0, color: .secondaryLabelColor) }
    }

    private func itemWidth(_ g: MenuBarBadge.Group) -> CGFloat {
        g.label.isEmpty ? MenuBarBadge.dotSize : ceil(label(g).size().width)
    }

    private var gapWidth: CGFloat { separatorText.map { ceil($0.size().width) + 4 } ?? space }

    func width(_ groups: [MenuBarBadge.Group]) -> CGFloat {
        groups.map(itemWidth).reduce(0, +) + gapWidth * CGFloat(max(groups.count - 1, 0))
    }

    func draw(_ groups: [MenuBarBadge.Group]) {
        let h = MenuBarBadge.height
        var x: CGFloat = 0
        for (i, g) in groups.enumerated() {
            if i > 0 {
                if let sep = separatorText { sep.draw(at: NSPoint(x: x + 2, y: (h - sep.size().height) / 2)) }
                x += gapWidth
            }
            if g.label.isEmpty {
                let d = MenuBarBadge.dotSize
                MenuBarBadge.drawDot(g.mark, in: NSRect(x: x + 0.5, y: (h - d) / 2, width: d - 1, height: d - 1))
            } else {
                let s = label(g)
                s.draw(at: NSPoint(x: x, y: (h - s.size().height) / 2))
            }
            x += itemWidth(g)
        }
    }
}
