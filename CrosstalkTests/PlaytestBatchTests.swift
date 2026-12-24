import XCTest
@testable import Crosstalk

/// Model regressions for the December 23 playtest batch: no hint cap, the
/// named Echo picker, local stats, and the saved-party flow.
/// Every store here uses its own throwaway defaults suite; none of these tests
/// can read or write the app's real stats, parties or theme.
final class PlaytestBatchTests: XCTestCase {
    private let theme = WordTheme(id: "t", name: "Test", words: ["apple", "bridge", "candle"])
    private let fourNames = ["Ana", "Ben", "Cy", "Di"]
    private var suites: [String] = []

    override func tearDown() {
        for name in suites { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        suites = []
        super.tearDown()
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "playtest-\(UUID())"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    private func makeSession(
        names: [String]? = nil, seed: UInt64 = 11, stats: StatsStore? = nil
    ) -> GameSession {
        GameSession(
            players: (names ?? fourNames).map { Player(name: $0) },
            theme: theme,
            rng: SeededRNG(seed: seed),
            stats: stats
        )
    }

    /// Everyone looks at their card, leaving the session on the first hint.
    private func revealAll(_ session: GameSession) {
        for player in session.teams.flatMap(\.players) { session.markRevealed(player) }
        XCTAssertEqual(session.phase, .hinting)
    }

    private func total(_ keyPath: KeyPath<PlayerRecord, Int>, _ book: StatsBook) -> Int {
        book.records.values.map { $0[keyPath: keyPath] }.reduce(0, +)
    }

    // MARK: No hint cap

    func testHintsPastTenKeepAlternatingNormallyWithNoForcedWinner() {
        let session = makeSession(names: ["Ana", "Ben", "Cy", "Di", "Eli", "Fay", "Gus"])
        revealAll(session)
        let hinterCounts = session.teams.map { session.round.hinters(of: $0).count }

        for n in 0..<60 {
            let turn = session.currentHint
            XCTAssertEqual(turn.number, n)
            XCTAssertEqual(turn.team.index, n % 2, "Hint \(n + 1) should alternate teams")
            XCTAssertFalse(session.round.isEcho(turn.player), "Echos never give hints")
            XCTAssertTrue(turn.team.players.contains(turn.player))
            // The same hinter comes back after one full cycle of their team.
            let cycle = 2 * hinterCounts[turn.team.index]
            XCTAssertEqual(session.round.hintTurn(n + cycle).player, turn.player)
            XCTAssertEqual(session.phase, .hinting, "Nothing ends the round by itself")
            XCTAssertEqual(session.scores, [0, 0])
            session.nextHint()
        }
        XCTAssertEqual(session.hintNumber, 60)
        XCTAssertEqual(GameRules.guessesPerEcho, 2)
    }

    func testAnEchoCanStillGetItOnHintTwelveOrLater() {
        let stats = StatsStore(defaults: isolatedDefaults())
        let session = makeSession(stats: stats)
        revealAll(session)
        for _ in 0..<11 { session.nextHint() }
        XCTAssertEqual(session.currentHint.number, 11)
        session.exitRound()
        XCTAssertTrue(session.recordWinner(session.round.echoes[1]))
        XCTAssertEqual(session.scores, [0, 1])
        XCTAssertEqual(total(\.hintOpportunities, stats.book), 12, "Hints 1 through 12 were all played")
        XCTAssertEqual(total(\.hintSuccesses, stats.book), 1)
    }

    // MARK: Picker cancel and guards

    func testBackToHintsRestoresTheExactStateWithNoSideEffects() {
        let defaults = isolatedDefaults()
        let stats = StatsStore(defaults: defaults)
        let session = makeSession(stats: stats)
        revealAll(session)
        for _ in 0..<3 { session.nextHint() }

        let hint = session.currentHint
        let number = session.hintNumber
        let scores = session.scores
        let round = session.round
        let revealed = session.revealed

        for _ in 0..<3 {
            session.exitRound()
            XCTAssertEqual(session.phase, .pickWinner)
            session.nextHint() // not allowed while the picker is open
            XCTAssertEqual(session.hintNumber, number)
            session.resumeHinting()
            XCTAssertEqual(session.phase, .hinting)
            XCTAssertEqual(session.currentHint, hint)
            XCTAssertEqual(session.hintNumber, number)
            XCTAssertEqual(session.scores, scores)
            XCTAssertEqual(session.round, round)
            XCTAssertEqual(session.revealed, revealed)
        }
        XCTAssertTrue(stats.book.isEmpty)
        XCTAssertNil(defaults.data(forKey: StatsStore.key), "Nothing was saved")
    }

    func testOnlyTheCurrentRoundsTwoEchosCanBeConfirmed() {
        let stats = StatsStore(defaults: isolatedDefaults())
        let session = makeSession(stats: stats)
        revealAll(session)
        let echo = session.round.echoes[0]

        // Not at all while hints are still being given.
        XCTAssertFalse(session.recordWinner(echo))
        XCTAssertEqual(session.phase, .hinting)

        session.exitRound()
        let hinter = session.currentHint.player
        let otherHinter = session.teams.flatMap(\.players).first { !session.round.isEcho($0) && $0 != hinter }!
        let wrong = [
            hinter,                             // an active hinter
            otherHinter,                        // someone else in the game
            Player(name: "Zed"),                // someone who isn't playing
            Player(name: echo.name),            // same spelling, different game player
        ]
        for player in wrong {
            XCTAssertFalse(session.recordWinner(player), "\(player.name) is not an Echo this round")
            XCTAssertEqual(session.phase, .pickWinner)
            XCTAssertEqual(session.scores, [0, 0])
            XCTAssertTrue(stats.book.isEmpty)
        }

        // The round's own player is what gets recorded, whatever the caller passes.
        XCTAssertTrue(session.recordWinner(Player(id: echo.id, name: "Someone else")))
        XCTAssertEqual(session.phase, .results(echo: echo))
        XCTAssertEqual(stats.book.records[TextCleaning.key(echo.name)]?.echoSuccesses, 1)
        XCTAssertNil(stats.book.records["someone else"])
    }

    // MARK: Attribution and tallies

    func testActiveHinterIsCreditedWhetherTheEchoIsOnTheirTeamOrTheOther() {
        for echoTeam in 0...1 {
            let stats = StatsStore(defaults: isolatedDefaults())
            let session = makeSession(stats: stats)
            revealAll(session)
            session.nextHint()
            session.nextHint() // hint 3 is Team 1's turn again
            let active = session.currentHint
            XCTAssertEqual(active.team.index, 0)
            let echo = session.round.echoes[echoTeam]

            session.exitRound()
            XCTAssertTrue(session.recordWinner(echo))

            var expectedOpportunities: [String: Int] = [:]
            for n in 0...2 { expectedOpportunities[session.round.hintTurn(n).player.name, default: 0] += 1 }
            let book = stats.book
            for (name, count) in expectedOpportunities {
                let record = book.records[TextCleaning.key(name)]
                XCTAssertEqual(record?.hintOpportunities, count, "\(name), Echo on team \(echoTeam + 1)")
                XCTAssertEqual(record?.hintSuccesses, name == active.player.name ? 1 : 0)
            }
            XCTAssertEqual(book.records[TextCleaning.key(echo.name)]?.echoSuccesses, 1)
            XCTAssertEqual(total(\.echoSuccesses, book), 1)
            XCTAssertEqual(total(\.hintSuccesses, book), 1)
            XCTAssertEqual(book.roundsCompleted, 1)
        }
    }

    func testARoundIsTalliedOnceEvenWithCancelsAndRepeatedConfirms() {
        let defaults = isolatedDefaults()
        let stats = StatsStore(defaults: defaults)
        let session = makeSession(stats: stats)
        revealAll(session)
        session.nextHint()

        // Open the picker and back out a few times first.
        for _ in 0..<3 { session.exitRound(); session.resumeHinting() }
        XCTAssertTrue(stats.book.isEmpty)

        session.exitRound()
        let echo = session.round.echoes[0]
        XCTAssertTrue(session.recordWinner(echo))
        let afterFirst = stats.book
        XCTAssertFalse(session.recordWinner(echo), "A second tap does nothing")
        XCTAssertFalse(session.recordWinner(session.round.echoes[1]), "Neither does the other Echo")
        session.resumeHinting()
        session.exitRound()
        XCTAssertEqual(stats.book, afterFirst)
        XCTAssertEqual(session.scores, [1, 0])
        XCTAssertEqual(afterFirst.roundsCompleted, 1)
        XCTAssertEqual(total(\.hintOpportunities, afterFirst), 2, "Two clues were played, the winning one included")
        XCTAssertEqual(total(\.hintSuccesses, afterFirst), 1)
        XCTAssertEqual(StatsStore(defaults: defaults).book, afterFirst, "Saved the moment it was confirmed")
    }

    func testPlayAgainKeepsTeamsAndScoreAndCountsEachRoundOnce() {
        let stats = StatsStore(defaults: isolatedDefaults())
        let session = makeSession(stats: stats)
        let teams = session.teams
        revealAll(session)
        session.exitRound()
        let first = session.round.echoes[0]
        XCTAssertTrue(session.recordWinner(first))

        session.playAgain(theme: theme)
        XCTAssertEqual(session.teams, teams)
        XCTAssertEqual(session.scores, [1, 0])
        XCTAssertEqual(session.phase, .reveal(teamIndex: 0))
        XCTAssertEqual(stats.book.roundsCompleted, 1, "Starting a new round counts nothing")

        revealAll(session)
        session.nextHint()
        session.nextHint()
        session.exitRound()
        XCTAssertTrue(session.recordWinner(session.round.echoes[1]))

        XCTAssertEqual(session.scores, [1, 1])
        XCTAssertEqual(stats.book.roundsCompleted, 2)
        XCTAssertEqual(total(\.echoSuccesses, stats.book), 2)
        XCTAssertEqual(total(\.hintOpportunities, stats.book), 1 + 3)
        XCTAssertEqual(total(\.hintSuccesses, stats.book), 2)
    }

    // MARK: Persistence and names

    func testStatsSurviveRelaunchAndNamesNormalizeAcrossGames() {
        let defaults = isolatedDefaults()
        let store = StatsStore(defaults: defaults)
        store.record(CompletedRound(echoName: "Ana", clueGiverNames: ["Ben"]))
        store.record(CompletedRound(echoName: "  ANA ", clueGiverNames: [" ben ", "ana"]))

        XCTAssertEqual(store.book.records.count, 2)
        let ana = store.book.records["ana"]
        let ben = store.book.records["ben"]
        XCTAssertEqual(ana?.displayName, "Ana", "The first spelling is kept")
        XCTAssertEqual(ben?.displayName, "Ben")
        XCTAssertEqual(ana?.echoSuccesses, 2)
        XCTAssertEqual(ana?.hintOpportunities, 1)
        XCTAssertEqual(ana?.hintSuccesses, 1)
        XCTAssertEqual(ben?.hintOpportunities, 2)
        XCTAssertEqual(ben?.hintSuccesses, 1)

        let reloaded = StatsStore(defaults: defaults)
        XCTAssertEqual(reloaded.book, store.book)
        XCTAssertEqual(reloaded.book.bestEchos.map(\.displayName), ["Ana"])
    }

    func testPlayerIdsAreNeverTheStatsKey() {
        let stats = StatsStore(defaults: isolatedDefaults())
        // Two separate games with the same names: new player ids each time.
        for _ in 0..<2 {
            let session = makeSession(seed: 3, stats: stats)
            revealAll(session)
            session.exitRound()
            XCTAssertTrue(session.recordWinner(session.round.echoes[0]))
        }
        XCTAssertEqual(stats.book.roundsCompleted, 2)
        XCTAssertLessThanOrEqual(stats.book.records.count, fourNames.count)
        XCTAssertEqual(stats.book.bestEchos.count, 1, "Same person, same seed, same record")
        XCTAssertEqual(stats.book.bestEchos.first?.echoSuccesses, 2)
        XCTAssertTrue(stats.book.records.keys.allSatisfy { UUID(uuidString: $0) == nil })
    }

    func testRankingsAreStableAcrossTiesAndRelaunch() {
        let defaults = isolatedDefaults()
        let store = StatsStore(defaults: defaults)
        XCTAssertTrue(store.book.isEmpty)
        XCTAssertTrue(store.book.bestEchos.isEmpty)
        XCTAssertTrue(store.book.hintLeaders.isEmpty)

        store.record(CompletedRound(echoName: "Zed", clueGiverNames: ["Mia"]))
        store.record(CompletedRound(echoName: "Amy", clueGiverNames: ["Leo"]))
        store.record(CompletedRound(echoName: "Bob", clueGiverNames: ["Leo", "Mia"]))
        store.record(CompletedRound(echoName: "Bob", clueGiverNames: ["Kay"]))
        store.record(CompletedRound(echoName: "Zed", clueGiverNames: ["Ann"]))

        // Echo: Bob and Zed tie on 2 and sort by name; Amy has 1.
        XCTAssertEqual(store.book.bestEchos.map(\.displayName), ["Bob", "Zed", "Amy"])
        XCTAssertEqual(store.book.bestEchos.map(\.echoSuccesses), [2, 2, 1])
        // Hints: Mia 2 of 2; then Ann and Kay tie at 1 of 1 (by name); Leo 1 of 2.
        XCTAssertEqual(store.book.hintLeaders.map(\.displayName), ["Mia", "Ann", "Kay", "Leo"])
        XCTAssertEqual(store.book.hintLeaders.map(\.hintOpportunities), [2, 1, 1, 2])
        XCTAssertEqual(store.book.hintLeaders.map(\.hintPercent), [100, 100, 100, 50])

        let reloaded = StatsStore(defaults: defaults).book
        XCTAssertEqual(reloaded.bestEchos, store.book.bestEchos)
        XCTAssertEqual(reloaded.hintLeaders, store.book.hintLeaders)
    }

    func testHintLeaderboardPrefersRateOverVolume() {
        var book = StatsBook()
        book.record(CompletedRound(echoName: "Bea", clueGiverNames: ["Ana"]))
        for _ in 0..<3 {
            book.record(CompletedRound(echoName: "Bea", clueGiverNames: ["Ben", "Ben"]))
        }
        XCTAssertEqual(book.hintLeaders.map(\.displayName), ["Ana", "Ben"])
        XCTAssertEqual(book.hintLeaders.map(\.hintPercent), [100, 50])
    }

    func testHintPercentRoundsAndIsNilWithoutClues() {
        XCTAssertNil(PlayerRecord(key: "a", displayName: "A").hintPercent)
        XCTAssertEqual(PlayerRecord(key: "a", displayName: "A", hintSuccesses: 1, hintOpportunities: 3).hintPercent, 33)
        XCTAssertEqual(PlayerRecord(key: "a", displayName: "A", hintSuccesses: 2, hintOpportunities: 3).hintPercent, 67)
    }

    func testUnreadableStatsAreKeptAsideAndNeverOverwritten() {
        let defaults = isolatedDefaults()
        let junk = Data("not json".utf8)
        defaults.set(junk, forKey: StatsStore.key)
        let store = StatsStore(defaults: defaults)
        XCTAssertTrue(store.book.isEmpty)
        store.record(CompletedRound(echoName: "Ana", clueGiverNames: ["Ben"]))
        XCTAssertEqual(defaults.data(forKey: StatsStore.unreadableBackupKey), junk)
        XCTAssertEqual(StatsStore(defaults: defaults).book.roundsCompleted, 1)
    }

    func testStatsOnlyHoldTotalsNotGameHistory() throws {
        let defaults = isolatedDefaults()
        let store = StatsStore(defaults: defaults)
        store.record(CompletedRound(echoName: "Ana", clueGiverNames: ["Ben", "Cy"]))
        let json = try XCTUnwrap(String(data: try XCTUnwrap(defaults.data(forKey: StatsStore.key)), encoding: .utf8))
        XCTAssertFalse(json.contains("-"), "No UUIDs or timestamps are stored: \(json)")
    }

    // MARK: Practice and abandoned games

    @MainActor
    func testPracticeNeverWritesRecords() {
        let before = UserDefaults.standard.data(forKey: StatsStore.key)
        let model = PracticeTutorialModel()
        XCTAssertFalse(model.session.recordsStats)

        model.advance(expected: .intro)
        for index in 0..<model.samples.count {
            model.advance(expected: .reveal(index))
            model.advance(expected: .card(index))
        }
        model.advance(expected: .firstHint)
        model.advance(expected: .secondHint)
        let wrong = model.session.round.echo(of: model.session.teams[1 - model.guessingTeam.index])
        model.advance(expected: .winner, echo: wrong)
        XCTAssertNotNil(model.feedback)
        XCTAssertEqual(model.session.phase, .pickWinner)
        model.advance(expected: .winner, echo: model.guessingEcho)
        XCTAssertEqual(model.session.scores[model.guessingTeam.index], 1, "Practice has its own score")
        XCTAssertEqual(model.resultHeading, "\(model.guessingEcho.name) got it")

        XCTAssertEqual(UserDefaults.standard.data(forKey: StatsStore.key), before)
    }

    func testAbandonedRoundsAreNotCountedButFinishedOnesStay() {
        let defaults = isolatedDefaults()
        let stats = StatsStore(defaults: defaults)
        let app = AppModel(stats: stats, seed: 5)
        app.screen = .setup // games start from the setup screen only
        app.startGame(names: fourNames, theme: theme)
        let first = try! XCTUnwrap(app.session)
        revealAll(first)
        first.nextHint()
        first.exitRound()   // picker open, then the game is abandoned
        app.goHome()
        XCTAssertNil(app.session)
        XCTAssertTrue(stats.book.isEmpty)
        XCTAssertNil(defaults.data(forKey: StatsStore.key))

        app.screen = .setup
        app.startGame(names: fourNames, theme: theme)
        let second = try! XCTUnwrap(app.session)
        revealAll(second)
        second.exitRound()
        XCTAssertTrue(second.recordWinner(second.round.echoes[0]))
        second.playAgain(theme: theme)
        revealAll(second)
        second.nextHint()   // a second round starts and is abandoned
        app.goHome()
        XCTAssertEqual(stats.book.roundsCompleted, 1)
        XCTAssertEqual(total(\.hintOpportunities, stats.book), 1)
    }

    func testSessionsWithoutAStoreNeverRecord() {
        let session = makeSession()
        XCTAssertFalse(session.recordsStats)
        revealAll(session)
        session.exitRound()
        XCTAssertTrue(session.recordWinner(session.round.echoes[0]))
        XCTAssertEqual(session.scores, [1, 0])
    }

    func testSeededLaunchGivesTheSameFirstGame() {
        let a = AppModel(stats: StatsStore(defaults: isolatedDefaults()), seed: 9)
        let b = AppModel(stats: StatsStore(defaults: isolatedDefaults()), seed: 9)
        a.screen = .setup
        b.screen = .setup
        a.startGame(names: fourNames, theme: theme)
        b.startGame(names: fourNames, theme: theme)
        XCTAssertEqual(a.session?.teams.map { $0.players.map(\.name) }, b.session?.teams.map { $0.players.map(\.name) })
        XCTAssertEqual(a.session?.round.word, b.session?.round.word)
        XCTAssertEqual(a.session?.round.echoes.map(\.name), b.session?.round.echoes.map(\.name))
    }

    // MARK: Launch context

    func testLaunchContextOnlyChangesAnythingWithTheTestFlag() {
        XCTAssertEqual(LaunchContext.parse(["Crosstalk", "-crosstalk-ui-seed", "4"]), .production)
        XCTAssertNil(LaunchContext.production.suiteName)
        XCTAssertNil(LaunchContext.production.seed)

        let test = LaunchContext.parse([
            "Crosstalk", LaunchContext.flag, LaunchContext.suiteFlag, "My-Suite",
            LaunchContext.seedFlag, "42", LaunchContext.resetFlag,
        ])
        XCTAssertEqual(test.suiteName, "My-Suite")
        XCTAssertEqual(test.seed, 42)
        XCTAssertTrue(test.resetsData)
        XCTAssertTrue(test.staticPointers)

        let bare = LaunchContext.parse([LaunchContext.flag])
        XCTAssertEqual(bare.suiteName, LaunchContext.defaultSuite)
        XCTAssertNil(bare.seed)
        XCTAssertFalse(bare.resetsData)
    }

    // MARK: Saved parties

    func testSavingAPartyClearsNamesOnlyWhenTheSaveWorks() {
        let stats = StatsStore(defaults: isolatedDefaults())
        stats.record(CompletedRound(echoName: "Ana", clueGiverNames: ["Ben"]))
        let statsBefore = stats.book
        let templates = PartyTemplateStore(defaults: isolatedDefaults())
        let existing = templates.save(name: "Old crew", playerNames: ["Ann", "Bo"])
        let app = AppModel(stats: stats)
        app.draftPlayers = fourNames.map { Player(name: $0) }

        // A failed save (no party name) leaves everything alone.
        XCTAssertNil(app.saveDraftAsParty(name: "   ", into: templates))
        XCTAssertEqual(app.draftPlayers.map(\.name), fourNames)
        XCTAssertEqual(templates.templates.count, 1)

        let saved = app.saveDraftAsParty(name: " Friday ", into: templates)
        XCTAssertEqual(saved?.name, "Friday")
        XCTAssertEqual(saved?.playerNames, fourNames)
        XCTAssertTrue(app.draftPlayers.isEmpty)
        XCTAssertEqual(templates.templates.map(\.name), ["Old crew", "Friday"])
        XCTAssertEqual(templates.templates.first, existing, "Existing parties are untouched")
        XCTAssertEqual(stats.book, statsBefore, "Stats are untouched")

        // With nothing entered there is nothing to save.
        XCTAssertNil(app.saveDraftAsParty(name: "Empty", into: templates))
        XCTAssertEqual(templates.templates.count, 2)
    }

    func testTappingASavedPartyStartsTheNextGameWithTheCurrentTheme() {
        let templates = PartyTemplateStore(defaults: isolatedDefaults())
        let app = AppModel(stats: StatsStore(defaults: isolatedDefaults()), seed: 1)
        app.screen = .setup
        app.draftPlayers = fourNames.map { Player(name: $0) }
        let saved = try! XCTUnwrap(app.saveDraftAsParty(name: "Friday", into: templates))
        XCTAssertTrue(app.draftPlayers.isEmpty)

        let current = WordTheme(id: "current", name: "Current", words: ["rocket", "planet"])
        XCTAssertTrue(app.loadParty(saved, theme: current), "One tap, no second Start Game")
        XCTAssertEqual(app.screen, .game)
        XCTAssertEqual(app.draftPlayers.map(\.name), fourNames)
        let session = try! XCTUnwrap(app.session)
        XCTAssertEqual(session.round.theme.id, "current")
        XCTAssertEqual(Set(session.teams.flatMap(\.players).map(\.name)), Set(fourNames))
        XCTAssertEqual(session.phase, .reveal(teamIndex: 0))
    }

    func testSavedPartiesCannotBypassPlayerLimitsOrDuplicateChecks() {
        func attempt(_ names: [String]) -> (started: Bool, app: AppModel) {
            let app = AppModel(stats: StatsStore(defaults: isolatedDefaults()))
            app.screen = .setup
            let started = app.loadParty(PartyTemplate(name: "Legacy", playerNames: names), theme: theme)
            return (started, app)
        }

        let tooFew = attempt(["Ana", "Ben"])
        XCTAssertFalse(tooFew.started)
        XCTAssertNil(tooFew.app.session)
        XCTAssertEqual(tooFew.app.screen, .setup)
        XCTAssertEqual(tooFew.app.draftPlayers.map(\.name), ["Ana", "Ben"], "Still loaded so more can be added")

        let tooMany = attempt((1...25).map { "P\($0)" })
        XCTAssertFalse(tooMany.started)
        XCTAssertNil(tooMany.app.session)
        XCTAssertEqual(tooMany.app.draftPlayers.count, GameRules.maxPlayers)

        // Duplicates collapse by the one shared rule before counting.
        let onlyThreeReal = attempt(["Ana", "ana", "Ben", "Cy"])
        XCTAssertFalse(onlyThreeReal.started)
        XCTAssertEqual(onlyThreeReal.app.draftPlayers.map(\.name), ["Ana", "Ben", "Cy"])

        let fourReal = attempt(["Ana", "ana", "Ben", "Cy", "Di"])
        XCTAssertTrue(fourReal.started)
        XCTAssertEqual(fourReal.app.session?.teams.flatMap(\.players).count, 4)

        // Long names are cut to the name limit first, which can create duplicates.
        let long = [String(repeating: "x", count: 25), String(repeating: "x", count: 22)]
        let collapsed = attempt(long + ["Ben", "Cy"])
        XCTAssertFalse(collapsed.started)
        XCTAssertEqual(collapsed.app.draftPlayers.count, 3)
        XCTAssertTrue(collapsed.app.draftPlayers.allSatisfy { $0.name.count <= GameRules.maxNameLength })

        // Only from the setup screen.
        let app = AppModel(stats: StatsStore(defaults: isolatedDefaults()))
        XCTAssertFalse(app.loadParty(PartyTemplate(name: "P", playerNames: fourNames), theme: theme))
        XCTAssertNil(app.session)
    }

    func testPartyLoadMatchesWhatTheSetupScreenShows() {
        let load = PartyLoad(PartyTemplate(name: "P", playerNames: fourNames))
        XCTAssertEqual(load.names, fourNames)
        XCTAssertTrue(load.startsImmediately)
    }

    func testSavedPartyArrowStaysStillWithReduceMotion() {
        XCTAssertFalse(SavedPartyPointer.animates(reduceMotion: true))
        XCTAssertFalse(SavedPartyPointer.animates(reduceMotion: true, staticPointers: true))
        XCTAssertFalse(SavedPartyPointer.animates(reduceMotion: false, staticPointers: true))
        XCTAssertTrue(SavedPartyPointer.animates(reduceMotion: false))
    }
}
