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

    private let options: LaunchOptions
    private var store: StatusStore!
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private var board: NSWindow?
    private var reminderSettings: NSWindow?
    private var help: NSWindow?
    private var bag: Set<AnyCancellable> = []
    /// Steps the `rotating` style through the groups; runs only while that style is chosen.
    private var rotation: Timer?
    private var rotationFrame = 0

    init(options: LaunchOptions) {
        self.options = options
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = Self.makeStore(options)
        store.onNotificationClick = { [weak self] in self?.showBoard() }
        // A demo run must not move the regular icon's saved place in the menu bar.
        let name = options.demo ? "AgentStatusDemo" : Self.autosaveName
        Self.seedPosition(name)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = name
        item.behavior = []   // Cmd-drag can move it, but not remove it by accident
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.imagePosition = .imageLeading

        popover.behavior = .transient
        let content = NSHostingController(
            rootView: PopoverView(store: store, openBoard: { [weak self] in self?.showBoard() },
                                  openReminders: { [weak self] in self?.showReminderSettings() },
                                  openHelp: { [weak self] in self?.showHelp() },
                                  showPhone: options.openSettings))
        content.sizingOptions = [.preferredContentSize]   // popover follows the list's height
        popover.contentViewController = content

        store.$sessions.combineLatest(store.$lastRefresh, store.$placements)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateButton() }
            .store(in: &bag)
        store.$menuBarStyle
            .receive(on: RunLoop.main)
            .sink { [weak self] style in self?.styleChanged(style) }
            .store(in: &bag)
        updateButton()
        if options.demo {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.openForDemo() }
            // A forgotten demo must not stay in the menu bar; the regular copy comes back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) { NSApp.terminate(nil) }
        }
    }

    /// Claude's files, or the made-up demo sessions (which save nothing and, unless asked, push nothing).
    private static func makeStore(_ options: LaunchOptions) -> StatusStore {
        var config = AppConfig.load()
        guard options.demo else { return StatusStore(config: config, source: ClaudeFilesSource(config: config)) }
        if !options.demoPhone { config.ntfy.enabled = false }
        return StatusStore(config: config, source: DemoScenario(start: Date()), savesConfig: false)
    }

    // MARK: Demo capture (`--demo` plus these flags), for portfolio screenshots and video

    private var backdrop: NSWindow?

    private func openForDemo() {
        // A menu bar app is not active by itself; without this its windows open behind others
        // and a transient popover closes at once.
        NSApp.activate(ignoringOtherApps: true)
        popover.behavior = .applicationDefined
        if options.backdrop { showBackdrop() }
        if options.openBoard { showBoard() }
        if options.openReminders { showReminderSettings() }
        if options.openHelp { showHelp() }
        if options.openPopover { togglePopover() }
        if options.tour { playTour() }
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

    /// Without a saved place, new items start at the left end, which the notch hides.
    private static func seedPosition(_ name: String) {
        let key = "NSStatusItem Preferred Position \(name)"
        if UserDefaults.standard.object(forKey: key) == nil {
            UserDefaults.standard.set(initialPosition, forKey: key)
        }
    }

    private func updateButton() {
        guard let button = item?.button else { return }
        let summary = store.summary
        button.image = MenuBarBadge.image(summary, limit: store.limitSign, style: store.menuBarStyle, frame: rotationFrame)
        button.title = ""
        let paused = store.pausedAccounts.map {
            tr("\($0.account): limit do \(clockTime($0.resetsAt))", "\($0.account): limit until \(clockTime($0.resetsAt))")
        }
        let label = MenuBarBadge.description(summary, paused: paused)
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }

    private func styleChanged(_ style: MenuBarStyle) {
        rotation?.invalidate()
        rotation = nil
        rotationFrame = 0
        if style == .rotating {
            rotation = Timer.scheduledTimer(withTimeInterval: MenuBarStyle.rotationInterval, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.rotationFrame &+= 1
                    self.updateButton()
                }
            }
        }
        // @Published fires before the new value is stored, so draw on the next turn of the run loop.
        DispatchQueue.main.async { [weak self] in self?.updateButton() }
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
        if options.demo { SingleInstance.restoreReplacedApp() }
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
            window.title = tr("Przypomnienia", "Reminders")
            window.styleMask.insert(.resizable)
            window.isReleasedWhenClosed = false
            // Fit the whole form; a saved frame from an older, shorter layout cut off its last lines.
            if let fitting = window.contentViewController?.view.fittingSize, fitting.height > 0 {
                window.setContentSize(fitting)
                window.contentMinSize = NSSize(width: fitting.width, height: min(fitting.height, 520))
            }
            if !options.demo { window.setFrameAutosaveName("reminders") }
            reminderSettings = window
        }
        reminderSettings?.makeKeyAndOrderFront(nil)
        reminderSettings?.makeFirstResponder(nil)   // no focus ring on the first control
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showBoard() {
        popover.performClose(nil)
        if board == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: BoardView(store: store, openHelp: { [weak self] in self?.showHelp() })))
            window.title = tr("Tablica agentów", "Agent board")
            window.setContentSize(NSSize(width: 1180, height: 680))
            window.styleMask.insert([.resizable, .miniaturizable])
            window.isReleasedWhenClosed = false
            if !options.demo { window.setFrameAutosaveName("board") }
            board = window
        }
        board?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showHelp() {
        popover.performClose(nil)
        if help == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: HelpView(store: store)))
            window.title = tr("Agent Status – pomoc", "Agent Status – help")
            window.setContentSize(NSSize(width: 640, height: 760))
            window.styleMask.insert([.resizable, .miniaturizable])
            window.isReleasedWhenClosed = false
            if !options.demo { window.setFrameAutosaveName("help") }
            help = window
        }
        help?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
