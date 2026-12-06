import Foundation
import AgentStatusCore

struct AccountConfig: Codable, Hashable, Sendable {
    var label: String
    var dir: String   // a Claude config dir, e.g. ~/.claude or ~/.claude-konto2
}

struct NtfyConfig: Codable {
    var enabled = true
    var server = "https://ntfy.sh"
    /// Anyone who knows the topic can read it, so it is long and random. Never commit it.
    var topic = ""
    /// Phone pushes for finished sessions too, not only for "waiting" and "error".
    var notifyDone = false
}

struct AppConfig: Codable {
    var accounts: [AccountConfig] = []
    var ntfy = NtfyConfig()
    /// Replaced by `reminders`; still decoded so older config files load.
    var reminderMinutes: Double?
    /// When and how often to remind about waiting sessions; created on first launch.
    var reminders: ReminderSchedule?
    var retentionHours: Double = 72
    var refreshSeconds: Double = 3
    /// Optional so configs written by older versions still decode.
    var dormantAfterHours: Double?
    /// Optional so configs written by older versions still decode.
    var needsInputColor: String?

    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/agent-status-bar/config.json")

    /// Loads the config, filling in what is missing (accounts, ntfy topic) and saving it back,
    /// so the author can edit one plain JSON file.
    static func load() -> AppConfig {
        let data = try? Data(contentsOf: fileURL)
        let decoded = data.flatMap { try? JSONDecoder().decode(AppConfig.self, from: $0) }
        if data != nil, decoded == nil {
            // Never overwrite a file the author broke by hand: it holds the ntfy topic.
            NSLog("config.json could not be read; using defaults without saving")
            return AppConfig()
        }
        var config = decoded ?? AppConfig()
        var changed = false
        if config.accounts.isEmpty {
            config.accounts = detectAccounts()
            changed = true
        }
        if config.reminders == nil {
            config.reminders = ReminderSchedule()   // every 10 min with backoff; follows the author's activity
            config.reminderMinutes = nil
            changed = true
        }
        if config.ntfy.topic.isEmpty {
            config.ntfy.topic = "agent-status-" + randomToken(length: 22)
            changed = true
        }
        if changed { config.save() }
        return config
    }

    /// Finished sessions idle longer than this sleep in their own column.
    var dormantAfter: TimeInterval { (dormantAfterHours ?? 6) * 3600 }

    /// Writes the file readable by the author only. A failure is logged: the change then lives
    /// until the app quits.
    func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            let data = try enc.encode(self)
            try FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: Self.fileURL, options: .atomic)
            // The topic works like a password for the phone feed.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.fileURL.path)
        } catch {
            NSLog("config.json not saved: \(error.localizedDescription)")
        }
    }

    /// Every ~/.claude* dir that has sessions or jobs: one per Claude account.
    static func detectAccounts() -> [AccountConfig] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path)) ?? []
        return names
            .filter { $0 == ".claude" || $0.hasPrefix(".claude-") }
            .filter { name in
                ["sessions", "jobs"].contains { FileManager.default.fileExists(atPath: home.appendingPathComponent(name).appendingPathComponent($0).path) }
            }
            .sorted()
            .map { AccountConfig(label: $0 == ".claude" ? tr("główne", "main") : String($0.dropFirst(".claude-".count)), dir: "~/" + $0) }
    }

    private static func randomToken(length: Int) -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
    }
}

extension String {
    var expandingTilde: String { (self as NSString).expandingTildeInPath }
}
