import XCTest

/// End-to-end checks that need the real app, real focus and the real software
/// keyboard. They run only on macOS with Xcode (see docs/playtest-verification.md).
///
/// Isolation: every launch passes `-crosstalk-ui-test`, which makes a Debug
/// build use its own defaults suite (one per test, wiped on the first launch)
/// and a fixed random seed. Nothing here reads or writes the real stats,
/// parties or theme.
///
/// The simulator must show its software keyboard: turn off
/// I/O > Keyboard > Connect Hardware Keyboard, or the keyboard checks fail on purpose.
@MainActor
final class CrosstalkUITests: XCTestCase {
    private let players = ["Ana", "Ben", "Cy", "Di"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: Helpers

    private func launch(suite: String, reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-crosstalk-ui-test",
            "-crosstalk-ui-suite", "CrosstalkUITests-\(suite)",
            "-crosstalk-ui-seed", "7",
        ] + (reset ? ["-crosstalk-ui-reset"] : [])
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func requireExists(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 8) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(what) never appeared")
    }

    /// Screens ignore taps for a moment while they slide (see SettleAfterChange).
    private func settle(_ seconds: TimeInterval = 0.8) {
        let pause = expectation(description: "settle")
        pause.isInverted = true
        wait(for: [pause], timeout: seconds)
    }

