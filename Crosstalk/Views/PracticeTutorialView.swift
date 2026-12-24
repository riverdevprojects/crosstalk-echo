import SwiftUI

private struct PracticeGenerator: RandomNumberGenerator {
    private var state: UInt64 = 0xC205_57A1_2026_0001

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

@MainActor
final class PracticeTutorialModel: ObservableObject {
    enum Step: Hashable {
        case intro
        case reveal(Int)
        case card(Int)
        case firstHint
        case secondHint
        case winner
        case results
    }

    enum Action: Equatable {
        case start
        case reveal(String)
        case hide
        case nextHint
        case echoGotIt
        /// Pick the Echo with this name.
        case chooseEcho(String)
        case done

        var title: String {
            switch self {
            case .start: return "Start practice"
            case let .reveal(name): return name
            case .hide: return "Hide"
            case .nextHint: return "Next hint"
            case .echoGotIt: return "Echo got it"
            case let .chooseEcho(name): return name
            case .done: return "Done"
            }
        }
    }

    struct Sample {
        let team: Team
        let player: Player
    }

    let session: GameSession
    let samples: [Sample]
    @Published private(set) var step: Step = .intro
    @Published private(set) var feedback: String?

    init() {
        let players = ["Alex", "Bea", "Cam", "Dana"].map { Player(name: $0) }
        let theme = WordTheme(id: "practice-animals", name: "Animals", words: ["penguin"])
        // No stats store: practice never writes a real record.
        let game = GameSession(players: players, theme: theme, rng: PracticeGenerator(), stats: nil)
        session = game
        samples = game.teams.flatMap { team -> [Sample] in
            let ordered = game.round.hinters(of: team) + [game.round.echo(of: team)]
            return ordered.map { Sample(team: team, player: $0) }
        }
    }

    var action: Action {
        switch step {
        case .intro: return .start
        case let .reveal(index): return .reveal(samples[index].player.name)
        case .card: return .hide
        case .firstHint: return .nextHint
        case .secondHint: return .echoGotIt
        case .winner: return .chooseEcho(guessingEcho.name)
        case .results: return .done
        }
    }

    /// The Echo on the team that didn't give this clue guesses first.
    var guessingTeam: Team {
        session.teams[1 - session.currentHint.team.index]
    }

    var guessingEcho: Player {
        session.round.echo(of: guessingTeam)
    }

    var word: String { WordDisplay.format(session.round.word) }

    var resultHeading: String {
        guard case let .results(echo) = session.phase else { return "" }
        return "\(echo.name) got it"
    }

    /// Returns true only when the user has finished and the cover should close.
    /// Capturing the displayed step keeps an old button from advancing a new one.
    /// `echo` is the Echo chosen on the winner step.
    @discardableResult
    func advance(expected: Step, echo: Player? = nil) -> Bool {
        guard expected == step else { return false }
        if step != .winner && echo != nil { return false }

        switch step {
        case .intro:
            step = .reveal(0)
        case let .reveal(index):
            step = .card(index)
        case let .card(index):
            let sample = samples[index]
            session.markRevealed(sample.player)
            guard session.hasRevealed(sample.player) else { return false }
            if index + 1 < samples.count {
                step = .reveal(index + 1)
            } else if session.phase == .hinting {
                step = .firstHint
            }
        case .firstHint:
            session.nextHint()
            step = .secondHint
        case .secondHint:
            session.exitRound()
            step = .winner
        case .winner:
            guard let echo else { return false }
            guard echo.id == guessingEcho.id else {
                feedback = "Not this time. \(guessingEcho.name) said it first."
                return false
            }
            feedback = nil
            guard session.recordWinner(echo) else { return false }
            step = .results
        case .results:
            return true
        }
        return false
    }
}

@MainActor
struct PracticeTutorialView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @StateObject private var model: PracticeTutorialModel
    @State private var showingRules = false
    @AccessibilityFocusState private var instructionsFocused: Bool
    private let staticPointer: Bool

