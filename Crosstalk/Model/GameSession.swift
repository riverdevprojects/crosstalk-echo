import Foundation

/// A sitting of the game: fixed teams, a running score, and the current round.
final class GameSession: ObservableObject {
    enum Phase: Equatable {
        /// Players on `teamIndex` are tapping their names to see their cards.
        case reveal(teamIndex: Int)
        /// Hints are being given; see `currentHint`.
        case hinting
        /// Someone tapped Echo got it; asking which of the two Echos said the word.
        case pickWinner
        /// Round over. `echo` is the Echo who said the word.
        case results(echo: Player)
    }

    let teams: [Team]
    @Published private(set) var round: Round
    @Published private(set) var phase: Phase = .reveal(teamIndex: 0)
    @Published private(set) var scores: [Int] = [0, 0]
    @Published private(set) var revealed: Set<Player.ID> = []
    @Published private(set) var hintNumber = 0

    private var usedWords: Set<String> = []
    private var rng: any RandomNumberGenerator
    /// Where finished rounds are saved. Nil for practice and screenshot
    /// fixtures, which never write stats.
    private let stats: StatsStore?

    init(
        players: [Player],
        theme: WordTheme,
        rng: any RandomNumberGenerator = SystemRandomNumberGenerator(),
        stats: StatsStore? = nil
    ) {
        var generator = AnyRNG(rng)
        teams = GameEngine.makeTeams(from: players, using: &generator)
        round = GameEngine.makeRound(teams: teams, theme: theme, usedWords: [], using: &generator)
        self.rng = generator.base
        self.stats = stats
        usedWords.insert(TextCleaning.key(round.word))
    }

    /// True when finished rounds of this session are saved to stats.
    var recordsStats: Bool { stats != nil }

    var currentHint: HintTurn { round.hintTurn(hintNumber) }

    func hasRevealed(_ player: Player) -> Bool { revealed.contains(player.id) }

    /// Call after a player has seen their card and hidden it again. When the
    /// whole team has looked, moves on to the other team, then to hinting.
    func markRevealed(_ player: Player) {
        guard case let .reveal(index) = phase, teams[index].players.contains(player) else { return }
        revealed.insert(player.id)
        guard teams[index].players.allSatisfy({ revealed.contains($0.id) }) else { return }
        phase = index == 0 ? .reveal(teamIndex: 1) : .hinting
    }

    /// The phone holder tapped Next hint: next hinter, on the other team.
    /// There is no hint limit.
    func nextHint() {
        guard phase == .hinting else { return }
        hintNumber += 1
    }

    /// The phone holder tapped Echo got it: ask which Echo said the word.
    func exitRound() {
        guard phase == .hinting else { return }
        phase = .pickWinner
    }

    /// Back to hints from the picker. Changes nothing but the phase: the same
    /// clue and hinter are showing, and no score or stat is touched.
    func resumeHinting() {
        guard phase == .pickWinner else { return }
        phase = .hinting
    }

    /// The phone holder chose which Echo said the word. Only one of this
    /// round's two Echos is accepted, and only once per round: that Echo's team
    /// scores, the round is saved to stats, and the results appear.
    /// Returns false (and changes nothing) for anyone else or a repeat.
    @discardableResult
    func recordWinner(_ player: Player) -> Bool {
        guard phase == .pickWinner, let teamIndex = round.echoTeamIndex(of: player) else { return false }
        let echo = round.echoes[teamIndex]
        scores[teamIndex] += 1
        // Every clue up to and including this one is a played clue. The one
        // being given right now is credited, whichever team the Echo is on.
        let clueGivers = (0...hintNumber).map { round.hintTurn($0).player.name }
        stats?.record(CompletedRound(echoName: echo.name, clueGiverNames: clueGivers))
        phase = .results(echo: echo)
        return true
    }

    /// Same teams, new word, re-picked Echos. Score carries over. Only works
    /// from the results screen, so a double tap can't use up a second word.
    func playAgain(theme: WordTheme) {
        guard case .results = phase else { return }
        var generator = AnyRNG(rng)
        round = GameEngine.makeRound(teams: teams, theme: theme, usedWords: usedWords, using: &generator)
        rng = generator.base
        usedWords.insert(TextCleaning.key(round.word))
        revealed = []
        hintNumber = 0
        phase = .reveal(teamIndex: 0)
    }
}

/// Lets the session hold any generator (seeded ones in tests, the system one
/// in the app) while still calling the generic engine functions.
struct AnyRNG: RandomNumberGenerator {
    var base: any RandomNumberGenerator
    init(_ base: any RandomNumberGenerator) { self.base = base }
    mutating func next() -> UInt64 { base.next() }
}

/// A small seeded generator for the app's own deterministic launch context
/// (see `LaunchContext`). Tests have their own `SeededRNG`.
struct SplitMix64Generator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
