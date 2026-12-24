import SwiftUI

/// Hosts a game session. Content follows the session's phase.
struct GameView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeStore
    @ObservedObject var session: GameSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    @State private var confirmingQuit = false
    @State private var direction = PushDirection()

    var body: some View {
        // Every phase change moves forward except "Back to hints".
        let _ = direction.update(to: session.phase, layoutDirection: layoutDirection) { old, new in
            old == .pickWinner && new == .hinting
        }

        VStack(spacing: 0) {
            // Back goes back one step, and asks first whenever that step would
            // leave the game, so one tap never discards a round.
            if session.phase == .hinting {
                AfterHoursHeader(actionTitle: "Back", showsBackArrow: true, actionIdentifier: "game-back") {
                    back()
                }
            } else if !isResults {
                TopBar(leading: ("Back", { back() }), leadingArrow: true, leadingIdentifier: "game-back")
            }

            // Overlap the old and new phase while they slide, instead of
            // stacking them in the VStack.
            ZStack {
                Group {
                    switch session.phase {
                    case let .reveal(teamIndex):
                        RevealView(session: session, team: session.teams[teamIndex])
                            .id(teamIndex)
                    case .hinting:
                        HintView(session: session)
                    case .pickWinner:
                        WinnerView(session: session)
                    case let .results(echo):
                        ResultsView(session: session, echo: echo) {
                            session.playAgain(theme: themes.selected)
                        } onHome: {
                            app.goHome()
                        }
                    }
                }
                .transition(Style.screenTransition(direction, reduceMotion: reduceMotion))
            }
            .frame(maxHeight: .infinity)
            .settlesAfterChange(of: session.phase)
        }
        .background {
            if session.phase == .hinting {
                AfterHours.ink
                    .padding(.horizontal, -Style.screenMargin)
                    .ignoresSafeArea()
            }
        }
        .screen()
        .animation(reduceMotion ? Style.fade : Style.push, value: session.phase)
        // Nobody touches the phone while hints are being talked through, so
        // keep the screen from auto-locking for the length of a game.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        // The game moves on by itself (Team 2's turn, hinting); tell
        // VoiceOver the screen changed so it reads the new one.
        .onChange(of: session.phase) { _ in VoiceOver.screenChanged() }
        .confirmationDialog("End this game?", isPresented: $confirmingQuit, titleVisibility: .visible) {
            Button("End game", role: .destructive) { app.goHome() }
            Button("Keep playing", role: .cancel) {}
        } message: {
            Text("The score will be lost. Rounds you already finished stay in Stats.")
        }
    }

    private var isResults: Bool {
        if case .results = session.phase { return true }
        return false
    }

    /// What the in-game Back does.
    enum BackAction: Equatable {
        /// Leaving would discard the round, so "End this game?" asks first.
        case confirmLeavingGame
        /// Same as Back to hints: the same clue and hinter, nothing recorded.
        case backToHints
        /// Results has no Back; it offers Play again and Home.
        case none
    }

    /// Back is one step back. From "Which Echo got it?" that step is the hint it
    /// came from, so the top Back and Back to hints agree and nothing needs
    /// confirming. From a card list or the hints, one step back leaves the game.
    static func backAction(for phase: GameSession.Phase) -> BackAction {
        switch phase {
        case .reveal, .hinting: return .confirmLeavingGame
        case .pickWinner: return .backToHints
        case .results: return .none
        }
    }

    private func back() {
        switch Self.backAction(for: session.phase) {
        case .confirmLeavingGame: confirmingQuit = true
        case .backToHints: session.resumeHinting()
        case .none: break
        }
    }
}

/// VoiceOver doesn't notice when a screen is replaced in place or when
/// Next hint swaps the hinter's name, so these say it out loud.
enum VoiceOver {
    /// Wait for the new content to appear, and don't talk over VoiceOver's
    /// own feedback for the button that was just tapped.
    private static let delay: TimeInterval = 0.3

    static func screenChanged() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
    }

    static func announce(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }
}

// MARK: - Reveal

/// One team passes the phone around; each player taps their name to see
/// their card. When everyone has looked, the session moves on by itself.
struct RevealView: View {
    @ObservedObject var session: GameSession
    let team: Team

    @State private var showing: Player?
    @State private var justHidden: Player?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let teamColor = Style.team(team.index)

