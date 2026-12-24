import XCTest

/// How to play from Home: the guided practice round with its sample players,
/// the rules over it, leaving it at any point, and starting fresh next time.
/// Practice never touches Stats.
@MainActor
final class PracticeTutorialUITests: CrosstalkUITestCase {
    /// The tutorial's own sample players (fixed in `PracticeTutorialModel`).
    private let samples = ["Alex", "Bea", "Cam", "Dana"]

    /// The tutorial's main button when it reads `label`.
    private func primary(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        element(app, "practice-primary", label: label)
    }

    /// The main button while it names a sample player (the reveal steps).
    private func samplePlayerButton(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "practice-primary")
            .matching(NSPredicate(format: "label IN %@", samples)).firstMatch
    }

    private func openPractice(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(app.buttons["home-how-to-play"], until: primary(app, "Start practice"), "The practice intro", file: file, line: line)
        let intro = element(app, "practice-instructions")
        requireExists(intro, "The intro text", file: file, line: line)
        XCTAssertTrue(intro.label.contains("Practice round"), intro.label, file: file, line: line)
    }

    /// Close, from any step, lands on Home with nothing of practice left.
    private func closePractice(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(untilGone: app.buttons["practice-close"], "Close", file: file, line: line)
        requireExists(app.buttons["home-start"], "Home", file: file, line: line)
        requireGone(app.buttons["practice-primary"], "Practice", file: file, line: line)
    }

    // MARK: Leaving safely

    func testPracticeCanBeLeftMidwayAndStartsFreshNextTime() throws {
        let app = launch(suite: "practice-exit")
        openPractice(app)

        // The rules open over practice and close back onto the same step.
        let rulesDone = app.buttons["rules-done"]
        tap(app.buttons["practice-rules"], until: rulesDone, "Rules")
        tap(untilGone: rulesDone, "Got it")
        requireExists(primary(app, "Start practice"), "Still on the intro")

        // Into the round, as far as the first sample player's open card.
        let firstPlayer = samplePlayerButton(app)
        tap(primary(app, "Start practice"), until: firstPlayer, "The first sample player")
        let name = firstPlayer.label
        tap(primary(app, name), until: primary(app, "Hide"), "\(name)'s card")

        // Close leaves straight from the open card, back to Home.
        closePractice(app)

        // How to play again starts over at the intro, not where it was left.
        openPractice(app)
        XCTAssertFalse(primary(app, "Hide").exists)
        closePractice(app)

        // Nothing from practice reached Stats.
        openStats(app)
        requireExists(element(app, "stats-empty"), "Stats are still empty")
    }

    // MARK: The whole practice round

    func testPracticeRoundRunsToTheEndAndReturnsHome() throws {
        let app = launch(suite: "practice-full")
        openPractice(app)

        // Each sample player in turn: their name, their card, then Hide.
        let anyPlayer = samplePlayerButton(app)
        tap(primary(app, "Start practice"), until: anyPlayer, "The first sample player")
        var seen: [String] = []
        for index in samples.indices {
            requireExists(anyPlayer, "Sample player \(index + 1)")
            let name = anyPlayer.label
            XCTAssertFalse(seen.contains(name), "\(name) came up twice")
            seen.append(name)
            tap(primary(app, name), until: primary(app, "Hide"), "\(name)'s card")
            let next = index + 1 < samples.count ? anyPlayer : primary(app, "Next hint")
            tap(primary(app, "Hide"), until: next, "After \(name)'s card")
        }
        XCTAssertEqual(Set(seen), Set(samples))

        // Two clues, then Echo got it.
        tap(primary(app, "Next hint"), until: primary(app, "Echo got it"), "The second clue")
        tap(primary(app, "Echo got it"), until: app.buttons["practice-echo-1"], "Which Echo got it?")
        XCTAssertTrue(app.buttons["practice-echo-2"].exists)

        // The second clue came from Team 2, so Team 1's Echo guessed first and
        // said it. Choosing the other Echo explains why and changes nothing.
        let feedback = element(app, "practice-feedback")
        tap(app.buttons["practice-echo-2"], until: feedback, "Feedback for the other Echo")
        XCTAssertTrue(feedback.label.hasPrefix("Not this time."), feedback.label)
        XCTAssertTrue(app.buttons["practice-echo-1"].exists, "Still choosing")

        // The right Echo gives Team 1 the practice point.
        tap(app.buttons["practice-echo-1"], until: primary(app, "Done"), "The practice score")
        let results = element(app, "practice-instructions")
        XCTAssertTrue(results.label.contains("Team 1: 1"), results.label)
        XCTAssertTrue(results.label.contains("Team 2: 0"), results.label)
        XCTAssertTrue(results.label.contains("Practice rounds are never saved to Stats."), results.label)

        // Done returns Home, and Stats are untouched.
        tap(untilGone: primary(app, "Done"), "Done")
        requireExists(app.buttons["home-start"], "Home")
        openStats(app)
        requireExists(element(app, "stats-empty"), "Practice never counts")
    }
}
