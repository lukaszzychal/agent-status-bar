import AppKit
import SwiftUI
import Combine
import AgentStatusCore

/// Owns the menu bar item, its popover and the board window.
@MainActor
final class MenuBarController: NSObject, NSApplicationDelegate {
    /// Fixed name so macOS remembers where the item sits, including after the author Cmd-drags it.
    static let autosaveName = "AgentStatus"
    /// Distance from the right screen edge, in points, used only until macOS has a saved place.
    /// Close to the clock: on a notched screen with many icons the left end is hidden under the notch.
    static let initialPosition = 120.0

    private var store: StatusStore!
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private var board: NSWindow?
    private var reminderSettings: NSWindow?
    private var bag: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = CommandLine.arguments.contains("--demo") ? StatusStore(demo: DemoScenario(start: Date())) : StatusStore()
        store.onNotificationClick = { [weak self] in self?.showBoard() }
        Self.seedPosition()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // A demo run must not move the regular icon's saved place in the menu bar.
        item.autosaveName = store.isDemo ? "AgentStatusDemo" : Self.autosaveName
        item.behavior = []   // Cmd-drag can move it, but not remove it by accident
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.imagePosition = .imageLeading

        popover.behavior = .transient
        let content = NSHostingController(
            rootView: PopoverView(store: store, openBoard: { [weak self] in self?.showBoard() },
                                  openReminders: { [weak self] in self?.showReminderSettings() }))
        content.sizingOptions = [.preferredContentSize]   // popover follows the list's height
        popover.contentViewController = content

        store.$sessions.combineLatest(store.$lastRefresh)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateButton() }
            .store(in: &bag)
        updateButton()
        if store.isDemo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.openForDemo() }
            // A forgotten demo must not stay in the menu bar; the regular copy comes back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { NSApp.terminate(nil) }
        }
    }

    // MARK: Demo capture (`--demo` plus these flags), for portfolio screenshots and video

    private var backdrop: NSWindow?

    private func openForDemo() {
        let args = CommandLine.arguments
        // A menu bar app is not active by itself; without this its windows open behind others
        // and a transient popover closes at once.
        NSApp.activate(ignoringOtherApps: true)
        popover.behavior = .applicationDefined
        if args.contains("--demo-backdrop") { showBackdrop() }
        if args.contains("--open-board") { showBoard() }
        if args.contains("--open-reminders") { showReminderSettings() }
        if args.contains("--open-popover") { togglePopover() }
        if args.contains("--demo-tour") { playTour() }
    }

    /// The portfolio video, in step with DemoScenario: the popover while a session starts to wait
    /// (12 s), then the board while it is answered (30 s) and another one finishes (42 s).
    private func playTour() {
        togglePopover()
        DispatchQueue.main.asyncAfter(deadline: .now() + 21) { [weak self] in self?.showBoard() }
    }

    /// A plain full-screen background, so captures never show the author's own windows.
    private func showBackdrop() {
        guard let screen = NSScreen.main else { return }
        let window = NSWindow(contentRect: screen.visibleFrame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: LinearGradient(
            colors: [Color(red: 0.20, green: 0.27, blue: 0.40), Color(red: 0.36, green: 0.44, blue: 0.55)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        backdrop = window
    }

    private static func seedPosition() {
        let key = "NSStatusItem Preferred Position \(autosaveName)"
        if UserDefaults.standard.object(forKey: key) == nil {
            UserDefaults.standard.set(initialPosition, forKey: key)
        }
    }

    private func updateButton() {
        guard let button = item?.button else { return }
        let summary = store.summary
        button.image = MenuBarLabel.badge(summary)
        button.title = ""
        let label = "Agenci: czeka na Ciebie \(summary.waitingCount), błąd \(summary.errorCount), w trakcie \(summary.runningCount)"
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    @objc private func togglePopover() {
        guard let button = item.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            popover.contentViewController?.view.window?.makeFirstResponder(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if store.isDemo { SingleInstance.restoreReplacedApp() }
    }

    /// Opening the app again (Finder, Spotlight) shows the board instead of nothing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showBoard()
        return false
    }

    private func showReminderSettings() {
        popover.performClose(nil)
        if reminderSettings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: ReminderSettingsView(store: store)))
            window.title = "Przypomnienia"
            window.styleMask.insert(.resizable)
            window.isReleasedWhenClosed = false
            // Fit the whole form; a saved frame from an older, shorter layout cut off its last lines.
            if let fitting = window.contentViewController?.view.fittingSize, fitting.height > 0 {
                window.setContentSize(fitting)
                window.contentMinSize = NSSize(width: fitting.width, height: min(fitting.height, 520))
            }
            if !store.isDemo { window.setFrameAutosaveName("reminders") }
            reminderSettings = window
        }
        reminderSettings?.makeKeyAndOrderFront(nil)
        reminderSettings?.makeFirstResponder(nil)   // no focus ring on the first control
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showBoard() {
        popover.performClose(nil)
        if board == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: BoardView(store: store)))
            window.title = "Tablica agentów"
            window.setContentSize(NSSize(width: 1180, height: 680))
            window.styleMask.insert([.resizable, .miniaturizable])
            window.isReleasedWhenClosed = false
            if !store.isDemo { window.setFrameAutosaveName("board") }
            board = window
        }
        board?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
