import AppKit

// Plain AppKit start-up. A SwiftUI `App` needs at least one scene; with only an empty
// Settings scene, clicking a notification activated the app and opened that empty window.
if CommandLine.arguments.contains("--dump") { DumpCommand.run() }

MainActor.assumeIsolated {   // top-level code runs on the main thread
    let app = NSApplication.shared
    SingleInstance.claim(isDemo: CommandLine.arguments.contains("--demo"))
    let controller = MenuBarController()
    app.delegate = controller
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    withExtendedLifetime(controller) { app.run() }   // the delegate property is weak
}
