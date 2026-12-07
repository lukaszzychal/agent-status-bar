import XCTest
@testable import AgentStatus
import AgentStatusCore

final class AppSettingsTests: XCTestCase {
    // MARK: language

    func test_language_followsFirstSupportedPreference() {
        XCTAssertEqual(UILanguage.resolve(["pl-PL", "en-US"]), .pl)
        XCTAssertEqual(UILanguage.resolve(["de-DE", "en-GB", "pl"]), .en)
        XCTAssertEqual(UILanguage.resolve(["de-DE"]), .en, "unsupported languages fall back to English")
        XCTAssertEqual(UILanguage.resolve([]), .en)
    }

    // MARK: launch options

    func test_launchOptions_readFlags_andIgnoreTheProgramPath() {
        let options = LaunchOptions(["/path/AgentStatus", "--demo", "--open-board"])
        XCTAssertTrue(options.demo)
        XCTAssertTrue(options.openBoard)
        XCTAssertFalse(options.demoPhone)
        XCTAssertFalse(LaunchOptions(["--demo"]).demo, "the first argument is the program itself")
    }

    // MARK: mute

    private func mutes() -> MuteSettings {
        let suite = "agent-status-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        return MuteSettings(defaults: defaults)
    }

    func test_muteForHours_endsByItself() {
        let m = mutes(), t0 = Date(timeIntervalSince1970: 1_000_000)
        m.mute(hours: 2, now: t0)
        XCTAssertTrue(m.presence(lastActivity: t0, now: t0.addingTimeInterval(3600)).isMuted(now: t0.addingTimeInterval(3600)))
        let later = t0.addingTimeInterval(3 * 3600)
        XCTAssertNil(m.presence(lastActivity: later, now: later).mutedUntil, "an expired mute is forgotten")
    }

    func test_muteUntilBack_survivesTheClick_butEndsWithLaterActivity() {
        let m = mutes(), t0 = Date(timeIntervalSince1970: 1_000_000)
        m.mute(hours: nil, now: t0)
        // The click itself, a few seconds later, is not "coming back".
        XCTAssertTrue(m.presence(lastActivity: t0.addingTimeInterval(5), now: t0.addingTimeInterval(5)).isMuted(now: t0.addingTimeInterval(5)))
        // Activity the next morning ends it.
        let morning = t0.addingTimeInterval(9 * 3600)
        XCTAssertFalse(m.presence(lastActivity: morning, now: morning).isMuted(now: morning))
    }

    func test_unmute_clearsBothKinds() {
        let m = mutes(), t0 = Date()
        m.mute(hours: 1, now: t0)
        m.mute(hours: nil, now: t0)
        m.unmute()
        XCTAssertFalse(m.presence(lastActivity: t0, now: t0).isMuted(now: t0))
    }

    // MARK: cards moved by hand

    private func card(_ id: String, updatedAt: Date) -> AgentSession {
        AgentSession(id: id, name: id, project: "p", cwd: nil, accounts: ["k"], kind: .background,
                     status: .needsInput, summary: "", updatedAt: updatedAt, subagents: [])
    }

    func test_placements_surviveARestart() {
        let suite = "agent-status-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        BoardPlacements(defaults: defaults).save(["a": ManualPlacement(lane: .dormant, at: t0)])
        XCTAssertEqual(BoardPlacements(defaults: defaults).load(), ["a": ManualPlacement(lane: .dormant, at: t0)])
    }

    func test_demoPlacements_areNotSaved() {
        let store = BoardPlacements(defaults: nil)
        store.save(["a": ManualPlacement(lane: .dormant, at: Date())])
        XCTAssertEqual(store.load(), [:])
    }

    func test_prune_dropsPlacementsTheSessionMovedPast_andVeryOldOnes() {
        let t0 = Date(timeIntervalSince1970: 10_000_000)
        let items = ["quiet": ManualPlacement(lane: .dormant, at: t0),
                     "resumed": ManualPlacement(lane: .dormant, at: t0),
                     "gone": ManualPlacement(lane: .dormant, at: t0),
                     "ancient": ManualPlacement(lane: .dormant, at: t0.addingTimeInterval(-40 * 24 * 3600))]
        let sessions = [card("quiet", updatedAt: t0.addingTimeInterval(-60)), card("resumed", updatedAt: t0.addingTimeInterval(60))]
        let kept = BoardPlacements.pruned(items, sessions: sessions, now: t0.addingTimeInterval(120))
        XCTAssertEqual(Set(kept.keys), ["quiet", "gone"], "a session missing from the reading keeps its placement")
    }
}
