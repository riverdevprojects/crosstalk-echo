import XCTest

/// Getting around outside a game: Change Theme, Settings and Stats, Setup and
/// its Back, a relaunch, and managing saved parties. Every Back lands one
/// screen back and keeps what it should.
@MainActor
final class NavigationUITests: CrosstalkUITestCase {

    // MARK: Theme, Settings, Setup

    func testThemeSettingsAndSetupEachComeBackKeepingWhatTheyShould() throws {
        var app = launch(suite: "navigation")
        requireExists(app.staticTexts["Theme: Pirate"], "The default theme on Home")

        // Change Theme: the choice is marked selected (for VoiceOver too) and
        // shows on Home.
        tap(app.buttons["home-theme"], until: title(app, "Theme"), "Theme")
        let pirate = app.buttons["theme-pirate"]
        requireExists(pirate, "Pirate")
        XCTAssertTrue(pirate.isSelected, "The current theme is selected")
        let animalsSelected = app.buttons.matching(identifier: "theme-animals")
            .matching(NSPredicate(format: "selected == true")).firstMatch
        tap(app.buttons["theme-animals"], until: animalsSelected, "Animals selected")
        XCTAssertFalse(pirate.isSelected, "Only one theme is selected")
        back(app, until: app.staticTexts["Theme: Animals"], "Home with the new theme")

        // Settings, then Stats: Back walks back one screen at a time.
        openStats(app)
        requireExists(element(app, "stats-empty"), "Empty stats")
        leaveStats(app)

        // Setup: the count explains the minimum, and Back keeps the entered
        // names for the next visit.
        let field = openSetup(app)
        requireExists(app.staticTexts["Add 4 more to start."], "The count with nobody in")
        addPlayers(["Ana", "Ben"], app: app, field: field)
        requireExists(app.staticTexts["Add 2 more to start."], "The count")
        XCTAssertFalse(app.buttons["setup-start-button"].isEnabled, "Not enough players yet")
        back(app, until: app.buttons["home-start"], "Home")
        _ = openSetup(app)
        requireExists(app.staticTexts["Ana"], "Ana is kept")
        requireExists(app.staticTexts["Ben"], "Ben is kept")
        back(app, until: app.buttons["home-start"], "Home")

        // After a relaunch the theme is remembered; entered names were only
        // kept while the app was open.
        app.terminate()
        app = launch(suite: "navigation", reset: false)
        requireExists(app.staticTexts["Theme: Animals"], "The theme after relaunch")
        _ = openSetup(app)
        requireExists(app.staticTexts["Add 4 more to start."], "An empty list after relaunch")
    }

    // MARK: Saved parties

    func testSavedPartyCanOnlyLoadOrBeDeletedFromItsMenuAndSmallPartiesOnlyLoad() throws {
        let app = launch(suite: "party-menu")
        let field = openSetup(app)
        addPlayers(players, app: app, field: field)
        saveParty("Friday", app: app)
        let friday = app.buttons["saved-party-Friday"]
        XCTAssertFalse(app.staticTexts["Ana"].exists, "Saving cleared the list")

        // Load names only (press and hold): the names come back, no game starts.
        friday.press(forDuration: 1.0)
        let loadOnly = app.buttons["Load names only"]
        requireExists(loadOnly, "Load names only")
        loadOnly.tap()
        for name in players { requireExists(app.staticTexts[name], "\(name) loaded") }
        XCTAssertTrue(app.buttons["setup-start-button"].isEnabled, "Four names can start")
        XCTAssertFalse(cardList(app).exists, "Loading names never starts a game")

        // A party too small to play is only loaded when tapped, with the reason.
        tap(app.buttons["Remove Di"], until: app.staticTexts["Add 1 more to start."], "Di removed")
        tap(app.buttons["Remove Cy"], until: app.staticTexts["Add 2 more to start."], "Cy removed")
        saveParty("Duo", app: app)
        let duo = app.buttons["saved-party-Duo"]
        let notice = app.staticTexts["Duo has only 2 names. A game needs at least 4."]
        tap(duo, until: notice, "The too-small notice")
        requireExists(app.staticTexts["Ana"], "Duo's names loaded")
        requireExists(app.staticTexts["Ben"], "Duo's names loaded")
        XCTAssertFalse(cardList(app).exists, "A too-small party never starts a game")

        // Delete party removes that party and nothing else.
        friday.press(forDuration: 1.0)
        let delete = app.buttons["Delete party"]
        requireExists(delete, "Delete party")
        delete.tap()
        requireGone(friday, "Friday")
        requireExists(duo, "Duo stays")
        requireExists(app.staticTexts["Ana"], "The entered names stay")
    }
}