        VStack(spacing: Style.gap) {
            VStack(spacing: Style.tightGap) {
                Text(team.name)
                    .font(Style.title)
                    .foregroundStyle(teamColor)
                Text("Tap your name to see your card.")
                    .font(Style.caption)
                    .foregroundStyle(Style.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, Style.gap)

            ScrollView {
                VStack(spacing: Style.gap) {
                    ForEach(team.players) { player in
                        let done = session.hasRevealed(player)
                        Button {
                            showing = player
                        } label: {
                            HStack {
                                Text(player.name).font(Style.headline)
                                Spacer()
                                if done {
                                    DrawnCheckmark(color: teamColor)
                                }
                            }
                            .box(filled: !done)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.row)
                        .disabled(done)
                        .opacity(done ? Style.seenOpacity : 1)
                        .animation(reduceMotion ? Style.fade : Style.check, value: done)
                        .accessibilityLabel(player.name)
                        .accessibilityValue(done ? "Seen" : "")
                        .accessibilityHint(done ? "" : "Shows your card.")
                    }
                }
                .padding(.bottom, Style.screenMargin)
            }
            // Hide sits over the bottom of this list. Without a pause, the
            // second tap of a quick double tap on Hide could open the next
            // card in front of the wrong person.
            .settlesAfterChange(of: showing, for: Style.cardSettle)
        }
        // Mark the player as seen only after the card has fully closed, so the
        // switch to the next team never happens underneath an open card.
        .fullScreenCover(item: $showing, onDismiss: {
            if let player = justHidden { session.markRevealed(player) }
            justHidden = nil
        }) { player in
            CardView(name: player.name, card: session.round.card(for: player), accent: teamColor) {
                justHidden = player
                showing = nil
            }
        }
    }
}

/// A single player's private card. It slides up face down, then turns over.
struct CardView: View {
    let name: String
    let card: Card
    /// The player's team color.
    var accent: Color = Style.accent
    let onHide: () -> Void

    /// The app switcher snapshots whatever is on screen. Hide the card's
    /// contents whenever the app isn't active so the word can't leak there.
    /// This follows UIKit's app notifications rather than SwiftUI's
    /// `scenePhase`, so it doesn't depend on the scene phase reaching the
    /// full-screen cover the card is shown in.
    @State private var isAppActive = UIApplication.shared.applicationState == .active
    @State private var faceUp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Style.gap) {
            Text(name)
                .font(Style.headline)
                .padding(.top, Style.screenMargin)

            Spacer()

            FlipCard(angle: faceUp ? 180 : 0, reduceMotion: reduceMotion) {
                front
                    .cardBox(accent: accent)
            } back: {
                // Blank, and the same size as the front.
                front
                    .hidden()
                    .cardBox(accent: accent)
            }

            Spacer()

            Text("Hide it, then pass the phone on.")
                .font(Style.caption)
                .foregroundStyle(Style.muted)
                .multilineTextAlignment(.center)
            Button("Hide", action: onHide)
                .buttonStyle(.primaryBox)
                // A name can't be reopened after Hide, so Hide only takes taps
                // once the card has started turning over. A quick extra tap on
                // the name (or on Hide) can't close the card unseen.
                .disabled(!faceUp)
                .padding(.bottom, Style.gap)
        }
        .screen()
        // Fixed height, and shown in its own full-screen cover, so it applies
        // the text-size cap itself: Hide must stay on screen at any text size.
        .cappedTextSize()
        .interactiveDismissDisabled()
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + Style.flipDelay) {
                withAnimation(reduceMotion ? Style.fade : Style.flip) { faceUp = true }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            isAppActive = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            isAppActive = true
        }
    }

    private var front: some View {
        VStack(spacing: Style.gap) {
            if !isAppActive {
                Text("Hidden")
                    .font(Style.body)
                    .foregroundStyle(Style.muted)
            } else {
                switch card {
                case let .word(word):
                    Text("Your word is")
                        .font(Style.cardLabel)
                        .foregroundStyle(accent)
                    Text(WordDisplay.format(word))
                        .font(Style.cardWord)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .lineLimit(2)
                case let .echo(themeName):
                    Text("You are the Echo")
                        .font(Style.cardWord)
                        .foregroundStyle(accent)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                    Text(themeName.map { "Theme: \($0)" } ?? "No theme")
                        .font(Style.body)
                }
            }
        }
        .padding(.vertical, Style.screenMargin)
        .accessibilityElement(children: .combine)
    }
}

/// Shows `back` at 0 degrees and `front` at 180, turning around the vertical
/// axis in between. With Reduce Motion it crossfades instead of turning.
private struct FlipCard<Front: View, Back: View>: View, Animatable {
    var angle: Double
    let reduceMotion: Bool
    let front: Front
    let back: Back

