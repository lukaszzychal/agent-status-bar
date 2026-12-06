import SwiftUI
import AgentStatusCore

/// Reminder settings: interval, slowing down for long waits, and the weekly schedule.
/// Every change is saved at once (StatusStore.updateReminders).
struct ReminderSettingsView: View {
    @ObservedObject var store: StatusStore

    private static let dayNames: [(Weekday, String)] = [
        (.mon, "Poniedziałek"), (.tue, "Wtorek"), (.wed, "Środa"), (.thu, "Czwartek"),
        (.fri, "Piątek"), (.sat, "Sobota"), (.sun, "Niedziela"),
    ]

    var body: some View {
        Form {
            Section {
                Stepper(value: binding(\.intervalMinutes), in: 0...240, step: 5) {
                    Text(store.reminders.intervalMinutes == 0
                         ? "Nie powtarzaj (tylko pierwsze powiadomienie)"
                         : "Przypominaj co \(Int(store.reminders.intervalMinutes)) min")
                }
                Text("Dotyczy sesji, które czekają na Twoją decyzję. Pierwsze powiadomienie przychodzi zawsze.")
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
                    Text("Liczy się od początku Twoich godzin w danym dniu, więc każdego ranka wraca do \(Int(store.reminders.intervalMinutes)) min.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: { Text("Długie czekanie") }

            Section {
                ForEach(Self.dayNames, id: \.0) { day, name in dayRow(day, name) }
                Button("Ustaw wszystkie dni jak poniedziałek") {
                    let monday = store.reminders.days[Weekday.mon.rawValue] ?? ReminderSchedule.defaultWindowText
                    update { s in for d in Weekday.allCases { s.days[d.rawValue] = monday } }
                }
                Text("Poza tymi godzinami jest cisza: nic nie dzwoni ani na Macu, ani na telefonie. Gdy cisza się kończy, przychodzi jedno powiadomienie z tym, co nadal czeka.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                HStack {
                    Text("Kiedy może dzwonić")
                    Spacer()
                    Text(store.isQuietNow ? "Teraz: cisza" : "Teraz: aktywne").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 640)
    }

    private func dayRow(_ day: Weekday, _ name: String) -> some View {
        let window = store.reminders.window(for: day)
        return HStack {
            Toggle(name, isOn: Binding(
                get: { window != nil },
                set: { on in update { $0.days[day.rawValue] = on ? ReminderSchedule.defaultWindowText : "off" } }))
                .frame(width: 150, alignment: .leading)
            Spacer()
            if let window {
                timePicker(window.start) { new in setWindow(day, start: new, end: window.end) }
                Text("–")
                timePicker(window.end) { new in setWindow(day, start: window.start, end: new) }
            } else {
                Text("cały dzień cisza").foregroundStyle(.secondary)
            }
        }
    }

    private func timePicker(_ time: ClockTime, onChange: @escaping (ClockTime) -> Void) -> some View {
        DatePicker("", selection: Binding(
            get: { Self.date(from: time) },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                if let t = ClockTime(hour: c.hour ?? 0, minute: c.minute ?? 0) { onChange(t) }
            }), displayedComponents: .hourAndMinute)
            .labelsHidden()
            .frame(width: 80)
    }

    /// An invalid range (end before start) is ignored instead of silently turning the day off.
    private func setWindow(_ day: Weekday, start: ClockTime, end: ClockTime) {
        guard let window = DayWindow(start: start, end: end) else { return }
        update { $0.days[day.rawValue] = window.text }
    }

    /// "24:00" is shown as 23:59: a time picker has no 24:00.
    private static func date(from time: ClockTime) -> Date {
        let minutes = min(time.minutesOfDay, 23 * 60 + 59)
        return Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(minutes * 60))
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