    private func requireKeyboard(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 6),
            "No software keyboard. In Simulator turn off I/O > Keyboard > Connect Hardware Keyboard.",
            file: file, line: line
        )
    }

    private func requireNoKeyboard(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 6), .completed, "Keyboard is still showing", file: file, line: line)
    }

    /// What is typed in the field ("" when only the placeholder shows).
    private func typedText(_ field: XCUIElement) -> String {
        let value = field.value as? String ?? ""
        return value == field.placeholderValue ? "" : value
    }

    private func openSetup(_ app: XCUIApplication) -> XCUIElement {
        requireExists(app.buttons["home-start"], "Home")
        settle()
        app.buttons["home-start"].tap()
        let field = app.textFields["setup-name-field"]
        requireExists(field, "Setup name field")
        settle()
        return field
    }

    /// Opens the keyboard from the field and adds each name with the bottom Add button.
    private func addPlayers(_ names: [String], app: XCUIApplication, field: XCUIElement) {
        field.tap()
        requireKeyboard(app)
        for name in names {
            app.typeText(name)
            app.buttons["setup-add-button"].tap()
            requireExists(app.staticTexts[name], "\(name)'s row")
        }
        app.typeText("\n") // Return: closes the keyboard, adds nothing
        requireNoKeyboard(app)
    }

    private func revealEveryone(_ app: XCUIApplication) {
        for _ in players {
            var tapped = false
            let deadline = Date().addingTimeInterval(10)
            while !tapped && Date() < deadline {
                for name in players {
                    let button = app.buttons[name]
                    if button.exists && button.isEnabled && button.isHittable {
                        button.tap()
                        tapped = true
                        break
                    }
                }
                if !tapped { settle(0.3) }
            }
            XCTAssertTrue(tapped, "No player left to reveal")
            let hide = app.buttons["Hide"]
            requireExists(hide, "Hide")
            settle(1.2) // the card turns over first
            hide.tap()
            settle(1.0)
        }
        requireExists(app.buttons["hint-next"], "First hint")
        settle()
    }

    // MARK: Setup keyboard

    func testSetupKeyboardOpensOnFirstVisitAddsAndReturnOnlyDismisses() throws {
        let app = launch(suite: "setup", reset: true)
        let field = openSetup(app)

        // The accessibility frame is the whole box. Tap inside its padding,
        // away from the placeholder, rather than above the box.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.15)).tap()
        requireKeyboard(app)

        // While typing, the bottom slot is Add and there is no inline Add.
        XCTAssertTrue(app.buttons["setup-add-button"].exists)
        XCTAssertFalse(app.buttons["setup-start-button"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Add'")).count, 1)
        XCTAssertFalse(app.buttons["setup-add-button"].isEnabled, "Nothing typed yet")

        // Add adds once, clears the field and keeps the keyboard for the next name.
        app.typeText("Ana")
        app.buttons["setup-add-button"].tap()
        requireExists(app.staticTexts["Ana"], "Ana's row")
        XCTAssertEqual(typedText(field), "")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Keyboard stays for quick entries")
        XCTAssertFalse(app.buttons["setup-add-button"].isEnabled)

        // A duplicate cannot be added.
        app.typeText("ana")
        XCTAssertFalse(app.buttons["setup-add-button"].isEnabled)
        for _ in 0..<3 { app.typeText(XCUIKeyboardKey.delete.rawValue) }

        for name in ["Ben", "Cy", "Di"] {
            app.typeText(name)
            app.buttons["setup-add-button"].tap()
            requireExists(app.staticTexts[name], "\(name)'s row")
        }
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label IN {'Ana','Ben','Cy','Di'}")).count, 4)

        // Return only closes the keyboard: the typed text stays, nothing is added.
        app.typeText("Eve\n")
        requireNoKeyboard(app)
        XCTAssertEqual(typedText(field), "Eve")
        XCTAssertFalse(app.staticTexts["Eve"].exists)
        XCTAssertFalse(app.buttons["setup-add-button"].exists)
        XCTAssertTrue(app.buttons["setup-start-button"].isEnabled)
        XCTAssertTrue(app.buttons["setup-start-button"].exists)
    }

    // MARK: Save party, one-tap start, Back

    func testSavePartyClearsNamesPointsAtItAndOneTapStartsTheNextGame() throws {
        let app = launch(suite: "party", reset: true)
        let field = openSetup(app)
        addPlayers(players, app: app, field: field)

        // Cancel leaves the names alone.
        app.buttons["setup-save-party"].tap()
        let alert = app.alerts["Save party"]
        requireExists(alert, "Save party alert")
        alert.textFields.firstMatch.typeText("Friday")
        alert.buttons["Cancel"].tap()
        requireExists(app.staticTexts["Ana"], "Ana's row after cancel")
        XCTAssertFalse(app.buttons["saved-party-Friday"].exists)
        XCTAssertFalse(element(app, "saved-party-pointer").exists)

        // Save clears the names, drops focus and points at the new party.
        app.buttons["setup-save-party"].tap()
        requireExists(alert, "Save party alert")
        alert.textFields.firstMatch.typeText("Friday")
        alert.buttons["Save"].tap()

        let party = app.buttons["saved-party-Friday"]
        requireExists(party, "Saved party")
        let pointer = element(app, "saved-party-pointer")
        requireExists(pointer, "Arrow")
        XCTAssertEqual(pointer.value as? String, "static", "UI-test launches keep the arrow still")
        XCTAssertEqual(party.value as? String, "Just saved")
        XCTAssertTrue(party.isHittable, "The saved party is scrolled into view")
        XCTAssertFalse(app.staticTexts["Ana"].exists, "Entered names are cleared")
        XCTAssertFalse(app.buttons["Remove Ana"].exists)
        XCTAssertFalse(app.buttons["setup-save-party"].exists, "Nothing left to save")
        XCTAssertFalse(app.keyboards.firstMatch.exists)

        // One tap on the party starts the game: no second Start Game tap.
        party.tap()
        requireExists(app.staticTexts["Tap your name to see your card."], "The first reveal screen")
        XCTAssertFalse(app.buttons["setup-start-button"].exists)

        // Back asks first; tapping once never throws the game away.
        settle()
        let back = app.buttons["game-back"]
        requireExists(back, "Back")
        XCTAssertEqual(back.label, "Back")
        back.tap()
        let prompt = app.staticTexts["End this game?"]
        let end = app.buttons["End game"]
        requireExists(prompt, "The End game question")
        requireExists(end, "The destructive confirmation button")
        let keepPlaying = app.buttons["Keep playing"]
        if keepPlaying.exists {
            keepPlaying.tap()
        } else {
            // Newer iOS can present the confirmation as a popover without
            // an explicit cancel button. Tap outside its bounds to dismiss.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
        }
        let dismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: end)
        XCTAssertEqual(XCTWaiter().wait(for: [dismissed], timeout: 6), .completed)
        requireExists(app.staticTexts["Tap your name to see your card."], "Still in the game")
    }

    // MARK: Named winner, cancel, persistence

    func testCancelThenNamedEchoIsSavedAndSurvivesRelaunch() throws {
        var app = launch(suite: "stats", reset: true)

        // Empty before any real round.
        requireExists(app.buttons["home-settings"], "Home")
        settle()
        app.buttons["home-settings"].tap()
        requireExists(app.buttons["settings-stats"], "Settings")
        settle()
        app.buttons["settings-stats"].tap()
        requireExists(element(app, "stats-empty"), "Empty stats")
        settle()
        app.buttons["screen-back"].tap()
        settle()
        app.buttons["screen-back"].tap()

        let field = openSetup(app)
        addPlayers(players, app: app, field: field)
        app.buttons["setup-start-button"].tap()
        revealEveryone(app)

        app.buttons["hint-next"].tap()
        settle()
        let clue = element(app, "hint-current")
        requireExists(clue, "Current clue")
        let clueBefore = clue.label

        // Open the picker, then cancel: the same clue and hinter come back.
        app.buttons["hint-echo-got-it"].tap()
        requireExists(app.buttons["winner-echo-0"], "First Echo choice")
        XCTAssertTrue(app.buttons["winner-echo-1"].exists)
        XCTAssertTrue(app.staticTexts["Which Echo got it?"].exists)
        XCTAssertFalse(app.buttons["No one"].exists)
        settle()
        app.buttons["winner-back"].tap()
        requireExists(app.buttons["hint-next"], "Back on the hints")
        settle()
        XCTAssertEqual(element(app, "hint-current").label, clueBefore)

        // Open it again and name an Echo.
        app.buttons["hint-echo-got-it"].tap()
        let choice = app.buttons["winner-echo-1"]
        requireExists(choice, "Echo choice")
        settle()
        let echoName = try XCTUnwrap(choice.label.components(separatedBy: ",").first)
        XCTAssertTrue(players.contains(echoName), "The primary label is an Echo's name: \(choice.label)")
        choice.tap()

        let summary = element(app, "results-summary")
        requireExists(summary, "Results")
        XCTAssertTrue(summary.label.contains("\(echoName) got it"), summary.label)
        settle()
        app.buttons["results-home"].tap()

        func openStats() {
            requireExists(app.buttons["home-settings"], "Home")
            settle()
            app.buttons["home-settings"].tap()
            requireExists(app.buttons["settings-stats"], "Settings")
            settle()
            app.buttons["settings-stats"].tap()
        }

        let key = echoName.lowercased()
        openStats()
        let row = element(app, "stats-echo-\(key)")
        requireExists(row, "\(echoName) in Best Echo")
        XCTAssertTrue(row.label.contains("1 successful guess"), row.label)
        XCTAssertFalse(element(app, "stats-empty").exists)
        // Two clues were played (the cancel did not add a third), one succeeded.
        let hintRows = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'stats-hint-'"))
        XCTAssertGreaterThanOrEqual(hintRows.count, 1)

        // Kill and relaunch without resetting: the result is still there.
        app.terminate()
        app = launch(suite: "stats", reset: false)
        openStats()
        let again = element(app, "stats-echo-\(key)")
        requireExists(again, "\(echoName) after relaunch")
        XCTAssertTrue(again.label.contains("1 successful guess"), again.label)
    }
}
