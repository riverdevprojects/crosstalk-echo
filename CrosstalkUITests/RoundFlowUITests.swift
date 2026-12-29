import XCTest

/// Real games, start to score: cards for both teams, alternating hints, the
/// named Echo picker, the running score across Play again, and Stats. Also
/// leaving a game (Back to hints, Exit), and quick double taps on buttons that line up
/// with the next screen's buttons.
@MainActor
final class RoundFlowUITests: CrosstalkUITestCase {

    // MARK: A normal game

    func testNormalRoundScoresTheChosenEchoAndPlayAgainKeepsTheTeams() throws {
        let app = launch(suite: "round")
        startGame(app)

        // Team 1 looks first; once both have hidden their cards, Team 2's list
        // comes up by itself.
        requireExists(app.staticTexts["Team 1"], "Team 1's card list")
        reveal(app, count: 2)
        requireExists(app.staticTexts["Team 2"], "Team 2's card list")
        reveal(app, count: 2)
        requireExists(app.buttons["hint-next"], "The first hint")

        // Hints alternate teams, Team 1 first, and are numbered.
        let first = clue(app, "First hint:")
        requireExists(first, "First hint")
        XCTAssertTrue(first.label.hasSuffix("Team 1"), first.label)
        XCTAssertTrue(nextHint(app, to: 2).label.hasSuffix("Team 2"))
        XCTAssertTrue(nextHint(app, to: 3).label.hasSuffix("Team 1"))

        // How to play opens over the hint and closes onto the same hint.
        let rulesDone = app.buttons["rules-done"]
        tap(app.buttons["hint-rules"], until: rulesDone, "How to play")
        tap(untilGone: rulesDone, "Got it")
        requireExists(clue(app, "Hint 3:"), "Hint 3 after the rules")

        // Round 1: Team 1's Echo said it. That Echo is named, and only Team 1 scores.
        openPicker(app)
        let teamOneChoice = app.buttons["winner-echo-0"]
        XCTAssertTrue(teamOneChoice.label.hasSuffix("Team 1 Echo"), teamOneChoice.label)
        let firstEcho = echoName(teamOneChoice)
        let summary = element(app, "results-summary")
        tap(teamOneChoice, until: summary, "Round 1 results")
        XCTAssertTrue(summary.label.contains("\(firstEcho) got it"), summary.label)
        XCTAssertEqual(score(app, team: 0), 1)
        XCTAssertEqual(score(app, team: 1), 0)

        // Play again: the same teams, nobody checked off, hints start over.
        tap(app.buttons["results-play-again"], until: cardList(app), "Round 2's card list")
        requireGone(summary, "Round 1 results")
        requireExists(app.staticTexts["Team 1"], "Team 1 looks first again")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label IN %@ AND enabled == true", players)).count, 2,
                       "Both Team 1 names can look again")
        reveal(app)
        requireExists(clue(app, "First hint:"), "Round 2 starts at the first hint")

        // Round 2: Team 2's Echo. The score carries over to 1 to 1.
        openPicker(app)
        let teamTwoChoice = app.buttons["winner-echo-1"]
        XCTAssertTrue(teamTwoChoice.label.hasSuffix("Team 2 Echo"), teamTwoChoice.label)
        let secondEcho = echoName(teamTwoChoice)
        tap(teamTwoChoice, until: summary, "Round 2 results")
        XCTAssertTrue(summary.label.contains("\(secondEcho) got it"), summary.label)
        XCTAssertEqual(score(app, team: 0), 1)
        XCTAssertEqual(score(app, team: 1), 1)

