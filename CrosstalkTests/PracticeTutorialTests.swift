import XCTest
@testable import Crosstalk

@MainActor
final class PracticeTutorialTests: XCTestCase {
    func testGuidedRoundUsesRealCardsTurnsAndScore() {
        let model = PracticeTutorialModel()
        let game = model.session
        XCTAssertEqual(model.step, .intro)
        XCTAssertEqual(model.action, .start)
        XCTAssertEqual(game.round.theme.name, "Animals")
        XCTAssertEqual(game.round.word, "penguin")
        XCTAssertEqual(model.samples.count, 4)
        XCTAssertEqual(Set(model.samples.map { $0.player.id }).count, 4)

        model.advance(expected: .intro)
        model.advance(expected: .intro)
        XCTAssertEqual(model.step, .reveal(0))

        for index in 0..<4 {
            let sample = model.samples[index]
            let team = game.teams[index / 2]
            XCTAssertEqual(sample.team, team)
            XCTAssertEqual(game.phase, .reveal(teamIndex: team.index))
            XCTAssertEqual(model.action, .reveal(sample.player.name))
            XCTAssertFalse(game.hasRevealed(sample.player))
            model.advance(expected: .reveal(index))
            XCTAssertEqual(model.step, .card(index))
            XCTAssertEqual(model.action, .hide)
            let card = game.round.card(for: sample.player)
            if index.isMultiple(of: 2) {
                XCTAssertEqual(card, .word("penguin"))
                XCTAssertEqual(sample.player, game.round.hinters(of: team).first)
            } else {
                XCTAssertEqual(card, .echo(themeName: "Animals"))
                XCTAssertEqual(sample.player, game.round.echo(of: team))
            }
            XCTAssertFalse(game.hasRevealed(sample.player))
            model.advance(expected: .card(index))
            model.advance(expected: .card(index))
            XCTAssertTrue(game.hasRevealed(sample.player))
            XCTAssertEqual(game.revealed.count, index + 1)
        }

        XCTAssertEqual(game.phase, .hinting)
        XCTAssertEqual(model.step, .firstHint)
        XCTAssertEqual(model.action, .nextHint)
        XCTAssertEqual(game.currentHint.player, model.samples[0].player)
        XCTAssertEqual(model.guessingEcho, model.samples[3].player)
        model.advance(expected: .firstHint)
        model.advance(expected: .firstHint)
        XCTAssertEqual(game.hintNumber, 1)
        XCTAssertEqual(game.currentHint.player, model.samples[2].player)
        XCTAssertEqual(model.guessingEcho, model.samples[1].player)
        XCTAssertEqual(model.step, .secondHint)
        XCTAssertEqual(model.action, .echoGotIt)
        model.advance(expected: .secondHint)
        XCTAssertEqual(game.phase, .pickWinner)
        XCTAssertEqual(model.step, .winner)

        let winner = model.guessingTeam.index
        XCTAssertNotEqual(winner, game.currentHint.team.index)
        let echo = model.guessingEcho
        let otherEcho = game.round.echo(of: game.teams[1 - winner])
        XCTAssertEqual(model.action, .chooseEcho(echo.name))
        XCTAssertEqual(model.action.title, echo.name)
        model.advance(expected: .winner, echo: otherEcho)
        XCTAssertNotNil(model.feedback)
        XCTAssertEqual(game.phase, .pickWinner)
        XCTAssertEqual(game.scores, [0, 0])
        // A hinter is not a choice either.
        model.advance(expected: .winner, echo: game.currentHint.player)
        XCTAssertEqual(game.phase, .pickWinner)
        model.advance(expected: .winner, echo: echo)
        model.advance(expected: .winner, echo: echo)
        XCTAssertNil(model.feedback)
        XCTAssertEqual(model.step, .results)
        XCTAssertEqual(game.phase, .results(echo: echo))
        XCTAssertEqual(game.scores[winner], 1)
        XCTAssertEqual(game.scores[1 - winner], 0)
        XCTAssertEqual(model.resultHeading, "\(echo.name) got it")
        XCTAssertFalse(game.recordsStats, "Practice never writes stats")
        XCTAssertEqual(model.action, .done)
        XCTAssertTrue(model.advance(expected: .results))
    }

    func testSeparateRunsStartFreshWithTheSameSampleOrder() {
        let first = PracticeTutorialModel()
        first.advance(expected: .intro)
        for index in 0..<4 {
            first.advance(expected: .reveal(index))
            first.advance(expected: .card(index))
        }
        first.advance(expected: .firstHint)
        first.advance(expected: .secondHint)
        first.advance(expected: .winner, echo: first.guessingEcho)

        let fresh = PracticeTutorialModel()
        XCTAssertFalse(first.session === fresh.session)
        XCTAssertEqual(first.session.scores.reduce(0, +), 1)
        XCTAssertEqual(fresh.step, .intro)
        XCTAssertEqual(fresh.session.phase, .reveal(teamIndex: 0))
        XCTAssertTrue(fresh.session.revealed.isEmpty)
        XCTAssertEqual(fresh.session.hintNumber, 0)
        XCTAssertEqual(fresh.session.scores, [0, 0])
        XCTAssertEqual(first.samples.map { $0.player.name }, fresh.samples.map { $0.player.name })
    }
}
