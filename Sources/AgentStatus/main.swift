import AppKit

// Plain AppKit start-up. A SwiftUI `App` needs at least one scene; with only an empty
// Settings scene, clicking a notification activated the app and opened that empty window.
let options = LaunchOptions()
if options.dump { DumpCommand.run() }

MainActor.assumeIsolated {   // top-level code runs on the main thread
    let app = NSApplication.shared
    SingleInstance.claim(isDemo: options.demo)
    let controller = MenuBarController(options: options)
    app.delegate = controller
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    withExtendedLifetime(controller) { app.run() }   // the delegate property is weak
}
