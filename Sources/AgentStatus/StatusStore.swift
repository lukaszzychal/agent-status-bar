import Foundation
import AgentStatusCore
import ServiceManagement

/// Polls the Claude files, keeps the merged session list and fires notifications on changes.
@MainActor
final class StatusStore: ObservableObject {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var lastRefresh: Date?
    @Published var phoneTestResult: String?

    let config: AppConfig
    private let reader: ClaudeFilesReader
    private let assembler: SessionAssembler
    private var planner: AlertPlanner
    private let ntfy: NtfyPublisher
    private let mac = MacNotifier()
    private var timer: Timer?
    private let queue = DispatchQueue(label: "agent-status.read", qos: .utility)

    var summary: MenuBarSummary { MenuBarSummary(sessions) }

    init(config: AppConfig = .load()) {
        self.config = config
        reader = ClaudeFilesReader(accounts: config.accounts)
        assembler = SessionAssembler(retention: config.retentionHours * 3600)
        planner = AlertPlanner(reminderInterval: config.reminderMinutes.map { $0 * 60 })
        ntfy = NtfyPublisher(config: config.ntfy)
        mac.requestPermission()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: max(1, config.refreshSeconds), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        let reader = reader, assembler = assembler
        queue.async { [weak self] in
            let snap = reader.read()
            let now = Date()
            let sessions = assembler.assemble(snap.accounts, hookEvents: snap.hookEvents, lastReplies: snap.lastReplies, now: now)
            Task { @MainActor in self?.apply(sessions, now: now) }
        }
    }

    private func apply(_ new: [AgentSession], now: Date) {
        for change in planner.changes(in: new, now: now) {
            mac.send(change)
            ntfy.send(change)
        }
        if new != sessions { sessions = new }
        lastRefresh = now
    }

    func sendPhoneTest() {
        phoneTestResult = "Wysyłam…"
        ntfy.sendTest { ok in
            Task { @MainActor in self.phoneTestResult = ok ? "Wysłano. Sprawdź telefon." : "Nie udało się wysłać (sieć lub serwer ntfy)." }
        }
    }

    var ntfySubscribeURL: String { "\(config.ntfy.server)/\(config.ntfy.topic)" }

    // MARK: Start at login (needs the .app bundle in ~/Applications)

    var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("launch at login: \(error.localizedDescription)")
        }
        objectWillChange.send()
    }
}
