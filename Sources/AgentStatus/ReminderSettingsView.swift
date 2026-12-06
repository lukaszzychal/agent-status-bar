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
                    Text(store.reminders.intervalMinutes == 0
                         ? "Nie powtarzaj (tylko pierwsze powiadomienie)"
                         : "Przypominaj co \(Int(store.reminders.intervalMinutes)) min")
                }
                Text("Dotyczy sesji, które czekają na Twoją decyzję. Pierwsze powiadomienie przychodzi zawsze, chyba że jest cisza.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("Jak często") }

            Section {
                Toggle("Przypominaj coraz rzadziej, gdy sesja długo czeka", isOn: Binding(
                    get: { store.reminders.backoff != nil },
                    set: { on in update { $0.backoff = on ? Backoff() : nil } }))
                if let backoff = store.reminders.backoff {
                    Stepper(value: backoffBinding(\.afterMinutes, backoff), in: 15...480, step: 15) {
                        Text("Co \(Int(backoff.afterMinutes)) min czekania odstęp rośnie ×\(Int(backoff.factor))")
                    }
                    Stepper(value: backoffBinding(\.maxMinutes, backoff), in: 10...480, step: 10) {
                        Text("Najrzadziej co \(Int(backoff.maxMinutes)) min")
                    }
                    Text("Gdy wracasz do Maca, odstęp wraca do \(Int(store.reminders.intervalMinutes)) min.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: { Text("Długie czekanie") }

            Section {
                Stepper(value: binding(\.awayAfterMinutes), in: 5...240, step: 5) {
                    Text("Nie ma mnie po \(Int(store.reminders.awayAfterMinutes)) min bez aktywności")
                }
                Picker("Gdy mnie nie ma", selection: Binding(
                    get: { store.reminders.whenAway },
                    set: { mode in update { $0.whenAway = mode } })) {
                    Text("Powiadamiaj (na telefon)").tag(AwayMode.notify)
                    Text("Cisza, podsumowanie po powrocie").tag(AwayMode.quiet)
                }
                .pickerStyle(.radioGroup)
                Text("Aktywność to ruch myszą lub klawiaturą na Macu albo wiadomość do Claude, także z telefonu. Gdy wracasz po ciszy, przychodzi jedno powiadomienie z tym, co nadal czeka. Na noc albo na czas pracy możesz też wyciszyć wszystko w okienku pod kropką.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                HStack {
                    Text("Gdy odchodzisz od Maca")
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
            return "Wyciszone do \(until.formatted(date: .omitted, time: .shortened))"
        }
        if p.isMuted(now: now) { return "Wyciszone do Twojego powrotu" }
        if store.isAwayNow {
            let mode = store.reminders.whenAway == .quiet ? "cisza" : "powiadamiam na telefon"
            let since = p.lastActivity.map { " od \(relative($0).replacingOccurrences(of: " temu", with: ""))" } ?? ""
            return "Nie ma Cię\(since): \(mode)"
        }
        return "Jesteś przy Macu"
    }
}
