import XCTest
import AgentStatusCore
@testable import AgentStatus

final class MenuBarBadgeTests: XCTestCase {
    private func summary(waiting: Int = 0, error: Int = 0, running: Int = 0, done: Int = 0) -> MenuBarSummary {
        var sessions: [AgentSession] = []
        for (status, count) in [(SessionStatus.needsInput, waiting), (.error, error), (.running, running), (.done, done)] {
            for i in 0..<count {
                sessions.append(AgentSession(id: "\(status)-\(i)", name: "s", project: "p", cwd: nil, accounts: ["k"], kind: .background,
                                             status: status, summary: "", updatedAt: Date(), subagents: []))
            }
        }
        return MenuBarSummary(sessions)
    }

    func test_groups_comeMostUrgentFirst_andSkipEmptyStates() {
        // Given one waiting, no errors, five running and two paused accounts
        let groups = MenuBarBadge.groups(summary(waiting: 1, running: 5), limit: .init(count: 2))

        // Then the order is waiting, running, pause, and the empty error state is left out
        XCTAssertEqual(groups, [.init(mark: .status(.needsInput), label: "1"),
                                .init(mark: .status(.running), label: "5"),
                                .init(mark: .limit, label: "2")])
    }

    func test_groups_singleAccountPause_hasNoNumber() {
        XCTAssertEqual(MenuBarBadge.groups(summary(), limit: .init(count: nil)), [.init(mark: .limit, label: "")])
    }

    func test_mostUrgent_showsOnlyTheFirstGroup() {
        let groups = MenuBarBadge.groups(summary(waiting: 1, error: 1, running: 5), limit: nil)

        XCTAssertEqual(MenuBarBadge.visible(groups, style: .mostUrgent, frame: 7), [groups[0]])
    }

    func test_rotating_cyclesThroughGroups_andWrapsAround() {
        let groups = MenuBarBadge.groups(summary(waiting: 1, error: 1, running: 5), limit: nil)

        let shown = (0..<4).map { MenuBarBadge.visible(groups, style: .rotating, frame: $0) }

        XCTAssertEqual(shown, [[groups[0]], [groups[1]], [groups[2]], [groups[0]]])
    }

    func test_fullStyles_showEveryGroup() {
        let groups = MenuBarBadge.groups(summary(waiting: 1, error: 1, running: 5), limit: .init(count: 2))
        for style in [MenuBarStyle.dots, .pills, .numbersSpaced, .numbersSlashed] {
            XCTAssertEqual(MenuBarBadge.visible(groups, style: style, frame: 3), groups, "\(style)")
        }
    }

    func test_nothingToShow_fallsBackToTheSingleDot_inEveryStyle() {
        for style in MenuBarStyle.allCases {
            XCTAssertEqual(MenuBarBadge.image(summary(done: 2), style: style).size.width, 13, "\(style)")
        }
    }

    func test_compactStyles_areNarrowerThanDots() {
        let s = summary(waiting: 1, error: 1, running: 5)
        let limit = MenuBarBadge.LimitSign(count: 2)
        let dots = MenuBarBadge.image(s, limit: limit, style: .dots).size.width

        for style in [MenuBarStyle.pills, .numbersSpaced, .numbersSlashed, .mostUrgent, .rotating] {
            XCTAssertLessThan(MenuBarBadge.image(s, limit: limit, style: style).size.width, dots, "\(style)")
        }
    }

    func test_rotating_keepsTheSameWidthInEveryFrame() {
        // A wide group ("12") next to narrow ones must not make the item jump between frames
        let s = summary(waiting: 1, running: 12)
        let widths = Set((0..<2).map { MenuBarBadge.image(s, style: .rotating, frame: $0).size.width })

        XCTAssertEqual(widths.count, 1)
    }
}
