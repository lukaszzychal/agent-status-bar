import Foundation
import AgentStatusCore
import ServiceManagement
import SwiftUI
import CoreGraphics

/// The app's state: reads the sessions every few seconds, decides what to announce and sends it
/// to the Mac and the phone. Where sessions come from (Claude's files or the demo) is injected.
@MainActor
final class StatusStore: ObservableObject {
    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var lastRefresh: Date?
    @Published var phoneTestResult: String?
    @Published private(set) var hookInstalled = false
    @Published private(set) var reminders: ReminderSchedule
    @Published private(set) var presence = Presence()
    /// Cards the author moved by hand (to "dormant" or back out), by session id.
    @Published private(set) var placements: [String: ManualPlacement]
    /// How the menu bar item shows the counts; kept in UserDefaults (not in the demo).
    @Published var menuBarStyle: MenuBarStyle {
        didSet { if savesConfig { UserDefaults.standard.set(menuBarStyle.rawValue, forKey: Self.menuBarStyleKey) } }
    }
    private static let menuBarStyleKey = "menuBarStyle"

    private(set) var config: AppConfig
    private let refresher: SessionRefresher
    /// False in the demo: settings changed there are not written to config.json.
    private let savesConfig: Bool
    private var planner: AlertPlanner
    private var limitWatch = UsageLimitWatch()
    private let ntfy: NtfyPublisher
    private let mac = MacNotifier()
    private let mutes = MuteSettings()
    private let placementStore: BoardPlacements
    private var timer: Timer?

    /// What a click on a macOS notification opens (the board).
    var onNotificationClick: (() -> Void)? {
        get { mac.onClick }
        set { mac.onClick = newValue }
    }

