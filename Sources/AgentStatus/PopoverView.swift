import SwiftUI
import AppKit
import AgentStatusCore

/// The small panel under the menu bar dot: newest sessions, most urgent first.
struct PopoverView: View {
    @ObservedObject var store: StatusStore
    var openBoard: () -> Void = {}
    var openReminders: () -> Void = {}
    @State private var showPhone = false
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !store.hookInstalled {
                Label {
                    Text("Okienka z prośbą o zgodę nie są wykrywane. Uruchom scripts/install-hooks.sh.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(SessionStatus.needsInput.color)
                }
                .font(.caption)
            }
            Divider()
            if store.activeSessions.isEmpty {
                Text("Nic się teraz nie dzieje.")
                    .font(.callout).foregroundStyle(.secondary).padding(.vertical, 12)
            } else {
                // A ScrollView inside a menu bar window has no height of its own and collapses,
                // so measure the list and let it grow up to a limit before it scrolls.
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.activeSessions) { SessionRow(session: $0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in Color.clear.preference(key: ListHeightKey.self, value: g.size.height) })
                }
                .frame(height: min(max(listHeight, 40), 460))
                .onPreferenceChange(ListHeightKey.self) { listHeight = $0 }
            }
            let dormant = store.sessions.count - store.activeSessions.count
            if dormant > 0 {
                Text("Uśpione (bez pracy od \(Int(store.dormantAfter / 3600)) h): \(dormant). Są na tablicy.")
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
            Text("Agenci").font(.headline)
            Spacer()
            let s = store.summary
            legend(.needsInput, s.attentionCount)
            legend(.running, s.runningCount)
        }
    }

    private func legend(_ status: SessionStatus, _ count: Int) -> some View {
        HStack(spacing: 4) {
            StatusDot(status: status, size: 7)
            Text("\(count)").font(.caption).monospacedDigit()
        }
        .help(status == .running ? "W trakcie" : "Czeka na Ciebie lub błąd")
    }

    private var phonePanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Powiadomienia na telefon (ntfy)").font(.caption.weight(.semibold))
            Text("Zainstaluj aplikację ntfy i zasubskrybuj ten adres. Traktuj go jak hasło.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text(store.ntfySubscribeURL).font(.caption.monospaced()).textSelection(.enabled).lineLimit(1)
                Button("Kopiuj") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.ntfySubscribeURL, forType: .string)
                }.controlSize(.small)
            }
            HStack {
                Button("Wyślij test") { store.sendPhoneTest() }.controlSize(.small)
                if let result = store.phoneTestResult { Text(result).font(.caption).foregroundStyle(.secondary) }
            }
            Button("Przypomnienia i cisza nocna…") { openReminders() }.controlSize(.small)
            Toggle("Uruchamiaj przy logowaniu", isOn: Binding(get: { store.launchesAtLogin },
                                                              set: { store.setLaunchAtLogin($0) }))
                .font(.caption).toggleStyle(.checkbox)
            Text("Ustawienia: ~/.config/agent-status-bar/config.json").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    private var footer: some View {
        HStack {
            Button("Otwórz tablicę") {
                openBoard()
            }
            .keyboardShortcut("b")
            Button(showPhone ? "Ukryj ustawienia" : "Telefon i ustawienia") { showPhone.toggle() }
            Spacer()
            Button("Zakończ") { NSApp.terminate(nil) }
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
    @State private var expanded = false

    private var isLong: Bool { session.summary.count > 140 || session.name.count > 40 }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusDot(status: session.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.name).font(.callout.weight(.semibold)).lineLimit(expanded ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                SessionMeta(session: session)
                if !session.summary.isEmpty {
                    Text(session.summary).font(.caption).lineLimit(expanded ? nil : 3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if isLong {
                    Text(expanded ? "Zwiń" : "Pokaż całość").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }
                if !session.subagents.isEmpty {
                    let running = session.subagents.filter { $0.status == .running }.count
                    Text("Podagenci: \(session.subagents.count)" + (running > 0 ? ", działa \(running)" : ""))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { if isLong { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } }
        .contextMenu { SessionContextMenu(session: session) }
        .help(session.summary.isEmpty ? session.name : session.summary)
    }
}
