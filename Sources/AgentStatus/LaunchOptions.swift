import Foundation

/// Command line flags, read once at start-up (see README, "Demo mode").
struct LaunchOptions: Sendable {
    var dump = false
    /// Made-up sessions instead of Claude's files, for screenshots and video.
    var demo = false
    /// Let the demo send phone pushes too (off by default).
    var demoPhone = false
    var backdrop = false
    var openPopover = false
    /// Open the popover with its settings panel (phone, login, about).
    var openSettings = false
    var openBoard = false
    var openReminders = false
    var openHelp = false
    var tour = false

    init(_ arguments: [String] = CommandLine.arguments) {
        let flags = Set(arguments.dropFirst())
        dump = flags.contains("--dump")
        demo = flags.contains("--demo")
        demoPhone = flags.contains("--demo-ntfy")
        backdrop = flags.contains("--demo-backdrop")
        openPopover = flags.contains("--open-popover") || flags.contains("--open-settings")
        openSettings = flags.contains("--open-settings")
        openBoard = flags.contains("--open-board")
        openReminders = flags.contains("--open-reminders")
        openHelp = flags.contains("--open-help")
        tour = flags.contains("--demo-tour")
    }
}
