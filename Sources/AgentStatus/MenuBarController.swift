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
    private var bag: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = StatusStore()
        Self.seedPosition()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = Self.autosaveName
        item.behavior = []   // Cmd-drag can move it, but not remove it by accident
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.imagePosition = .imageLeading

        popover.behavior = .transient
        let content = NSHostingController(
            rootView: PopoverView(store: store, openBoard: { [weak self] in self?.showBoard() }))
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
        button.image = MenuBarLabel.dot(summary.status)
        button.title = summary.attentionCount > 0 ? " \(summary.attentionCount)" : ""
        let label = summary.status.map { "Agenci: \($0.label), wymaga uwagi: \(summary.attentionCount)" } ?? "Agenci: brak sesji"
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
