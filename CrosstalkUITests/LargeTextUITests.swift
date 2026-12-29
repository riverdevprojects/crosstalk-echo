import XCTest

/// The main path at the largest system text size, on whatever iPhone simulator
/// runs the tests. Every fixed control has to stay on screen and take a tap, and
/// each screen is kept in the test report as a screenshot (open the .xcresult in
/// Xcode, or `xcrun xcresulttool export attachments`).
///
/// The size comes from UIKit's own setting, passed as a launch argument, exactly
/// as if it were set in the Settings app; the app itself is not told anything.
/// The app caps its text at the largest standard size (root and card); practice
/// and the rules scroll instead. System alerts and menus use the full size.
@MainActor
final class LargeTextUITests: CrosstalkUITestCase {
    private let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    /// Long names, close to the 20-character limit, to stress wrapping.
    private let longNames = ["Maximilian Feathers", "Bartholomew Quince", "Anastasia Lindqvist", "Wilhelmina Okonkwo"]

    func testLargestTextKeepsEveryStepOnScreen() throws {
        let app = launch(suite: "large-text", arguments: largestText)
        requireHittable([app.buttons["home-start"], app.buttons["home-theme"],
                         app.buttons["home-how-to-play"], app.buttons["home-settings"]], "Home")
        attachScreenshot(app, "large-text-01-home")

        let field = openSetup(app)
        addPlayers(longNames, app: app, field: field)
        requireHittable([app.buttons["setup-start-button"], app.buttons["setup-save-party"],
                         app.buttons["screen-back"]], "Setup")
        attachScreenshot(app, "large-text-02-setup")

        tap(app.buttons["setup-start-button"], until: cardList(app), "The first card list")
        requireHittable([app.buttons["game-back"]], "Card list")
        attachScreenshot(app, "large-text-03-card-list")

        // One card, face up. The card doesn't scroll, so Hide must be on screen.
        let unseen = unseenName(app, among: longNames)
        requireExists(unseen, "A name to reveal")
        let name = unseen.label
        let thisName = app.buttons.matching(NSPredicate(format: "label == %@ AND enabled == true", name)).firstMatch
        let hide = app.buttons["Hide"]
        tap(thisName, until: hide, "\(name)'s card")
        let faceUp = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH 'Your word is' OR label BEGINSWITH 'You are the Echo'")).firstMatch
        requireExists(faceUp, "The card turned over")
        requireHittable([hide], "Card")
        attachScreenshot(app, "large-text-04-card")
        tap(untilGone: hide, "Hide")
        requireGone(thisName, "\(name) checked off")

        reveal(app, names: longNames, count: longNames.count - 1)
        requireExists(app.buttons["hint-next"], "The first hint")
        requireHittable([app.buttons["hint-next"], app.buttons["hint-echo-got-it"], app.buttons["game-back"]], "Hints")
        // Exit moved to the top left: the title sits after it, on one line.
        let hintExit = app.buttons["game-back"]
        let hintTitle = app.staticTexts["after-hours-title"]
        requireExists(hintTitle, "Crosstalk title in the hints header")
        XCTAssertEqual(hintExit.label, "Exit")
        XCTAssertLessThanOrEqual(hintExit.frame.maxX, hintTitle.frame.minX, "The title must not overlap Exit")
        XCTAssertLessThanOrEqual(hintTitle.frame.height, 110, "The title must not wrap into several lines")
        attachScreenshot(app, "large-text-05-hint")

        openPicker(app)
        requireHittable([app.buttons["winner-echo-0"], app.buttons["winner-echo-1"],
                         app.buttons["winner-back"], app.buttons["game-back"]], "Which Echo got it?")
        attachScreenshot(app, "large-text-06-which-echo")

        let choice = app.buttons["winner-echo-0"]
        let echo = echoName(choice, among: longNames)
        let summary = element(app, "results-summary")
        tap(choice, until: summary, "Results")
        XCTAssertTrue(summary.label.contains("\(echo) got it"), summary.label)
        requireHittable([app.buttons["results-play-again"], app.buttons["results-home"]], "Results")
        attachScreenshot(app, "large-text-07-results")

        tap(app.buttons["results-home"], until: app.buttons["home-start"], "Home")
        openStats(app)
        requireExists(element(app, "stats-echo-\(echo.lowercased())"), "\(echo) in Best Echo")
        attachScreenshot(app, "large-text-08-stats")
        leaveStats(app)

        tap(app.buttons["home-theme"], until: title(app, "Theme"), "Theme")
        attachScreenshot(app, "large-text-09-theme")
        back(app, until: app.buttons["home-start"], "Home")

        // Practice scrolls at this size; its header and the rules' buttons stay put.
        let start = element(app, "practice-primary", label: "Start practice")
        tap(app.buttons["home-how-to-play"], until: start, "How to play")
        let practiceClose = app.buttons["practice-close"]
        requireHittable([practiceClose, app.buttons["practice-rules"]], "How to play")
        XCTAssertEqual(practiceClose.label, "Close")
        XCTAssertLessThanOrEqual(practiceClose.frame.height, 54, "Practice Close should not wrap into two lines")
        attachScreenshot(app, "large-text-10-practice")
        let rulesDone = app.buttons["rules-done"]
        tap(app.buttons["practice-rules"], until: rulesDone, "Rules")
        let rulesClose = app.buttons["rules-close"]
        requireHittable([rulesDone, rulesClose], "Rules")
        XCTAssertEqual(rulesClose.label, "Close")
        XCTAssertLessThanOrEqual(rulesClose.frame.height, 54, "Rules Close should stay compact")
        let rulesTitle = app.staticTexts["after-hours-title"]
        requireExists(rulesTitle, "Crosstalk title in the Rules header")
        XCTAssertEqual(rulesTitle.label, "Crosstalk")
        XCTAssertLessThanOrEqual(rulesTitle.frame.height, 110, "The title must not wrap into several lines")
        attachScreenshot(app, "large-text-11-rules")
        tap(untilGone: rulesDone, "Got it")
        let firstPlayer = app.buttons.matching(identifier: "practice-primary")
            .matching(NSPredicate(format: "label IN %@", ["Alex", "Bea", "Cam", "Dana"])).firstMatch
        tap(start, until: firstPlayer, "The first sample player")
        tap(untilGone: app.buttons["practice-close"], "Close")
        requireExists(app.buttons["home-start"], "Home")
    }
}
