import SwiftUI
import AppKit
import AgentStatusCore

/// The small panel under the menu bar dot: newest sessions, most urgent first.
struct PopoverView: View {
    @ObservedObject var store: StatusStore
    @Environment(\.openWindow) private var openWindow
    @State private var showPhone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if !store.hookInstalled {
                Label("Okienka z prośbą o zgodę nie są wykrywane. Uruchom scripts/install-hooks.sh.",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            Divider()
            if store.sessions.isEmpty {
                Text("Brak sesji z ostatnich \(Int(store.config.retentionHours)) godzin.")
                    .font(.callout).foregroundStyle(.secondary).padding(.vertical, 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(store.sessions) { SessionRow(session: $0) }
                    }
                }
                .frame(maxHeight: 420)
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
                openWindow(id: "board")
                NSApp.activate(ignoringOtherApps: true)
            }
            .keyboardShortcut("b")
            Button(showPhone ? "Ukryj ustawienia" : "Telefon i ustawienia") { showPhone.toggle() }
            Spacer()
            Button("Zakończ") { NSApp.terminate(nil) }
        }
        .controlSize(.small)
    }
}

struct SessionRow: View {
    let session: AgentSession

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            StatusDot(status: session.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.name).font(.callout.weight(.semibold)).lineLimit(1)
                SessionMeta(session: session)
                if !session.summary.isEmpty {
                    Text(session.summary).font(.caption).lineLimit(2)
                }
                if !session.subagents.isEmpty {
                    let running = session.subagents.filter { $0.status == .running }.count
                    Text("Podagenci: \(session.subagents.count)" + (running > 0 ? ", działa \(running)" : ""))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(Rectangle())
        .contextMenu { SessionContextMenu(session: session) }
        .help("Prawy przycisk: kopiuj komendę wznowienia, otwórz w Terminalu")
    }
}
