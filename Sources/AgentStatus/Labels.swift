import Foundation
import AgentStatusCore

// Names of the core's states in the author's language. The core itself holds no UI text.

extension SessionStatus {
    var title: String {
        switch self {
        case .needsInput: return tr("Czeka na Ciebie", "Waiting for you")
        case .error: return tr("Błąd", "Error")
        case .running: return tr("W trakcie", "In progress")
        case .done: return tr("Zrobione", "Done")
        }
    }
}

extension BoardLane {
    var title: String {
        switch self {
        case .running: return SessionStatus.running.title
        case .needsInput: return SessionStatus.needsInput.title
        case .done: return SessionStatus.done.title
        case .error: return SessionStatus.error.title
        case .dormant: return tr("Uśpione", "Dormant")
        }
    }
}

extension SessionKind {
    var title: String {
        switch self {
        case .background: return tr("w tle", "background")
        case .interactive: return tr("terminal", "terminal")
        case .desktop: return "Claude Desktop"
        }
    }
}

extension SessionNote {
    var text: String {
        switch self {
        case .noSignal(let minutes):
            return tr("Brak sygnału od \(minutes) min. Proces mógł się zakończyć.",
                      "No signal for \(minutes) min. The process may have ended.")
        case .waitedProcessGone:
            return tr("Czekało na Ciebie, proces już nie działa.", "It waited for you; the process is gone.")
        case .permissionRequest:
            return tr("Zgoda:", "Permission:")
        case .usageLimit(let resetsAt):
            return tr("⏸ Limit konta, wstrzymane do \(clockTime(resetsAt)).", "⏸ Account limit, paused until \(clockTime(resetsAt)).")
        case .usageLimitOver(let resetAt):
            return tr("Limit minął o \(clockTime(resetAt)). Wznów sesję, by kontynuować.",
                      "The limit ended at \(clockTime(resetAt)). Resume the session to go on.")
        }
    }
}

extension AgentSession {
    /// The summary as shown to the author, with the note (why this status) in front.
    var displaySummary: String {
        [note?.text, summary.isEmpty ? nil : summary].compactMap { $0 }.joined(separator: " ")
    }
}

/// "21:00" today, or with the date when it is another day ("12 gru, 15:00").
func clockTime(_ date: Date, now: Date = Date()) -> String {
    var style = Date.FormatStyle(date: Calendar.current.isDate(date, inSameDayAs: now) ? .omitted : .abbreviated, time: .shortened)
    style.locale = UILanguage.current.locale
    return date.formatted(style)
}

/// "5 min temu" / "5 min ago" in the app's language.
func relative(_ date: Date, to now: Date = Date()) -> String {
    guard date > .distantPast else { return "" }
    let f = RelativeDateTimeFormatter()
    f.locale = UILanguage.current.locale
    f.unitsStyle = .short
    return f.localizedString(for: date, relativeTo: now)
}

extension MenuBarStyle {
    var title: String {
        switch self {
        case .dots: return tr("Kropki z liczbami", "Dots with numbers")
        case .pills: return tr("Kafelki z liczbami", "Number tiles")
        case .numbersSpaced: return tr("Kolorowe liczby: 1 1 5", "Coloured numbers: 1 1 5")
        case .numbersSlashed: return tr("Kolorowe liczby: 1/1/5", "Coloured numbers: 1/1/5")
        case .mostUrgent: return tr("Tylko najpilniejsze", "Most urgent only")
        case .rotating:
            let seconds = Int(MenuBarStyle.rotationInterval)
            return tr("Na przemian co \(seconds) s", "Alternating every \(seconds) s")
        }
    }
}