    init(model: PracticeTutorialModel? = nil, staticPointer: Bool = false) {
        _model = StateObject(wrappedValue: model ?? PracticeTutorialModel())
        self.staticPointer = staticPointer
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            GeometryReader { geometry in
                if textSize.isAccessibilitySize || geometry.size.height < 420 {
                    scrollingPage(includeActions: true)
                } else {
                    VStack(spacing: 8) {
                        scrollingPage(includeActions: false)
                        actions
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, Style.screenMargin)
        .foregroundStyle(AfterHours.text)
        .background(AfterHours.ink.ignoresSafeArea())
        .sheet(isPresented: $showingRules) { RulesView() }
        .onChange(of: model.feedback) { message in
            if let message { VoiceOver.announce(message) }
        }
        .task(id: model.step) {
            instructionsFocused = false
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled else { return }
            instructionsFocused = true
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Group {
                    if textSize.isAccessibilitySize {
                        Image(systemName: "xmark")
                            .font(.system(size: 19, weight: .semibold))
                            .frame(width: Style.minTouchTarget, height: Style.minTouchTarget)
                    } else {
                        Text("Close")
                            .font(.subheadline.bold())
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .frame(minHeight: Style.minTouchTarget)
                    }
                }
                .overlay(Capsule().strokeBorder(AfterHours.line))
                .contentShape(Capsule())
            }
            .accessibilityLabel("Close")
            .accessibilityHint("Leave practice and return home.")
            .accessibilityIdentifier("practice-close")
            Spacer(minLength: 0)
            Button { showingRules = true } label: {
                Text("Rules")
                    .underline()
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(AfterHours.cool)
                    .frame(minWidth: Style.minTouchTarget, minHeight: Style.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("practice-rules")
        }
        .buttonStyle(.plain)
        .padding(.vertical, Style.tightGap)
    }

    private func scrollingPage(includeActions: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                instructions
                    .accessibilityElement(children: .combine)
                    .accessibilityFocused($instructionsFocused)
                    .accessibilityIdentifier("practice-instructions")
                if let feedback = model.feedback {
                    Text(feedback)
                        .font(.subheadline.bold())
                        .foregroundStyle(AfterHours.warm)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("practice-feedback")
                }
                if includeActions { actions }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
        }
        .id(model.step)
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(marker)
                .font(.footnote.bold())
                .foregroundStyle(AfterHours.warm)
            Text(heading)
                .font(Style.font(32, weight: .bold, relativeTo: .largeTitle))
                .accessibilityAddTraits(.isHeader)
            instructionCard
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var marker: String {
        switch model.step {
        case .intro: return "HOW TO PLAY"
        case let .reveal(index), let .card(index):
            let sample = model.samples[index]
            return "Sample player \(index + 1) of \(model.samples.count) · \(sample.team.name)"
        case .firstHint, .secondHint:
            return "Hint \(model.session.currentHint.number + 1) · \(model.session.currentHint.team.name)"
        case .winner: return "PRACTICE · NAME THE ECHO"
        case .results: return "PRACTICE SCORE"
        }
    }

    private var heading: String {
        switch model.step {
        case .intro: return "Practice round"
        case let .reveal(index): return "\(model.samples[index].player.name)’s turn"
        case let .card(index): return model.samples[index].player.name
        case .firstHint, .secondHint:
            return "\(model.session.currentHint.player.name) gives a clue"
        case .winner: return "Which Echo got it?"
        case .results: return model.resultHeading
        }
    }

    private var instructionCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            cardContents
        }
        .font(.body)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            shape.fill(LinearGradient(
                colors: [AfterHours.cardLight, AfterHours.card, AfterHours.panel],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ))
        }
        .overlay(shape.strokeBorder(AfterHours.cool.opacity(0.4)))
    }

    @ViewBuilder private var cardContents: some View {
        switch model.step {
        case .intro:
            Text("Try one round with four sample players. This won’t affect your real games.")
            let names = model.samples.map { $0.player.name }.joined(separator: ", ")
            Text(names)
                .font(.subheadline.bold())
                .foregroundStyle(AfterHours.cool)
        case let .reveal(index):
            let sample = model.samples[index]
            Text("Tap \(sample.player.name)’s name to see their private card.")
            if index == 0 {
                detail("Each team has one Echo. Everyone else sees the same word.")
            } else {
                detail("In a real game, only the player holding the phone looks.")
            }
        case let .card(index):
            roleCard(for: model.samples[index].player)
        case .firstHint:
            clue("It’s a bird that can’t fly.")
            Text("\(model.guessingEcho.name), the other team’s Echo, guesses first. Each Echo gets \(GameRules.guessesPerEcho) guesses.")
            detail("Neither Echo got it. It’s the other team’s turn to give a clue.")
        case .secondHint:
            clue("It waddles on ice.")
            Text("\(model.guessingEcho.name), the Echo on \(model.guessingTeam.name), says “\(model.word).” That’s right!")
        case .winner:
            Text("\(model.guessingEcho.name) said “\(model.word)” first.")
            detail("Choose \(model.guessingEcho.name) to give \(model.guessingTeam.name) the point.")
        case .results:
            resultsCard
        }
    }

