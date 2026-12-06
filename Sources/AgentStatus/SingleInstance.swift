import AppKit

/// Only one copy of the app runs at a time; two copies meant two sets of menu bar dots and
/// every notification twice.
enum SingleInstance {
    /// The regular copy that a demo run replaced; it is started again when the demo ends.
    @MainActor static var replacedApp: URL?

    /// Call before anything is set up. A regular launch defers to the running copy (which shows
    /// its board) and exits. A demo launch (`--demo`) closes the running copy for the demo.
    @MainActor static func claim(isDemo: Bool) {
        guard let id = Bundle.main.bundleIdentifier else { return }   // `swift run`: no bundle
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != getpid() }
        guard !others.isEmpty else { return }

        if !isDemo {
            // Opening an app that is already running sends it a reopen event: it shows the board.
            if let url = others.first?.bundleURL { NSWorkspace.shared.open(url) }
            exit(0)
        }
        replacedApp = others.first { !isDemoRun($0) }?.bundleURL
        for app in others where !app.terminate() { app.forceTerminate() }
        let deadline = Date().addingTimeInterval(3)
        while others.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// After a demo: bring the regular copy back.
    @MainActor static func restoreReplacedApp() {
        guard let url = replacedApp else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    /// Demo copies run from the build folder; the regular one from ~/Applications.
    private static func isDemoRun(_ app: NSRunningApplication) -> Bool {
        app.bundleURL?.path.contains("/build/") ?? false
    }
}
