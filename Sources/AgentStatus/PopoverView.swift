import SwiftUI
import AppKit
import AgentStatusCore

/// The small panel under the menu bar dot: newest sessions, most urgent first.
struct PopoverView: View {
    @ObservedObject var store: StatusStore
    var openBoard: () -> Void = {}
    var openReminders: () -> Void = {}
    var openHelp: () -> Void = {}
    @State var showPhone = false
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            presenceRow
            PausedAccountsNote(store: store)
            if !store.hookInstalled {
                Label {
                    Text(tr("Okienka z prośbą o zgodę nie są wykrywane. Uruchom scripts/install-hooks.sh.", "Permission prompts are not detected. Run scripts/install-hooks.sh."))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(SessionStatus.needsInput.color)
                }
                .font(.caption)
            }
            Divider()
            if store.activeSessions.isEmpty {
                Text(tr("Nic się teraz nie dzieje.", "Nothing is happening right now."))
                    .font(.callout).foregroundStyle(.secondary).padding(.vertical, 12)
            } else {
                // A ScrollView inside a menu bar window has no height of its own and collapses,
                // so measure the list and let it grow up to a limit before it scrolls.
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.activeSessions) { SessionRow(session: $0, laneAction: store.laneAction(for: $0)) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in Color.clear.preference(key: ListHeightKey.self, value: g.size.height) })
                }
                .frame(height: min(max(listHeight, 40), 460))
                .onPreferenceChange(ListHeightKey.self) { listHeight = $0 }
            }
            let dormant = store.sessions.count - store.activeSessions.count
            if dormant > 0 {
                Text(tr("Uśpione: \(dormant). Są na tablicy.", "Dormant: \(dormant). See the board."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            if showPhone { phonePanel }
            footer
        }
        .padding(14)
        .frame(width: 380)
    }

    private var header: some View {
        HStack {
            Text(tr("Agenci", "Agents")).font(.headline)
            Spacer()
            let s = store.summary
            // Same counters as the menu bar: waiting, error, running.
            legend(.needsInput, s.waitingCount)
            legend(.error, s.errorCount)
            legend(.running, s.runningCount)
        }
    }

    /// Where the author is and a one-click mute, e.g. before sleep or a shift.
    private var presenceRow: some View {
        HStack(spacing: 6) {
            Image(systemName: store.isQuietNow ? "bell.slash.fill" : "bell.fill")
                .foregroundStyle(.secondary).font(.caption)
            Text(PresenceText.now(store)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Menu(store.isMutedNow ? tr("Wyciszone", "Muted") : tr("Wycisz", "Mute")) {
                Button(tr("Na 1 godzinę", "For 1 hour")) { store.mute(hours: 1) }
                Button(tr("Na 4 godziny", "For 4 hours")) { store.mute(hours: 4) }
                Button(tr("Na 8 godzin", "For 8 hours")) { store.mute(hours: 8) }
                Button(tr("Na 12 godzin", "For 12 hours")) { store.mute(hours: 12) }
                Button(tr("Do mojego powrotu", "Until I am back")) { store.mute(hours: nil) }
                if store.isMutedNow {
                    Divider()
                    Button(tr("Wyłącz wyciszenie", "Unmute")) { store.unmute() }
                }
            }
            .menuStyle(.borderlessButton)
            .focusEffectDisabled()   // no focus ring when the popover opens
            .fixedSize()
            .font(.caption)
        }
    }

    private func legend(_ status: SessionStatus, _ count: Int) -> some View {
        HStack(spacing: 4) {
            StatusDot(status: status, size: 7)
            Text("\(count)").font(.caption).monospacedDigit()
        }
        .help(status.title)
    }

    private var phonePanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Powiadomienia na telefon (ntfy)", "Phone notifications (ntfy)")).font(.caption.weight(.semibold))
            Text(tr("Zainstaluj aplikację ntfy i zasubskrybuj ten adres. Traktuj go jak hasło.", "Install the ntfy app and subscribe to this address. Treat it like a password."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text(store.ntfySubscribeURL).font(.caption.monospaced()).textSelection(.enabled).lineLimit(1)
                Button(tr("Kopiuj", "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.ntfySubscribeURL, forType: .string)
                }.controlSize(.small)
            }
            HStack {
                Button(tr("Wyślij test", "Send a test")) { store.sendPhoneTest() }.controlSize(.small)
                if let result = store.phoneTestResult { Text(result).font(.caption).foregroundStyle(.secondary) }
            }
            Button(tr("Przypomnienia i nieobecność…", "Reminders and away…")) { openReminders() }.controlSize(.small)
            Picker(tr("Wygląd na pasku", "Menu bar look"), selection: $store.menuBarStyle) {
                ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
            }
            .font(.caption).controlSize(.small).fixedSize()
            Toggle(tr("Uruchamiaj przy logowaniu", "Open at login"), isOn: Binding(get: { store.launchesAtLogin },
                                                              set: { store.setLaunchAtLogin($0) }))
                .font(.caption).toggleStyle(.checkbox)
            Text(tr("Ustawienia: ", "Settings: ") + "~/.config/agent-status-bar/config.json").font(.caption2).foregroundStyle(.tertiary)
            Divider()
            AboutSection()
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    private var footer: some View {
        HStack {
            Button(tr("Otwórz tablicę", "Open board")) {
                openBoard()
            }
            .keyboardShortcut("b")
            Button(showPhone ? tr("Ukryj ustawienia", "Hide settings") : tr("Telefon i ustawienia", "Phone and settings")) { showPhone.toggle() }
            Spacer()
            Button(tr("Pomoc", "Help")) { openHelp() }
                .keyboardShortcut("?")
            Button(tr("Zakończ", "Quit")) { NSApp.terminate(nil) }
        }
        .controlSize(.small)
    }
}

private struct ListHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Click a row to see its full text; hovering shows it as a tooltip too.
struct SessionRow: View {
    let session: AgentSession
    var laneAction: LaneAction?
    @State private var expanded = false

    private var isLong: Bool { session.displaySummary.count > 140 || session.name.count > 40 }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusDot(status: session.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.name).font(.callout.weight(.semibold)).lineLimit(expanded ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                SessionMeta(session: session)
                if !session.displaySummary.isEmpty {
                    Text(session.displaySummary).font(.caption).lineLimit(expanded ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if isLong {
                    Text(expanded ? tr("Zwiń", "Show less") : tr("Pokaż całość", "Show all")).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }
                if !session.subagents.isEmpty {
                    let running = session.subagents.filter { $0.status == .running }.count
                    Text(tr("Podagenci: \(session.subagents.count)", "Subagents: \(session.subagents.count)")
                         + (running > 0 ? tr(", działa \(running)", ", \(running) running") : ""))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { if isLong { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } }
        .contextMenu { SessionContextMenu(session: session, laneAction: laneAction) }
        .help(session.displaySummary.isEmpty ? session.name : session.displaySummary)
    }
}
