import XCTest

/// Launch, find, wait and tap helpers shared by every native UI test.
///
/// Isolation: every launch passes `-crosstalk-ui-test`, which makes a Debug build
/// use its own defaults suite (one per test, wiped on the first launch), a fixed
/// random seed and still pointers. Release builds ignore these arguments. Nothing
/// here reads or writes the real stats, parties or theme.
///
/// No fixed pauses. Screens ignore taps while they slide in (`SettleAfterChange`),
/// Next hint ignores a second tap for a moment, and a card's Hide only works once
/// the card has turned over. A tap that lands in one of those windows is dropped
/// and changes nothing, so the helpers tap again until the screen shows the
/// expected result. Every wait ends as soon as its condition holds; the timeouts
/// only bound how long a broken build can hang.
@MainActor
class CrosstalkUITestCase: XCTestCase {
    let players = ["Ana", "Ben", "Cy", "Di"]

    /// How long one tap gets to show its result before it counts as dropped.
    private let perTap: TimeInterval = 2.5
    private let tapAttempts = 6

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: Launch

    /// `suite` names this test's own defaults suite. `reset` wipes it first
    /// (every test's first launch); a relaunch keeps it.
    func launch(suite: String, reset: Bool = true, arguments extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-crosstalk-ui-test",
            "-crosstalk-ui-suite", "CrosstalkUITests-\(suite)",
            "-crosstalk-ui-seed", "7",
        ] + (reset ? ["-crosstalk-ui-reset"] : []) + extra
        app.launch()
        return app
    }

    // MARK: Finding

    func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// The element with this identifier whose label is exactly `label`.
    func element(_ app: XCUIApplication, _ id: String, label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id)
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// The title of Theme, Settings or Stats.
    func title(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        element(app, "screen-title", label: text)
    }

    /// The first card-list name button among `names` that is still enabled
    /// (names that have seen their card are disabled).
    func unseenName(_ app: XCUIApplication, among names: [String]) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN %@ AND enabled == true", names)).firstMatch
    }

    /// The current clue, once its label starts with `prefix` ("First hint:", "Hint 2:").
    func clue(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "hint-current")
            .matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    /// The card list's own instruction, shown for both teams.
    func cardList(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts["Tap your name to see your card."]
    }

    // MARK: Waiting

    func requireExists(
        _ element: XCUIElement, _ what: String, timeout: TimeInterval = 10,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(what) never appeared", file: file, line: line)
    }

    @discardableResult
    func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    func requireGone(
        _ element: XCUIElement, _ what: String, timeout: TimeInterval = 10,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(waitUntilGone(element, timeout: timeout), "\(what) is still showing", file: file, line: line)
    }

    /// Fails unless every element is on screen and can take a tap there.
    func requireHittable(_ elements: [XCUIElement], _ screen: String, file: StaticString = #filePath, line: UInt = #line) {
        for element in elements {
            requireExists(element, "\(screen): \(element.identifier)", file: file, line: line)
            XCTAssertTrue(element.isHittable, "\(screen): \(element.identifier) (\(element.label)) is off screen or covered",
                          file: file, line: line)
        }
    }

    // MARK: Tapping

    /// Taps `control` until `outcome` appears. See the class note on dropped taps.
    func tap(
        _ control: XCUIElement, until outcome: XCUIElement, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        requireExists(control, "\(what) (the control to tap)", file: file, line: line)
        for _ in 0..<tapAttempts {
            if outcome.exists { return }
            if control.exists { control.tap() }
            if outcome.waitForExistence(timeout: perTap) { return }
        }
        XCTFail("\(what): no result after \(tapAttempts) taps", file: file, line: line)
    }

    /// Taps a point (such as the padding inside the name box) until `outcome` appears.
    func tap(
        _ point: XCUICoordinate, until outcome: XCUIElement, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<tapAttempts {
            if outcome.exists { return }
            point.tap()
            if outcome.waitForExistence(timeout: perTap) { return }
        }
        XCTFail("\(what): no result after \(tapAttempts) taps", file: file, line: line)
    }

    /// Taps `control` until it is gone (Hide on a card, Got it on the rules).
    func tap(untilGone control: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        requireExists(control, "\(what) (the control to tap)", file: file, line: line)
        for _ in 0..<tapAttempts {
            guard control.exists else { return }
            control.tap()
            if waitUntilGone(control, timeout: perTap) { return }
        }
        XCTFail("\(what): still showing after \(tapAttempts) taps", file: file, line: line)
    }

    // MARK: Home, Settings, Stats, Back

    /// Back on Theme, Settings, Stats (the arrow by the title) or Setup.
    func back(_ app: XCUIApplication, until outcome: XCUIElement, _ what: String,
              file: StaticString = #filePath, line: UInt = #line) {
        tap(app.buttons["screen-back"], until: outcome, what, file: file, line: line)
    }

    /// Home > Settings > Stats.
    func openStats(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(app.buttons["home-settings"], until: app.buttons["settings-stats"], "Settings", file: file, line: line)
        tap(app.buttons["settings-stats"], until: title(app, "Stats"), "Stats", file: file, line: line)
    }

    /// Stats > Settings > Home.
    func leaveStats(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        back(app, until: app.buttons["settings-stats"], "Back to Settings", file: file, line: line)
        back(app, until: app.buttons["home-start"], "Back to Home", file: file, line: line)
    }

    // MARK: Setup

    /// Home > Start Game. Returns the Add a name box.
    func openSetup(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let field = app.textFields["setup-name-field"]
        tap(app.buttons["home-start"], until: field, "Setup", file: file, line: line)
        return field
    }

    /// Focuses the name box, adds each name with the bottom Add button, then
    /// presses Return. Focus is read from the bottom button (Add while the box
    /// has focus, Start Game otherwise), so this works with the software
    /// keyboard or a hardware one.
    func addPlayers(_ names: [String], app: XCUIApplication, field: XCUIElement,
                    file: StaticString = #filePath, line: UInt = #line) {
        let add = app.buttons["setup-add-button"]
        tap(field, until: add, "The name box taking focus", file: file, line: line)
        for name in names {
            app.typeText(name)
            tap(add, until: app.staticTexts[name], "\(name)'s row", file: file, line: line)
            XCTAssertTrue(add.exists, "Add stays for the next name", file: file, line: line)
        }
        app.typeText("\n") // Return: lets go of the box and adds nothing
        requireExists(app.buttons["setup-start-button"], "Start Game after Return", file: file, line: line)
    }

    /// Saves the entered names as a party through the Save party alert.
    func saveParty(_ name: String, app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let alert = app.alerts["Save party"]
        tap(app.buttons["setup-save-party"], until: alert, "Save party alert", file: file, line: line)
        alert.textFields.firstMatch.typeText(name)
        alert.buttons["Save"].tap()
        requireGone(alert, "Save party alert", file: file, line: line)
        requireExists(app.buttons["saved-party-\(name)"], "Saved party \(name)", file: file, line: line)
    }

    /// From Home: enters `names` (the four test players by default) and starts.
    func startGame(_ app: XCUIApplication, names: [String]? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let field = openSetup(app, file: file, line: line)
        addPlayers(names ?? players, app: app, field: field, file: file, line: line)
        tap(app.buttons["setup-start-button"], until: cardList(app), "The first card list", file: file, line: line)
    }

    // MARK: Game

    /// `count` players (everyone by default) tap their name, wait for the card
    /// to turn over and tap Hide: Team 1 first, then Team 2 after the screen
    /// switches by itself. With everyone, ends on the first hint.
    func reveal(_ app: XCUIApplication, names: [String]? = nil, count: Int? = nil,
                file: StaticString = #filePath, line: UInt = #line) {
        let names = names ?? players
        let hide = app.buttons["Hide"]
        for _ in 0..<(count ?? names.count) {
            let unseen = unseenName(app, among: names)
            requireExists(unseen, "A name still to reveal", file: file, line: line)
            let name = unseen.label
            let card = app.buttons.matching(NSPredicate(format: "label == %@ AND enabled == true", name)).firstMatch
            tap(card, until: hide, "\(name)'s card", file: file, line: line)
            tap(untilGone: hide, "Hide on \(name)'s card", file: file, line: line)
            // Checked off (disabled) before anyone looks for the next name.
            requireGone(card, "\(name) still not checked off", file: file, line: line)
        }
        if count == nil {
            requireExists(app.buttons["hint-next"], "The first hint", file: file, line: line)
        }
    }

    /// Taps Next hint until hint `number` (counting from 1) shows; returns its clue.
    @discardableResult
    func nextHint(_ app: XCUIApplication, to number: Int, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let target = clue(app, "Hint \(number):")
        tap(app.buttons["hint-next"], until: target, "Hint \(number)", file: file, line: line)
        return target
    }

    /// Hints > "Which Echo got it?".
    func openPicker(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(app.buttons["hint-echo-got-it"], until: app.buttons["winner-echo-0"], "Which Echo got it?", file: file, line: line)
    }

    /// The player's name on an Echo choice ("Ana, Team 1 Echo" gives "Ana").
    func echoName(_ choice: XCUIElement, among names: [String]? = nil,
                  file: StaticString = #filePath, line: UInt = #line) -> String {
        let name = choice.label.components(separatedBy: ",").first ?? ""
        XCTAssertTrue((names ?? players).contains(name), "Not a player's name: \(choice.label)", file: file, line: line)
        return name
    }

    /// The running score in a team's results box ("Team 2, 1, Ben, Di" gives 1).
    func score(_ app: XCUIApplication, team: Int, file: StaticString = #filePath, line: UInt = #line) -> Int? {
        let box = element(app, "results-score-\(team)")
        requireExists(box, "Team \(team + 1)'s score", file: file, line: line)
        let prefix = "Team \(team + 1)"
        XCTAssertTrue(box.label.hasPrefix(prefix), box.label, file: file, line: line)
        // The first number after the team's own name.
        let rest = box.label.dropFirst(prefix.count)
        return rest.split(whereSeparator: { !$0.isNumber }).first.flatMap { Int($0) }
    }

    /// Back > End game, from a card list or the hints.
    func endGame(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap(app.buttons["game-back"], until: app.buttons["End game"], "End this game?", file: file, line: line)
        tap(app.buttons["End game"], until: app.buttons["home-start"], "Home", file: file, line: line)
    }

    /// Closes "End this game?" without ending anything. Newer iOS can show it
    /// as a popover without a Keep playing button; tapping outside closes it.
    func keepPlaying(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let end = app.buttons["End game"]
        let keep = app.buttons["Keep playing"]
        if keep.exists {
            keep.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2)).tap()
        }
        requireGone(end, "End this game?", file: file, line: line)
    }

    // MARK: Screenshots

    /// Keeps a screenshot in the test report (the .xcresult bundle).
    func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