        // Both rounds are in Stats, each credited to the Echo who was chosen.
        tap(app.buttons["results-home"], until: app.buttons["home-start"], "Home")
        openStats(app)
        XCTAssertNotEqual(firstEcho, secondEcho, "Echos on different teams are different people")
        for name in [firstEcho, secondEcho] {
            let row = element(app, "stats-echo-\(name.lowercased())")
            requireExists(row, "\(name) in Best Echo")
            XCTAssertTrue(row.label.contains("1 successful guess"), row.label)
        }
        requireExists(app.staticTexts["2 rounds counted. Practice and unfinished rounds are not."], "The round count")
    }

    // MARK: Leaving a game

    func testBackToHintsKeepsTheClueAndExitGoesStraightHome() throws {
        let app = launch(suite: "picker-back")
        startGame(app)
        reveal(app)
        let clueText = nextHint(app, to: 2).label
        let sameClue = element(app, "hint-current", label: clueText)

        // On "Which Echo got it?" the bottom Back to hints goes back to the
        // same hint, with nothing recorded.
        openPicker(app)
        XCTAssertEqual(app.buttons["game-back"].label, "Exit", "The picker's top button is Exit")
        tap(app.buttons["winner-back"], until: app.buttons["hint-next"], "Back to the hints")
        requireExists(sameClue, "The same clue and hinter")
        requireGone(app.buttons["winner-echo-0"], "Which Echo got it?")

        // On the hints, Exit sits top left, before the title.
        let exit = app.buttons["game-back"]
        let title = app.staticTexts["after-hours-title"]
        requireExists(title, "The hints' title")
        XCTAssertEqual(exit.label, "Exit")
        XCTAssertLessThanOrEqual(exit.frame.maxX, title.frame.minX, "Exit is left of the title")

        // Exit leaves at once, with nothing to confirm, and the unfinished
        // round is thrown away uncounted.
        endGame(app)
        XCTAssertFalse(app.buttons["End game"].exists, "Nothing to confirm")
        openStats(app)
        requireExists(element(app, "stats-empty"), "An abandoned round is not counted")
    }

    // MARK: Quick double taps

    /// Buttons on consecutive screens line up, so the second tap of a quick
    /// double tap can land on the next screen. Each step here must happen once.
    func testQuickDoubleTapsNeverSkipAStepOrOpenACard() throws {
        let app = launch(suite: "double-taps")
        startGame(app)
        reveal(app)
        requireExists(clue(app, "First hint:"), "First hint")

        // First show that taps are getting through (the hints have settled):
        // the rules open and close. Nothing here changes the hint.
        let rulesDone = app.buttons["rules-done"]
        tap(app.buttons["hint-rules"], until: rulesDone, "How to play")
        tap(untilGone: rulesDone, "Got it")

        // Next hint: a double tap moves on exactly one hinter.
        app.buttons["hint-next"].doubleTap()
        requireExists(clue(app, "Hint 2:"), "Hint 2")
        XCTAssertFalse(clue(app, "Hint 3:").exists, "A double tap skipped a hinter")

        // Echo got it: the second tap must not land on Back to hints.
        app.buttons["hint-echo-got-it"].doubleTap()
        requireExists(app.buttons["winner-echo-0"], "Which Echo got it?")
        requireGone(app.buttons["hint-next"], "The hints (a second tap went Back to hints)")

        // An Echo: at most one point, and never past the results. (If both taps
        // landed while the picker was still settling, nothing happened; choose
        // normally then.)
        let summary = element(app, "results-summary")
        app.buttons["winner-echo-0"].doubleTap()
        if !summary.waitForExistence(timeout: 3) {
            tap(app.buttons["winner-echo-0"], until: summary, "Results")
        }
        XCTAssertEqual(score(app, team: 0), 1)
        XCTAssertEqual(score(app, team: 1), 0)
        XCTAssertTrue(app.buttons["results-play-again"].exists, "Still on the results")

        // Play again: the second tap must never open someone's card. (XCUITest
        // returns from a gesture once the app is idle, so this is the end state.)
        app.buttons["results-play-again"].doubleTap()
        XCTAssertFalse(app.buttons["Hide"].exists, "A double tap opened a card")
        if !cardList(app).waitForExistence(timeout: 3) {
            tap(app.buttons["results-play-again"], until: cardList(app), "Round 2's card list")
        }
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label IN %@ AND enabled == true", players)).count, 2,
                       "Nobody was checked off")

        // Home from the results: the second tap must not open Settings or How to play.
        reveal(app)
        openPicker(app)
        tap(app.buttons["winner-echo-1"], until: summary, "Round 2 results")
        app.buttons["results-home"].doubleTap()
        XCTAssertFalse(app.buttons["practice-primary"].exists, "A double tap opened How to play")
        XCTAssertFalse(app.buttons["settings-stats"].exists, "A double tap opened Settings")
        let home = app.buttons["home-start"]
        if !home.waitForExistence(timeout: 3) {
            tap(app.buttons["results-home"], until: home, "Home")
        }
        XCTAssertTrue(home.isHittable)
    }
}
