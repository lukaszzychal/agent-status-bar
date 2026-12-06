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
        store = StatusStore()
        store.onNotificationClick = { [weak self] in self?.showBoard() }
        Self.seedPosition()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = Self.autosaveName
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
        }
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
            window.setFrameAutosaveName("reminders")
            reminderSettings = window
        }
        reminderSettings?.makeKeyAndOrderFront(nil)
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
            window.setFrameAutosaveName("board")
            board = window
        }
        board?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
