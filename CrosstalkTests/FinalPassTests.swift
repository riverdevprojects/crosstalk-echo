import SwiftUI
import XCTest
@testable import Crosstalk

/// Regressions for the December 24 final pass: the in-game Back on the Echo
/// picker, re-entrant game starts, Setup's count and VoiceOver wording, what a
/// saved party's hint promises, the tutorial pointer's stillness rules, and
/// the text-size cap. Every store uses its own throwaway defaults suite; none
/// of these tests can read or write the app's real stats, parties or theme.
final class FinalPassTests: XCTestCase {
    private let theme = WordTheme(id: "t", name: "Test", words: ["apple", "bridge", "candle"])
    private let fourNames = ["Ana", "Ben", "Cy", "Di"]
    private var suites: [String] = []

    override func tearDown() {
        for name in suites { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        suites = []
        super.tearDown()
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "final-pass-\(UUID())"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    // MARK: In-game Back

    /// The picker used to show a top Back that asked "End this game?" next to
    /// a Back to hints that went to the hint. Now Back is one step back
    /// everywhere: from the picker that is the hint, with nothing to confirm.
    @MainActor
    func testBackOnThePickerIsBackToHintsAndElsewhereAsksBeforeLeaving() {
        XCTAssertEqual(GameView.backAction(for: .reveal(teamIndex: 0)), .confirmLeavingGame)
        XCTAssertEqual(GameView.backAction(for: .reveal(teamIndex: 1)), .confirmLeavingGame)
        XCTAssertEqual(GameView.backAction(for: .hinting), .confirmLeavingGame)
        XCTAssertEqual(GameView.backAction(for: .pickWinner), .backToHints)
        XCTAssertEqual(GameView.backAction(for: .results(echo: Player(name: "Ana"))), .none)
    }

    /// What the picker's Back does to the session: exactly what Back to hints
    /// does, and a later confirm still counts the round once.
    func testPickerBackKeepsTheSameClueAndRecordsNothingUntilAnEchoIsChosen() throws {
        let defaults = isolatedDefaults()
        let stats = StatsStore(defaults: defaults)
        let session = GameSession(
            players: fourNames.map { Player(name: $0) }, theme: theme, rng: SeededRNG(seed: 4), stats: stats)
        for player in session.teams.flatMap(\.players) { session.markRevealed(player) }
        session.nextHint()
        let clue = session.currentHint

        session.exitRound()
        session.resumeHinting() // the action behind both Backs on the picker
        XCTAssertEqual(session.phase, .hinting)
        XCTAssertEqual(session.currentHint, clue)
        XCTAssertEqual(session.scores, [0, 0])
        XCTAssertNil(defaults.data(forKey: StatsStore.key), "Nothing saved by going back")

        session.exitRound()
        XCTAssertTrue(session.recordWinner(session.round.echoes[1]))
        XCTAssertEqual(stats.book.roundsCompleted, 1)
        XCTAssertEqual(stats.book.records[TextCleaning.key(clue.player.name)]?.hintSuccesses, 1,
                       "The clue showing when the Echo was chosen is credited")
    }

    // MARK: Re-entrant starts

    func testStartGameOnlyWorksFromSetupSoASecondTapCannotReplaceARunningGame() throws {
        let app = AppModel(stats: StatsStore(defaults: isolatedDefaults()), seed: 3)

        // Not from Home.
        app.startGame(names: fourNames, theme: theme)
        XCTAssertNil(app.session)
        XCTAssertEqual(app.screen, .home)

        app.screen = .setup
        app.startGame(names: fourNames, theme: theme)
        let first = try XCTUnwrap(app.session)
        XCTAssertEqual(app.screen, .game)
        for player in first.teams.flatMap(\.players) { first.markRevealed(player) }
        first.nextHint()

        // A second Start Game (a double tap) changes nothing: same game, same progress.
        app.startGame(names: ["Eve", "Fay", "Gus", "Hal"], theme: theme)
        XCTAssertTrue(app.session === first)
        XCTAssertEqual(first.phase, .hinting)
        XCTAssertEqual(first.hintNumber, 1)

        // Neither does a saved party tapped while the game is starting.
        XCTAssertFalse(app.loadParty(PartyTemplate(name: "Late", playerNames: ["Eve", "Fay", "Gus", "Hal"]), theme: theme))
        XCTAssertTrue(app.session === first)
        XCTAssertEqual(app.draftPlayers, [], "The setup list is untouched as well")

        // After leaving the game, Setup starts a fresh one again.
        app.goHome()
        app.screen = .setup
        app.startGame(names: fourNames, theme: theme)
        let second = try XCTUnwrap(app.session)
        XCTAssertFalse(second === first)
        XCTAssertEqual(second.phase, .reveal(teamIndex: 0))
    }

    // MARK: Setup wording

    @MainActor
    func testPlayerCountTextExplainsTheMinimumAndCountsUpToTheCap() {
        XCTAssertEqual(SetupView.countText(playerCount: 0), "Add 4 more to start.")
        XCTAssertEqual(SetupView.countText(playerCount: 3), "Add 1 more to start.")
        XCTAssertEqual(SetupView.countText(playerCount: GameRules.minPlayers), "4 players")
        XCTAssertEqual(SetupView.countText(playerCount: GameRules.maxPlayers), "20 players")
    }

    @MainActor
    func testAddAndRemoveAreSpokenWithTheNameAndTheNewCount() {
        XCTAssertEqual(SetupView.addedAnnouncement(name: "Ana", playerCount: 1), "Added Ana. Add 3 more to start.")
        XCTAssertEqual(SetupView.addedAnnouncement(name: "Di", playerCount: 4), "Added Di. 4 players")
        XCTAssertEqual(SetupView.removedAnnouncement(name: "Di", playerCount: 3), "Removed Di. Add 1 more to start.")
    }

    // MARK: Saved parties

    /// The hint used to promise a game for every party, including ones that
    /// only load. It now follows the same rule as the tap.
    @MainActor
    func testSavedPartyHintSaysWhatATapWillReallyDo() {
        let fits = PartyTemplate(name: "Friday", playerNames: fourNames)
        XCTAssertTrue(PartyLoad(fits).startsImmediately)
        XCTAssertEqual(SetupView.partyHint(for: fits), "Starts a game with these names.")

        let onlyLoads = [
            PartyTemplate(name: "Duo", playerNames: ["Ana", "Ben"]),
            PartyTemplate(name: "Crowd", playerNames: (1...25).map { "P\($0)" }),
            // Five entries, but only three people once duplicates collapse.
            PartyTemplate(name: "Echoes", playerNames: ["Ana", "ana", " ANA ", "Ben", "Cy"]),
        ]
        for party in onlyLoads {
            XCTAssertFalse(PartyLoad(party).startsImmediately, party.name)
            XCTAssertEqual(SetupView.partyHint(for: party),
                           "Only loads these names. A game needs 4 to 20 players.", party.name)
        }
    }

    // MARK: Motion

    /// Home used to open How to play without the UI-test "still pointers"
    /// setting, so the hand bobbed forever in UI tests. The rule itself:
    @MainActor
    func testTutorialPointerStaysStillWithReduceMotionInUITestsAndUnderTheRules() {
        XCTAssertTrue(PracticePointer.animates(reduceMotion: false, staticPointer: false, rulesShowing: false))
        XCTAssertFalse(PracticePointer.animates(reduceMotion: true, staticPointer: false, rulesShowing: false))
        XCTAssertFalse(PracticePointer.animates(reduceMotion: false, staticPointer: true, rulesShowing: false))
        XCTAssertFalse(PracticePointer.animates(reduceMotion: false, staticPointer: false, rulesShowing: true))
        // Only the Debug UI-test flag asks for still pointers; a normal launch never does.
        XCTAssertFalse(LaunchContext.production.staticPointers)
        XCTAssertFalse(LaunchContext.parse(["Crosstalk"]).staticPointers)
        XCTAssertTrue(LaunchContext.parse(["Crosstalk", LaunchContext.flag]).staticPointers)
    }

    // MARK: Text size

    /// One cap, used by the root and by the card's own full-screen cover.
    @MainActor
    func testTextSizeCapIsTheLargestStandardSize() {
        XCTAssertEqual(Style.largestTextSize, .xxxLarge)
        XCTAssertFalse(Style.largestTextSize.isAccessibilitySize)
        XCTAssertTrue(DynamicTypeSize.accessibility1 > Style.largestTextSize)
    }
}