    init(angle: Double, reduceMotion: Bool, @ViewBuilder front: () -> Front, @ViewBuilder back: () -> Back) {
        self.angle = angle
        self.reduceMotion = reduceMotion
        self.front = front()
        self.back = back()
    }

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let showsFront = angle >= 90
        // Both faces are always laid out so the card keeps the front's size
        // while it turns.
        ZStack {
            back
                .opacity(reduceMotion ? 1 - angle / 180 : (showsFront ? 0 : 1))
                .accessibilityHidden(true)
            front
                .rotation3DEffect(.degrees(reduceMotion ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                .opacity(reduceMotion ? angle / 180 : (showsFront ? 1 : 0))
                .accessibilityHidden(!showsFront)
        }
        .rotation3DEffect(.degrees(reduceMotion ? 0 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
    }
}

// MARK: - Hinting

struct HintView: View {
    @ObservedObject var session: GameSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    /// The phone gets passed around mid-game, so a quick double tap on
    /// Next hint is easy and would silently skip a hinter. Taps closer
    /// together than this are ignored.
    private static let nextHintCooldown: TimeInterval = 0.6
    @State private var lastNextHintTap = Date.distantPast
    /// Each new hinter slides in from the trailing edge.
    @State private var forward = PushDirection()

    private func nextHint() {
        let now = Date()
        guard now.timeIntervalSince(lastNextHintTap) >= Self.nextHintCooldown else { return }
        lastNextHintTap = now
        session.nextHint()
        // Next hint stays focused while the name above it changes in place.
        VoiceOver.announce(Self.spoken(session.currentHint))
    }

    private static func heading(_ turn: HintTurn) -> String {
        turn.number == 0 ? "First hint" : "Hint \(turn.number + 1)"
    }

    private static func spoken(_ turn: HintTurn) -> String {
        "\(heading(turn)): \(turn.player.name), \(turn.team.name)"
    }

    @State private var showingRules = false

    private static let cue = (
        title: "Say a clue.",
        detail: "Let the Echos guess before you move on."
    )

    var body: some View {
        let turn = session.currentHint
        let _ = forward.update(to: turn.number, layoutDirection: layoutDirection) { _, _ in false }

        GeometryReader { proxy in
            VStack(spacing: 0) {
                hintContent(turn, cardHeight: min(254, proxy.size.height * 0.36))

                VStack(spacing: 10) {
                    Button("Next hint", action: nextHint)
                        .buttonStyle(AfterHoursButton())
                        .accessibilityHint("Neither Echo got it.")
                        .accessibilityIdentifier("hint-next")
                    Button("Echo got it") { session.exitRound() }
                        .buttonStyle(AfterHoursButton(primary: false))
                        .accessibilityHint("Choose which Echo said the word.")
                        .accessibilityIdentifier("hint-echo-got-it")
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Style.tightGap)
                .padding(.bottom, Style.gap)
            }
        }
        .font(.body)
        .foregroundStyle(AfterHours.text)
        .animation(reduceMotion ? Style.fade : Style.push, value: turn.number)
        .sheet(isPresented: $showingRules) { RulesView() }
    }

    private func hintContent(_ turn: HintTurn, cardHeight: CGFloat) -> some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: Style.gap)

                    ZStack {
                        hinter(turn)
                            .id(turn.number)
                            .transition(Style.screenTransition(forward, reduceMotion: reduceMotion))
                    }
                    .frame(maxWidth: .infinity, minHeight: cardHeight)
                    .background {
                        LinearGradient(colors: [AfterHours.card, AfterHours.cardLight], startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(alignment: .bottomTrailing) {
                                ZStack {
                                    ForEach([164, 204, 244], id: \.self) { diameter in
                                        Circle()
                                            .stroke(AfterHours.cool.opacity(0.25), lineWidth: 1)
                                            .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                                    }
                                }
                                .offset(x: 112, y: 114)
                                .accessibilityHidden(true)
                                .allowsHitTesting(false)
                            }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(AfterHours.cool.opacity(0.38))
                            .allowsHitTesting(false)
                    }

                    reminder
                        .padding(.top, 20)

                    Spacer(minLength: Style.gap)

                    Button { showingRules = true } label: {
                        Text("How to play")
                            .underline()
                            .font(.subheadline)
                            .foregroundStyle(AfterHours.cool)
                            .frame(minWidth: Style.minTouchTarget, minHeight: Style.minTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("hint-rules")
                }
                .frame(minHeight: proxy.size.height)
            }
        }
    }

    private func hinter(_ turn: HintTurn) -> some View {
        let accent = turn.team.index == 0 ? AfterHours.cool : AfterHours.warm
        return VStack(spacing: 12) {
            Text(Self.heading(turn).uppercased())
                .font(.footnote.bold())
                .tracking(1.8)
                .foregroundStyle(AfterHours.text.opacity(0.9))
            Text(turn.player.name)
                .font(Style.font(turn.player.name.count > 10 ? 44 : 76, weight: .bold, relativeTo: .largeTitle))
                .fixedSize(horizontal: false, vertical: true)
            Text(turn.team.name)
                .font(.subheadline.bold())
                .foregroundStyle(accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(accent.opacity(0.12), in: Capsule())
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Self.spoken(turn))
        .accessibilityIdentifier("hint-current")
    }

    private var reminder: some View {
        VStack(alignment: .leading, spacing: Style.tightGap) {
            Text(Self.cue.title).font(.subheadline.bold())
            Text(Self.cue.detail)
                .font(.subheadline)
                .foregroundStyle(AfterHours.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .background(AfterHours.panel, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(AfterHours.line)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Winner

struct WinnerView: View {
    @ObservedObject var session: GameSession

    var body: some View {
        VStack(spacing: Style.gap) {
            Spacer()
            Text("Which Echo got it?")
                .font(Style.title)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("winner-heading")
            Spacer()

            // The Echos' names are the choices; the team color and name just
            // orient the phone holder. Choosing one is final (see
            // GameSession.recordWinner); Back to hints changes nothing.
            ForEach(session.teams) { team in
                let echo = session.round.echo(of: team)
                Button {
                    session.recordWinner(echo)
                } label: {
                    VStack(spacing: 2) {
                        Text(echo.name)
                        Text("\(team.name) Echo")
                            .font(Style.caption)
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.teamBox(team.index))
                .accessibilityLabel("\(echo.name), \(team.name) Echo")
                .accessibilityIdentifier("winner-echo-\(team.index)")
            }
            Button("Back to hints") { session.resumeHinting() }
                .buttonStyle(.textLink)
                .accessibilityIdentifier("winner-back")
                .padding(.bottom, Style.gap)
        }
    }
}

// MARK: - Results

struct ResultsView: View {
    @ObservedObject var session: GameSession
    /// The Echo who said the word.
    let echo: Player
    let onPlayAgain: () -> Void
    let onHome: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The winner's point is added on screen once the screen has slid in.
    @State private var pointAdded = false
    @State private var bumping = false

    /// The named Echo's team, the one that scored.
    private var winner: Int? { session.round.echoTeamIndex(of: echo) }

    var body: some View {
        GeometryReader { viewport in
            ScrollView {
                resultsContent.frame(minHeight: viewport.size.height)
            }
        }
        .onAppear(perform: addPoint)
    }

    private var resultsContent: some View {
        VStack(spacing: Style.gap) {
            Spacer()

            VStack(spacing: Style.tightGap) {
                Text("The word was")
                    .font(Style.body)
                Text(WordDisplay.format(session.round.word))
                    .font(Style.display)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.5)
                    .lineLimit(2)
                Text("\(echo.name) got it")
                    .font(Style.headline)
                    .foregroundStyle(winner.map(Style.team) ?? Style.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            // Reads "The word was, <Word>, <Echo> got it".
            .accessibilityIdentifier("results-summary")
            .layoutPriority(1)

            Spacer()

            HStack(spacing: Style.gap) {
                ForEach(session.teams) { team in
                    VStack(spacing: Style.hairGap) {
                        Text(team.name)
                            .font(Style.headline)
                            .foregroundStyle(Style.team(team.index))
                        score(for: team.index)
                        Text(team.players.map(\.name).joined(separator: ", "))
                            .font(Style.caption)
                            .foregroundStyle(Style.muted)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .box()
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("results-score-\(team.index)")
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button("Play again", action: onPlayAgain)
                .buttonStyle(.primaryBox)
                .accessibilityIdentifier("results-play-again")
            Button("Home", action: onHome)
                .buttonStyle(.secondaryBox)
                .accessibilityIdentifier("results-home")
                .padding(.bottom, Style.gap)
        }
    }

    private func score(for index: Int) -> some View {
        let isWinner = index == winner
        let shown = session.scores[index] - (isWinner && !pointAdded ? 1 : 0)
        return Text("\(shown)")
            .font(Style.title)
            .monospacedDigit()
            .numericTransition()
            .scaleEffect(isWinner && bumping ? Style.scoreBumpScale : 1)
            // VoiceOver always hears the real score.
            .accessibilityLabel("\(session.scores[index])")
    }

    private func addPoint() {
        guard winner != nil, !pointAdded else { return }
        if reduceMotion {
            pointAdded = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Style.transitionDuration) {
            withAnimation(Style.scoreBump) {
                pointAdded = true
                bumping = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Style.transitionDuration / 2) {
                withAnimation(Style.scoreBump) { bumping = false }
            }
        }
    }
}

private extension View {
    /// Digits roll to the new value on iOS 17 and later.
    @ViewBuilder func numericTransition() -> some View {
        if #available(iOS 17, *) {
            contentTransition(.numericText())
        } else {
            self
        }
    }
}