    @ViewBuilder private func roleCard(for player: Player) -> some View {
        switch model.session.round.card(for: player) {
        case let .word(word):
            Text("Your word is")
                .font(.subheadline.bold())
                .foregroundStyle(AfterHours.cool)
            Text(WordDisplay.format(word))
                .font(Style.font(34, weight: .bold, relativeTo: .largeTitle))
            Text("Give a spoken clue on your turn. Don’t say the word.")
        case let .echo(themeName):
            Text("You are the Echo")
                .font(.title2.bold())
                .foregroundStyle(AfterHours.warm)
            Text(themeName.map { "Theme: \($0)" } ?? "No theme")
                .font(.headline)
            Text("You don’t see the word. Listen to both teams’ clues and guess it.")
        }
        detail("Hide the card before passing the phone.")
    }

    private func clue(_ text: String) -> some View {
        Text("“\(text)”")
            .font(.title3.bold())
            .foregroundStyle(AfterHours.cool)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(AfterHours.muted)
    }

    private var resultsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The word was \(model.word).")
                .font(.headline)
            ForEach(model.session.teams) { team in
                Text("\(team.name): \(model.session.scores[team.index])")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(AfterHours.cool)
            }
            Text("The first Echo to say the word wins. There is no clue limit.")
            detail("Practice rounds are never saved to Stats.")
        }
    }

    private var actions: some View {
        let expected = model.step
        let action = model.action
        return VStack(spacing: 8) {
            if case .chooseEcho = action {
                ForEach(model.session.teams) { team in
                    echoChoice(team, expected: expected, highlighted: team.index == model.guessingTeam.index)
                }
            } else {
                VStack(spacing: 3) {
                    Button(action.title) { perform(expected: expected) }
                        .buttonStyle(AfterHoursButton())
                        .overlay(actionBorder)
                        .accessibilityHint(actionHint)
                        .accessibilityIdentifier("practice-primary")
                    pointer
                }
            }
        }
        .padding(.bottom, Style.tightGap)
        .settlesAfterChange(of: model.step, for: Style.cardSettle)
    }

    private var actionHint: String {
        switch model.action {
        case .start: return "Meet the first sample player."
        case .reveal: return "Show this player’s card."
        case .hide: return "Hide this card and continue."
        case .nextHint: return "Neither Echo got it."
        case .echoGotIt: return "Choose which Echo said the word."
        case .chooseEcho: return "Choose the Echo who guessed correctly."
        case .done: return "Return home."
        }
    }

    private func echoChoice(_ team: Team, expected: PracticeTutorialModel.Step, highlighted: Bool) -> some View {
        let echo = model.session.round.echo(of: team)
        return VStack(spacing: 3) {
            Button {
                perform(expected: expected, echo: echo)
            } label: {
                VStack(spacing: 2) {
                    Text(echo.name)
                    Text("\(team.name) Echo").font(.subheadline)
                }
            }
            .buttonStyle(AfterHoursButton(primary: highlighted))
            .overlay {
                if highlighted { actionBorder }
            }
            .accessibilityLabel("\(echo.name), \(team.name) Echo")
            .accessibilityHint(highlighted ? "Give this Echo’s team the practice point." : "Check which Echo said the word.")
            .accessibilityIdentifier("practice-echo-\(team.index + 1)")
            if highlighted { pointer }
        }
    }

    private var actionBorder: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(AfterHours.warm, lineWidth: 3)
            .allowsHitTesting(false)
    }

    private var pointer: some View {
        PracticePointer(animated: PracticePointer.animates(
            reduceMotion: reduceMotion, staticPointer: staticPointer, rulesShowing: showingRules))
            .frame(height: 32)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func perform(expected: PracticeTutorialModel.Step, echo: Player? = nil) {
        if model.advance(expected: expected, echo: echo) {
            dismiss()
        }
    }
}

struct PracticePointer: View {
    let animated: Bool

    /// The hand bobs only when nothing asks for stillness: Reduce Motion, a
    /// UI-test launch (a never-ending animation keeps the app from going idle),
    /// or the rules sheet covering it.
    static func animates(reduceMotion: Bool, staticPointer: Bool, rulesShowing: Bool) -> Bool {
        !reduceMotion && !staticPointer && !rulesShowing
    }

    var body: some View {
        Group {
            if animated {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let time = context.date.timeIntervalSinceReferenceDate
                    hand.offset(y: CGFloat(2.5 * sin(time * 3.5)))
                }
            } else {
                hand
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var hand: some View {
        Image(systemName: "hand.point.up.fill")
            .font(.system(size: 23, weight: .semibold))
            .foregroundStyle(AfterHours.warm)
    }
}