    init(config: AppConfig, source: SessionSource, savesConfig: Bool = true) {
        self.config = config
        refresher = SessionRefresher(source: source)
        self.savesConfig = savesConfig
        placementStore = BoardPlacements(defaults: savesConfig ? .standard : nil)
        placements = placementStore.load()
        menuBarStyle = savesConfig ? UserDefaults.standard.string(forKey: Self.menuBarStyleKey).flatMap(MenuBarStyle.init) ?? .dots : .dots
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

    // MARK: Sessions and lanes

    /// Sessions the author put to sleep, and ones paused by a usage limit, do not count in the menu bar.
    var summary: MenuBarSummary { MenuBarSummary(sessions.filter { !isSleptByHand($0) && !$0.isPausedByLimit }) }

    /// The pause sign in the menu bar: counts paused accounts, but only when there is more than one account.
    var limitSign: MenuBarBadge.LimitSign? {
        let paused = UsageLimitWatch.pausedAccountNames(sessions).count
        guard paused > 0 else { return nil }
        return MenuBarBadge.LimitSign(count: config.accounts.count > 1 ? paused : nil)
    }

    /// Accounts paused by their usage limit right now, for one line each instead of a card's worth of noise.
    var pausedAccounts: [(account: String, resetsAt: Date, sessions: Int)] {
        UsageLimitWatch.pausedAccounts(sessions).map { ($0.key, $0.value.resetsAt, $0.value.sessions) }.sorted { $0.account < $1.account }
    }
    var dormantAfter: TimeInterval { config.dormantAfter }

    func lane(of session: AgentSession) -> BoardLane {
        BoardLane.of(session, now: lastRefresh ?? Date(), dormantAfter: dormantAfter, placement: placements[session.id])
    }

    private func isSleptByHand(_ session: AgentSession) -> Bool {
        guard let p = placements[session.id], p.lane == .dormant else { return false }
        return !p.isStale(for: session)
    }

    /// Moves a card by hand: to "dormant", or out of it. Any other move is refused (see `BoardLane.canMove`).
    @discardableResult
    func move(_ session: AgentSession, to target: BoardLane) -> Bool {
        let now = Date()
        guard BoardLane.canMove(session, from: lane(of: session), to: target) else { return false }
        placements[session.id] = target == .dormant
            ? ManualPlacement(lane: .dormant, at: now)
            : ManualPlacement.waking(session, now: now, dormantAfter: dormantAfter)
        placementStore.save(placements)
        return true
    }

    func canMove(_ session: AgentSession, to target: BoardLane) -> Bool {
        BoardLane.canMove(session, from: lane(of: session), to: target)
    }

    /// "Put to sleep" or "wake up" for a card's menu, or nil when neither applies (a running agent).
    func laneAction(for session: AgentSession) -> LaneAction? {
        if lane(of: session) == .dormant {
            return LaneAction(title: tr("Wybudź", "Wake up")) { [weak self] in self?.move(session, to: BoardLane.awake(session)) }
        }
        guard canMove(session, to: .dormant) else { return nil }
        return LaneAction(title: tr("Uśpij", "Put to sleep")) { [weak self] in self?.move(session, to: .dormant) }
    }

    @discardableResult
    func moveSession(id: String, to target: BoardLane) -> Bool {
        guard let session = sessions.first(where: { $0.id == id }) else { return false }
        return move(session, to: target)
    }

    func sessions(in lane: BoardLane) -> [AgentSession] {
        let list = sessions.filter { self.lane(of: $0) == lane }
        return lane == .dormant ? list.sorted { $0.updatedAt > $1.updatedAt } : list
    }

    var activeSessions: [AgentSession] { sessions.filter { lane(of: $0) != .dormant } }

    func refresh() {
        refresher.refresh { [weak self] reading, now in self?.apply(reading, now: now) }
    }

    private func apply(_ reading: SessionReading, now: Date) {
        let current = mutes.presence(lastActivity: Self.lastActivity(now: now, lastPrompt: reading.lastPrompt), now: now)
        if current != presence { presence = current }
        let kept = BoardPlacements.pruned(placements, sessions: reading.sessions, now: now)
        if kept != placements { placements = kept; placementStore.save(kept) }
        // The planner sees every session, so waking one by hand does not replay its old news;
        // what concerns a session the author put to sleep is just not sent.
        var plan = planner.plan(reading.sessions, presence: current, now: now)
        // Limits are announced once per account (below), not once per session.
        plan.changes.removeAll { isSleptByHand($0.session) || $0.session.isAffectedByLimit }
        plan.digest.removeAll { isSleptByHand($0) || $0.isAffectedByLimit }
        let limitEvents = limitWatch.update(reading.sessions)
        if !planner.isQuiet(current, now: now) {
            for event in limitEvents {
                mac.sendNotice(LimitNotice(event))
                ntfy.sendNotice(LimitNotice(event))
            }
        }
        for change in plan.changes {
            mac.send(change)
            ntfy.send(change)
        }
        if !plan.digest.isEmpty {
            mac.sendDigest(plan.digest)
            ntfy.sendDigest(plan.digest)
        }
        if reading.sessions != sessions { sessions = reading.sessions }
        if reading.hookInstalled != hookInstalled { hookInstalled = reading.hookInstalled }
        lastRefresh = now
    }

    // MARK: Reminders, presence and muting

    /// Saved at once, so the settings window needs no "Save" button.
    func updateReminders(_ schedule: ReminderSchedule) {
        reminders = schedule
        planner.schedule = schedule
        config.reminders = schedule
        if savesConfig { config.save() }
    }

    /// Last keyboard or mouse input on the Mac (works without any permission), or the last prompt to Claude.
    private static func lastActivity(now: Date, lastPrompt: Date?) -> Date? {
        let anyInput = CGEventType(rawValue: ~0)!   // documented "any event type" value
        let input = now.addingTimeInterval(-CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput))
        return [input, lastPrompt].compactMap { $0 }.max()
    }

    func mute(hours: Double?) {
        mutes.mute(hours: hours)
        refresh()
    }

    func unmute() {
        mutes.unmute()
        refresh()
    }

    var isMutedNow: Bool { presence.isMuted(now: Date()) }
    var isQuietNow: Bool { planner.isQuiet(presence, now: Date()) }
    var isAwayNow: Bool { presence.isAway(now: Date(), after: reminders.awayAfterMinutes) }

    // MARK: Phone

    var ntfySubscribeURL: String { "\(config.ntfy.server)/\(config.ntfy.topic)" }

    func sendPhoneTest() {
        phoneTestResult = tr("Wysyłam…", "Sending…")
        ntfy.sendTest { ok in
            Task { @MainActor in
                self.phoneTestResult = ok ? tr("Wysłano. Sprawdź telefon.", "Sent. Check your phone.")
                                          : tr("Nie udało się wysłać (sieć lub serwer ntfy).", "Could not send (network or ntfy server).")
            }
        }
    }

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
