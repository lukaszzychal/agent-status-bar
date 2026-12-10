import Foundation
import AgentStatusCore
import UserNotifications

/// Pushes to the author's phone through ntfy (https://ntfy.sh): the ntfy app subscribes to the topic.
struct NtfyPublisher {
    let config: NtfyConfig

    func shouldSend(_ change: StatusChange) -> Bool {
        guard config.enabled, !config.topic.isEmpty else { return false }
        return change.to.needsAttention || (config.notifyDone && change.to == .done)
    }

    func send(_ change: StatusChange) {
        guard shouldSend(change) else { return }
        let s = change.session
        publish(title: Self.title(change), message: s.displaySummary.isEmpty ? s.project : s.displaySummary,
                priority: change.to == .done ? 3 : 4, tags: [Self.tag(change.to)])
    }

    /// One push after quiet hours with everything that still needs the author.
    func sendDigest(_ sessions: [AgentSession]) {
        guard config.enabled, !config.topic.isEmpty, !sessions.isEmpty else { return }
        publish(title: MacNotifier.digestTitle(sessions), message: sessions.map { "• \($0.name)" }.joined(separator: "\n"),
                priority: 4, tags: ["bell"])
    }

    /// Account-wide news, e.g. a usage limit reached or over.
    func sendNotice(_ notice: LimitNotice) {
        guard config.enabled, !config.topic.isEmpty else { return }
        publish(title: notice.title, message: notice.body, priority: 3, tags: [notice.tag])
    }

    func sendTest(completion: @escaping (Bool) -> Void) {
        publish(title: "Agent Status: test", message: tr("Powiadomienia z Maca działają.", "Notifications from the Mac work."), priority: 3,
                tags: ["white_check_mark"], completion: completion)
    }

    /// JSON publishing keeps Polish characters intact; HTTP headers would not.
    private func publish(title: String, message: String, priority: Int, tags: [String],
                         completion: ((Bool) -> Void)? = nil) {
        guard let url = URL(string: config.server) else { completion?(false); return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "topic": config.topic, "title": title, "message": message, "priority": priority, "tags": tags,
        ])
        URLSession.shared.dataTask(with: request) { _, response, error in
            let ok = error == nil && (response as? HTTPURLResponse)?.statusCode == 200
            if !ok { NSLog("ntfy publish failed: \(error?.localizedDescription ?? "HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")") }
            completion?(ok)
        }.resume()
    }

    static func title(_ change: StatusChange) -> String {
        let prefix = change.isReminder ? tr("Nadal czeka", "Still waiting") : change.to.title
        return "\(prefix): \(change.session.name)"
    }

    /// ntfy turns these tag names into emoji.
    static func tag(_ status: SessionStatus) -> String {
        switch status {
        case .needsInput: return "yellow_circle"   // same yellow as the menu bar
        case .error: return "red_circle"
        case .running: return "large_blue_circle"
        case .done: return "green_circle"
        }
    }
}

/// Banners in macOS Notification Centre. Needs the app bundle (scripts/build-app.sh).
final class MacNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// Called when the author clicks a banner.
    var onClick: (() -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let open = onClick
        DispatchQueue.main.async { open?() }
        completionHandler()
    }

    /// Show banners even while the board window is in front.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    func requestPermission() {
        center?.delegate = self
        center?.requestAuthorization(options: [.alert, .sound]) { _, error in
            if let error { NSLog("notification permission: \(error.localizedDescription)") }
        }
    }

    static func digestTitle(_ sessions: [AgentSession]) -> String {
        let waiting = sessions.filter { $0.status == .needsInput }.count
        let failed = sessions.filter { $0.status == .error }.count
        let parts = [waiting > 0 ? tr("czeka na Ciebie: \(waiting)", "waiting for you: \(waiting)") : nil,
                     failed > 0 ? tr("błąd: \(failed)", "error: \(failed)") : nil].compactMap { $0 }
        return tr("Podsumowanie: ", "Summary: ") + parts.joined(separator: ", ")
    }

    func sendDigest(_ sessions: [AgentSession]) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = Self.digestTitle(sessions)
        content.body = sessions.map { "• \($0.name)" }.joined(separator: "\n")
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "digest-\(Date().timeIntervalSince1970)", content: content, trigger: nil))
    }

    func sendNotice(_ notice: LimitNotice) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: "limit-\(Date().timeIntervalSince1970)", content: content, trigger: nil))
    }

    func send(_ change: StatusChange) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = NtfyPublisher.title(change)
        content.subtitle = [change.session.project, change.session.accounts.joined(separator: ", ")]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        content.body = change.session.displaySummary
        content.sound = change.to == .done ? UNNotificationSound(named: UNNotificationSoundName("Glass.aiff"))
                                           : UNNotificationSound.default
        content.interruptionLevel = change.to.needsAttention ? .timeSensitive : .active
        let request = UNNotificationRequest(identifier: "\(change.session.id)-\(change.to.rawValue)-\(Date().timeIntervalSince1970)",
                                            content: content, trigger: nil)
        center.add(request)
    }
}

/// The words of a per-account usage-limit notice, shared by the Mac and the phone.
struct LimitNotice {
    let title: String
    let body: String
    /// ntfy tag (shown as an emoji).
    let tag: String

    init(_ event: UsageLimitEvent) {
        switch event {
        case .reached(let account, let resetsAt, let sessions):
            title = tr("\(account): limit wykorzystany", "\(account): usage limit reached")
            body = tr("Odblokuje się o \(clockTime(resetsAt)). Wstrzymane sesje: \(sessions).",
                      "It resets at \(clockTime(resetsAt)). Paused sessions: \(sessions).")
            tag = "pause_button"
        case .lifted(let account, let sessions):
            title = tr("\(account) znowu działa", "\(account) works again")
            body = sessions > 0
                ? tr("Limit minął. Sesje do wznowienia: \(sessions).", "The limit is over. Sessions to resume: \(sessions).")
                : tr("Limit minął.", "The limit is over.")
            tag = "arrow_forward"
        }
    }
}
