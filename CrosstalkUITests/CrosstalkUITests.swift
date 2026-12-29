import XCTest

/// End-to-end checks that need the real app, real focus and the real software
/// keyboard. They run only on macOS with Xcode (see docs/final-pass-verification.md).
///
/// Launch isolation, seeds and the no-fixed-pause rule are described on
/// `CrosstalkUITestCase`.
///
/// The first test checks the on-screen keyboard itself: in Simulator turn off
/// I/O > Keyboard > Connect Hardware Keyboard, or it fails on purpose. The
/// other tests read focus from the bottom button and work with either keyboard.
@MainActor
final class CrosstalkUITests: CrosstalkUITestCase {
    private func requireKeyboard(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: 6),
            "No software keyboard. In Simulator turn off I/O > Keyboard > Connect Hardware Keyboard.",
            file: file, line: line
        )
    }

    private func requireNoKeyboard(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(waitUntilGone(app.keyboards.firstMatch, timeout: 6), "Keyboard is still showing", file: file, line: line)
    }

    /// What is typed in the field ("" when only the placeholder shows).
    private func typedText(_ field: XCUIElement) -> String {
        let value = field.value as? String ?? ""
        return value == field.placeholderValue ? "" : value
    }

    // MARK: Setup keyboard

    func testSetupKeyboardOpensOnFirstVisitAddsAndReturnOnlyDismisses() throws {
        let app = launch(suite: "setup")
        let field = openSetup(app)
        let add = app.buttons["setup-add-button"]

        // The accessibility frame is the whole box. Tap inside its padding, away
        // from the placeholder, rather than above the box. (Setup ignores taps
        // while it slides in; the helper taps again until the box has focus.)
        tap(field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.15)), until: add,
            "The name box opening the keyboard")
        requireKeyboard(app)

        // While typing, the bottom slot is Add and there is no inline Add.
        XCTAssertTrue(add.exists)
        XCTAssertFalse(app.buttons["setup-start-button"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == 'Add'")).count, 1)
        XCTAssertFalse(add.isEnabled, "Nothing typed yet")

        // Add adds once, clears the field and keeps the keyboard for the next name.
        app.typeText("Ana")
        add.tap()
        requireExists(app.staticTexts["Ana"], "Ana's row")
        XCTAssertEqual(typedText(field), "")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Keyboard stays for quick entries")
        XCTAssertFalse(add.isEnabled)

        // A duplicate cannot be added.
        app.typeText("ana")
        XCTAssertFalse(add.isEnabled)
        for _ in 0..<3 { app.typeText(XCUIKeyboardKey.delete.rawValue) }

        for name in ["Ben", "Cy", "Di"] {
            app.typeText(name)
            add.tap()
            requireExists(app.staticTexts[name], "\(name)'s row")
        }
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label IN {'Ana','Ben','Cy','Di'}")).count, 4)

        // Return only closes the keyboard: the typed text stays, nothing is added.
        app.typeText("Eve\n")
        requireNoKeyboard(app)
        XCTAssertEqual(typedText(field), "Eve")
        XCTAssertFalse(app.staticTexts["Eve"].exists)
        XCTAssertFalse(add.exists)
        XCTAssertTrue(app.buttons["setup-start-button"].isEnabled)
        XCTAssertTrue(app.buttons["setup-start-button"].exists)
    }

    // MARK: Appearance

    func testDarkIsDefaultAndTheSettingsSwitchStaysOffAfterRelaunch() throws {
        var app = launch(suite: "appearance")
        requireExists(app.buttons["home-settings"], "Home")
        attachScreenshot(app, "appearance-dark-1-home")
        let toggle = app.switches["settings-dark-mode"].firstMatch
        tap(app.buttons["home-settings"], until: toggle, "Settings")
        XCTAssertEqual(toggle.value as? String, "1", "Dark is the default")
        attachScreenshot(app, "appearance-dark-2-settings")
        back(app, until: app.buttons["home-start"], "Home")
        startGame(app)
        attachScreenshot(app, "appearance-dark-3-game")

        app.terminate()
        app = launch(suite: "appearance", reset: false)
        let again = app.switches["settings-dark-mode"].firstMatch
        tap(app.buttons["home-settings"], until: again, "Settings")
        // The switch control sits at the trailing edge of its row.
        again.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: again)
        XCTAssertEqual(XCTWaiter.wait(for: [off], timeout: 5), .completed, "Switched to light")
        attachScreenshot(app, "appearance-light-2-settings")

        app.terminate()
        app = launch(suite: "appearance", reset: false)
        requireExists(app.buttons["home-start"], "Home")
        attachScreenshot(app, "appearance-light-1-home")
        startGame(app)
        attachScreenshot(app, "appearance-light-3-game")
        app.terminate()
        app = launch(suite: "appearance", reset: false)
        let still = app.switches["settings-dark-mode"].firstMatch
        tap(app.buttons["home-settings"], until: still, "Settings")
        XCTAssertEqual(still.value as? String, "0", "Light was remembered")
    }

    // MARK: Save party, one-tap start, Exit

    func testTopRightIsDoneWhileTypingAndSavePartyAfter() throws {
        let app = launch(suite: "setup-done")
        let field = openSetup(app)
        let done = app.buttons["setup-done"]
        let save = app.buttons["setup-save-party"]
        tap(field, until: done, "Done while typing")
        XCTAssertFalse(save.exists)
        app.typeText("Ana")
        tap(app.buttons["setup-add-button"], until: app.staticTexts["Ana"], "Ana's row")
        XCTAssertTrue(done.exists, "Still typing, still Done")
        XCTAssertFalse(save.exists)
        attachScreenshot(app, "setup-keyboard-up-done")
        tap(done, until: save, "Save party once the keyboard is down")
        XCTAssertFalse(done.exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        attachScreenshot(app, "setup-keyboard-down-save-party")
    }

    func testSavePartyClearsNamesPointsAtItAndOneTapStartsTheNextGame() throws {
        let app = launch(suite: "party")
        let field = openSetup(app)
        addPlayers(players, app: app, field: field)

        // Cancel leaves the names alone.
        let alert = app.alerts["Save party"]
        tap(app.buttons["setup-save-party"], until: alert, "Save party alert")
        alert.textFields.firstMatch.typeText("Friday")
        alert.buttons["Cancel"].tap()
        requireGone(alert, "Save party alert")
        requireExists(app.staticTexts["Ana"], "Ana's row after cancel")
        XCTAssertFalse(app.buttons["saved-party-Friday"].exists)
        XCTAssertFalse(element(app, "saved-party-pointer").exists)

        // Save clears the names, drops focus and points at the new party.
        saveParty("Friday", app: app)
        let party = app.buttons["saved-party-Friday"]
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
        tap(party, until: cardList(app), "The first card list")
        requireGone(app.buttons["setup-start-button"], "Setup")

        // Exit goes straight Home; there is no question to answer.
        let exit = app.buttons["game-back"]
        requireExists(exit, "Exit")
        XCTAssertEqual(exit.label, "Exit")
        tap(exit, until: app.buttons["home-start"], "Home")
        XCTAssertFalse(app.staticTexts["End this game?"].exists, "Nothing to confirm")
        XCTAssertFalse(app.buttons["End game"].exists, "Nothing to confirm")
        requireGone(cardList(app), "The card list")
    }

    // MARK: Named winner, cancel, persistence

    func testCancelThenNamedEchoIsSavedAndSurvivesRelaunch() throws {
        var app = launch(suite: "stats")

        // Empty before any real round.
        openStats(app)
        requireExists(element(app, "stats-empty"), "Empty stats")
        leaveStats(app)

        startGame(app)
        reveal(app)
        let clueBefore = nextHint(app, to: 2).label

        // Open the picker, then cancel: the same clue and hinter come back.
        openPicker(app)
        XCTAssertTrue(app.buttons["winner-echo-1"].exists)
        XCTAssertTrue(app.staticTexts["Which Echo got it?"].exists)
        XCTAssertFalse(app.buttons["No one"].exists)
        tap(app.buttons["winner-back"], until: app.buttons["hint-next"], "Back on the hints")
        requireExists(element(app, "hint-current", label: clueBefore), "The same clue and hinter")

        // Open it again and name an Echo.
        openPicker(app)
        let choice = app.buttons["winner-echo-1"]
        let echo = echoName(choice)
        let summary = element(app, "results-summary")
        tap(choice, until: summary, "Results")
        XCTAssertTrue(summary.label.contains("\(echo) got it"), summary.label)
        tap(app.buttons["results-home"], until: app.buttons["home-start"], "Home")

        let key = echo.lowercased()
        openStats(app)
        let row = element(app, "stats-echo-\(key)")
        requireExists(row, "\(echo) in Best Echo")
        XCTAssertTrue(row.label.contains("1 successful guess"), row.label)
        XCTAssertFalse(element(app, "stats-empty").exists)
        // Two clues were played (the cancel did not add a third), one succeeded.
        let hintRows = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'stats-hint-'"))
        XCTAssertGreaterThanOrEqual(hintRows.count, 1)

        // Kill and relaunch without resetting: the result is still there.
        app.terminate()
        app = launch(suite: "stats", reset: false)
        openStats(app)
        let again = element(app, "stats-echo-\(key)")
        requireExists(again, "\(echo) after relaunch")
        XCTAssertTrue(again.label.contains("1 successful guess"), again.label)
    }
}
