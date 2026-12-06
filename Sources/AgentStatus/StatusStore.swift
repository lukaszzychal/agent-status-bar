import Foundation
import AgentStatusCore
import ServiceManagement
import SwiftUI

/// Polls the Claude files, keeps the merged session list and fires notifications on changes.
@MainActor
final class StatusStore: ObservableObject {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var lastRefresh: Date?
    @Published var phoneTestResult: String?
    @Published private(set) var hookInstalled = false
    @Published private(set) var reminders: ReminderSchedule

    private(set) var config: AppConfig
    private let reader: ClaudeFilesReader
    private let assembler: SessionAssembler
    private var planner: AlertPlanner
    private let ntfy: NtfyPublisher
    private let mac = MacNotifier()
    private var timer: Timer?
    private let queue = DispatchQueue(label: "agent-status.read", qos: .utility)

    var summary: MenuBarSummary { MenuBarSummary(sessions) }

    /// Finished sessions idle longer than this sleep in their own column (config: dormantAfterHours).
    var dormantAfter: TimeInterval { (config.dormantAfterHours ?? 6) * 3600 }

    func lane(of session: AgentSession) -> BoardLane {
        BoardLane.of(session, now: lastRefresh ?? Date(), dormantAfter: dormantAfter)
    }

    func sessions(in lane: BoardLane) -> [AgentSession] {
        let list = sessions.filter { self.lane(of: $0) == lane }
        return lane == .dormant ? list.sorted { $0.updatedAt > $1.updatedAt } : list
    }

    var activeSessions: [AgentSession] { sessions.filter { lane(of: $0) != .dormant } }

    init(config: AppConfig = .load()) {
        self.config = config
        reader = ClaudeFilesReader(accounts: config.accounts)
        assembler = SessionAssembler(retention: config.retentionHours * 3600)
        let schedule = config.reminders ?? ReminderSchedule()
        reminders = schedule
        planner = AlertPlanner(schedule: schedule)
        ntfy = NtfyPublisher(config: config.ntfy)
        if let hex = config.needsInputColor, let color = Color(hex: hex) { Palette.needsInput = color }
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
            let sessions = assembler.assemble(snap.accounts, hookEvents: snap.hookEvents, lastReplies: snap.lastReplies, lastActivity: snap.lastActivity, now: now)
            Task { @MainActor in self?.apply(sessions, now: now) }
        }
    }

    private func apply(_ new: [AgentSession], now: Date) {
        let plan = planner.plan(new, now: now)
        for change in plan.changes {
            mac.send(change)
            ntfy.send(change)
        }
        if !plan.morningDigest.isEmpty {
            mac.sendDigest(plan.morningDigest)
            ntfy.sendDigest(plan.morningDigest)
        }
        if new != sessions { sessions = new }
        let hook = isHookInstalled()
        if hook != hookInstalled { hookInstalled = hook }
        lastRefresh = now
    }

    /// Saved at once, so the settings window needs no "Save" button.
    func updateReminders(_ schedule: ReminderSchedule) {
        reminders = schedule
        planner.schedule = schedule
        config.reminders = schedule
        config.save()
    }

    var isQuietNow: Bool { reminders.isQuiet(at: Date(), calendar: .current) }

    func sendPhoneTest() {
        phoneTestResult = "Wysyłam…"
        ntfy.sendTest { ok in
            Task { @MainActor in self.phoneTestResult = ok ? "Wysłano. Sprawdź telefon." : "Nie udało się wysłać (sieć lub serwer ntfy)." }
        }
    }

    /// Without our hook, permission prompts stay invisible (Claude keeps saying "working").
    private func isHookInstalled() -> Bool {
        let hook = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".agent-status/agent-status-hook.sh").path
        return config.accounts.contains { account in
            let settings = URL(fileURLWithPath: account.dir.expandingTilde).appendingPathComponent("settings.json")
            return (try? String(contentsOf: settings, encoding: .utf8))?.contains(hook) == true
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
