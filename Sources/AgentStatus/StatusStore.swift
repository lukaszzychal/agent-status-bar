import Foundation
import AgentStatusCore
import ServiceManagement
import SwiftUI
import CoreGraphics

/// Polls the Claude files, keeps the merged session list and fires notifications on changes.
@MainActor
final class StatusStore: ObservableObject {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var lastRefresh: Date?
    @Published var phoneTestResult: String?
    @Published private(set) var hookInstalled = false
    @Published private(set) var reminders: ReminderSchedule
    @Published private(set) var presence = Presence()

    private(set) var config: AppConfig
    private let reader: ClaudeFilesReader
    private let assembler: SessionAssembler
    private var planner: AlertPlanner
    private let ntfy: NtfyPublisher
    private let mac = MacNotifier()

    /// What a click on a macOS notification opens (the board).
    var onNotificationClick: (() -> Void)? {
        get { mac.onClick }
        set { mac.onClick = newValue }
    }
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

    /// Made-up sessions instead of Claude's files (`--demo`); nothing is saved and no phone push
    /// goes out unless `--demo-ntfy` is given.
    private let demo: DemoScenario?
    var isDemo: Bool { demo != nil }

    init(config loaded: AppConfig = .load(), demo: DemoScenario? = nil) {
        var config = loaded
        if demo != nil, !CommandLine.arguments.contains("--demo-ntfy") { config.ntfy.enabled = false }
        self.demo = demo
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
        if let demo {
            let now = Date()
            apply(demo.sessions(now: now), lastPrompt: nil, now: now)
            return
        }
        let reader = reader, assembler = assembler
        queue.async { [weak self] in
            let snap = reader.read()
            let now = Date()
            let sessions = assembler.assemble(snap.accounts, hookEvents: snap.hookEvents, lastReplies: snap.lastReplies, lastActivity: snap.lastActivity, titles: snap.titles, now: now)
            let lastPrompt = snap.lastPrompt
            Task { @MainActor in self?.apply(sessions, lastPrompt: lastPrompt, now: now) }
        }
    }

    private func apply(_ new: [AgentSession], lastPrompt: Date?, now: Date) {
        let current = currentPresence(lastPrompt: lastPrompt, now: now)
        if current != presence { presence = current }
        let plan = planner.plan(new, presence: current, now: now)
        for change in plan.changes {
            mac.send(change)
            ntfy.send(change)
        }
        if !plan.digest.isEmpty {
            mac.sendDigest(plan.digest)
            ntfy.sendDigest(plan.digest)
        }
        if new != sessions { sessions = new }
        let hook = demo != nil || isHookInstalled()
        if hook != hookInstalled { hookInstalled = hook }
        lastRefresh = now
    }

    /// Saved at once, so the settings window needs no "Save" button.
    func updateReminders(_ schedule: ReminderSchedule) {
        reminders = schedule
        planner.schedule = schedule
        config.reminders = schedule
        if demo == nil { config.save() }
    }

    // MARK: Presence and muting

    /// Last keyboard/mouse input on the Mac; works without any permission.
    private static func lastInput(now: Date) -> Date {
        let anyInput = CGEventType(rawValue: ~0)!
        return now.addingTimeInterval(-CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput))
    }

    private func currentPresence(lastPrompt: Date?, now: Date) -> Presence {
        let defaults = UserDefaults.standard
        var mutedUntil = defaults.object(forKey: "mutedUntil") as? Date
        var muteSince = defaults.object(forKey: "mutedUntilReturnSince") as? Date
        let activity = [Self.lastInput(now: now), lastPrompt].compactMap { $0 }.max()
        // Expired mutes are forgotten, so the popover does not keep showing them.
        if let until = mutedUntil, until <= now { defaults.removeObject(forKey: "mutedUntil"); mutedUntil = nil }
        if let since = muteSince, let activity, activity > since {
            defaults.removeObject(forKey: "mutedUntilReturnSince"); muteSince = nil
        }
        return Presence(lastActivity: activity, mutedUntil: mutedUntil, mutedUntilReturnSince: muteSince)
    }

    /// nil hours = until the author is back. A minute of grace, so the click itself (and moving
    /// away from the Mac) does not count as coming back.
    func mute(hours: Double?) {
        let defaults = UserDefaults.standard
        if let hours {
            defaults.set(Date().addingTimeInterval(hours * 3600), forKey: "mutedUntil")
        } else {
            defaults.set(Date().addingTimeInterval(60), forKey: "mutedUntilReturnSince")
        }
        refresh()
    }

    func unmute() {
        UserDefaults.standard.removeObject(forKey: "mutedUntil")
        UserDefaults.standard.removeObject(forKey: "mutedUntilReturnSince")
        refresh()
    }

    var isQuietNow: Bool { planner.isQuiet(presence, now: Date()) }
    var isAwayNow: Bool { presence.isAway(now: Date(), after: reminders.awayAfterMinutes) }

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
