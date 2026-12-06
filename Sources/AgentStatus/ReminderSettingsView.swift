import SwiftUI
import AgentStatusCore

/// Reminder settings: how often, slowing down for long waits, and what happens while away.
/// No clock hours: it follows the author's activity. Every change is saved at once.
struct ReminderSettingsView: View {
    @ObservedObject var store: StatusStore

    var body: some View {
        Form {
            Section {
                Stepper(value: binding(\.intervalMinutes), in: 0...240, step: 5) {
                    let every = Int(store.reminders.intervalMinutes)
                    Text(every == 0
                         ? tr("Nie powtarzaj (tylko pierwsze powiadomienie)", "Do not repeat (first notification only)")
                         : tr("Przypominaj co \(every) min", "Remind every \(every) min"))
                }
                Text(tr("Dotyczy sesji, które czekają na Twoją decyzję. Pierwsze powiadomienie przychodzi zawsze, chyba że jest cisza.",
                        "For sessions waiting for your decision. The first notification always comes, unless it is quiet time."))
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text(tr("Jak często", "How often")) }

            Section {
                Toggle(tr("Przypominaj coraz rzadziej, gdy sesja długo czeka", "Remind less often when a session waits long"), isOn: Binding(
                    get: { store.reminders.backoff != nil },
                    set: { on in update { $0.backoff = on ? Backoff() : nil } }))
                if let backoff = store.reminders.backoff {
                    Stepper(value: backoffBinding(\.afterMinutes, backoff), in: 15...480, step: 15) {
                        Text(tr("Co \(Int(backoff.afterMinutes)) min czekania odstęp rośnie ×\(Int(backoff.factor))",
                                "Every \(Int(backoff.afterMinutes)) min of waiting the gap grows ×\(Int(backoff.factor))"))
                    }
                    Stepper(value: backoffBinding(\.maxMinutes, backoff), in: 10...480, step: 10) {
                        Text(tr("Najrzadziej co \(Int(backoff.maxMinutes)) min", "At most every \(Int(backoff.maxMinutes)) min"))
                    }
                    Text(tr("Gdy wracasz do Maca, odstęp wraca do \(Int(store.reminders.intervalMinutes)) min.",
                            "When you are back at the Mac, the gap returns to \(Int(store.reminders.intervalMinutes)) min."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: { Text(tr("Długie czekanie", "Long waits")) }

            Section {
                Stepper(value: binding(\.awayAfterMinutes), in: 5...240, step: 5) {
                    Text(tr("Nie ma mnie po \(Int(store.reminders.awayAfterMinutes)) min bez aktywności",
                            "I am away after \(Int(store.reminders.awayAfterMinutes)) min without activity"))
                }
                Picker(tr("Gdy mnie nie ma", "While I am away"), selection: Binding(
                    get: { store.reminders.whenAway },
                    set: { mode in update { $0.whenAway = mode } })) {
                    Text(tr("Powiadamiaj (na telefon)", "Notify (on the phone)")).tag(AwayMode.notify)
                    Text(tr("Cisza, podsumowanie po powrocie", "Quiet, a summary when I am back")).tag(AwayMode.quiet)
                }
                .pickerStyle(.radioGroup)
                Text(tr("Aktywność to ruch myszą lub klawiaturą na Macu albo wiadomość do Claude, także z telefonu. Gdy wracasz po ciszy, przychodzi jedno powiadomienie z tym, co nadal czeka. Na noc albo na czas pracy możesz też wyciszyć wszystko w okienku pod kropką.",
                        "Activity means mouse or keyboard input on the Mac, or a message to Claude, also from the phone. After a quiet period you get one notification with what still waits. For the night or a work shift you can also mute everything in the popover under the dot."))
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                HStack {
                    Text(tr("Gdy odchodzisz od Maca", "When you leave the Mac"))
                    Spacer()
                    Text(PresenceText.now(store)).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 560)
    }

    private func update(_ change: (inout ReminderSchedule) -> Void) {
        var schedule = store.reminders
        change(&schedule)
        store.updateReminders(schedule)
    }

    private func binding(_ key: WritableKeyPath<ReminderSchedule, Double>) -> Binding<Double> {
        Binding(get: { store.reminders[keyPath: key] }, set: { v in update { $0[keyPath: key] = v } })
    }

    private func backoffBinding(_ key: WritableKeyPath<Backoff, Double>, _ current: Backoff) -> Binding<Double> {
        Binding(get: { current[keyPath: key] }, set: { v in update { s in s.backoff?[keyPath: key] = v } })
    }
}

/// One line about the author's state, shared by the popover and the settings window.
@MainActor
enum PresenceText {
    static func now(_ store: StatusStore) -> String {
        let p = store.presence
        let now = Date()
        if let until = p.mutedUntil, until > now {
            return tr("Wyciszone do ", "Muted until ") + until.formatted(date: .omitted, time: .shortened)
        }
        if p.isMuted(now: now) { return tr("Wyciszone do Twojego powrotu", "Muted until you are back") }
        if store.isAwayNow {
            let mode = store.reminders.whenAway == .quiet ? tr("cisza", "quiet") : tr("powiadamiam na telefon", "notifying the phone")
            let since = p.lastActivity.map { " (\(relative($0, to: now)))" } ?? ""
            return tr("Nie ma Cię", "You are away") + "\(since): \(mode)"
        }
        return tr("Jesteś przy Macu", "You are at the Mac")
    }
}
