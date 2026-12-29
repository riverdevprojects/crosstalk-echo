import SwiftUI

@main
struct CrosstalkApp: App {
    @StateObject private var app: AppModel
    @StateObject private var themes: ThemeStore
    @StateObject private var templates: PartyTemplateStore
    @StateObject private var stats: StatsStore
    private let context: LaunchContext

    init() {
        let context = LaunchContext.current
        let defaults = context.makeDefaults()
        let stats = StatsStore(defaults: defaults)
        self.context = context
        _stats = StateObject(wrappedValue: stats)
        _themes = StateObject(wrappedValue: ThemeStore(defaults: defaults))
        _templates = StateObject(wrappedValue: PartyTemplateStore(defaults: defaults))
        _app = StateObject(wrappedValue: AppModel(stats: stats, seed: context.seed))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(themes)
                .environmentObject(templates)
                .environmentObject(stats)
                .environment(\.staticPointers, context.staticPointers)
        }
    }
}

private struct StaticPointersKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True in UI-test launches: pointers stay still so the app can go idle.
    var staticPointers: Bool {
        get { self[StaticPointersKey.self] }
        set { self[StaticPointersKey.self] = newValue }
    }
}

/// Which top-level screen is showing. The game itself is one screen whose
/// content follows `GameSession.phase`.
final class AppModel: ObservableObject {
    enum Screen: Equatable {
        case home, themes, setup, settings, stats, game
    }

    @Published var screen: Screen = .home
    @Published private(set) var session: GameSession?
    /// Names on the setup screen. Kept while the app is open, so going back
    /// to Home and starting again doesn't mean retyping everyone.
    @Published var draftPlayers: [Player] = []

    private let stats: StatsStore
    private let seed: UInt64?
    private var gamesStarted: UInt64 = 0

    /// `stats` has no default on purpose: callers choose the store, so test
    /// and screenshot fixtures can't write real stats. A `seed` makes every
    /// game's teams, Echos and words repeatable (UI tests only).
    init(stats: StatsStore, seed: UInt64? = nil) {
        self.stats = stats
        self.seed = seed
    }

    /// Starts a game from the setup screen. Anywhere else it does nothing, so a
    /// second tap (or a saved party tapped while the first game is starting)
    /// can never replace a game that is already running.
    func startGame(names: [String], theme: WordTheme) {
        guard screen == .setup else { return }
        let players = GameEngine.cleanNames(names).map { Player(name: $0) }
        guard GameEngine.canStart(playerCount: players.count) else { return }
        let rng: any RandomNumberGenerator
        if let seed {
            rng = SplitMix64Generator(seed: seed &+ gamesStarted)
        } else {
            rng = SystemRandomNumberGenerator()
        }
        gamesStarted += 1
        session = GameSession(players: players, theme: theme, rng: rng, stats: stats)
        screen = .game
    }

    /// Saves the setup names as a party. On success the names are cleared
    /// (saved parties and stats are untouched) and the saved party is returned.
    /// When nothing could be saved the names stay exactly as they were.
    @discardableResult
    func saveDraftAsParty(name: String, into templates: PartyTemplateStore) -> PartyTemplate? {
        guard let saved = templates.save(name: name, playerNames: draftPlayers.map(\.name)) else { return nil }
        draftPlayers = []
        return saved
    }

    /// Puts a saved party's names in the player list and, when they already
    /// fit the player rules, starts the game with `theme` right away.
    /// Returns true if a game started.
    @discardableResult
    func loadParty(_ template: PartyTemplate, theme: WordTheme) -> Bool {
        guard screen == .setup else { return false }
        let load = PartyLoad(template)
        draftPlayers = load.names.map { Player(name: $0) }
        guard load.startsImmediately else { return false }
        startGame(names: load.names, theme: theme)
        return session != nil && screen == .game
    }

    /// Leaves the game. A round that was not finished with a named Echo was
    /// never saved, so nothing is lost or counted here.
    func goHome() {
        screen = .home
        session = nil
    }
}

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var direction = PushDirection()

    /// Position in the flow: Home, then Change Theme, Players or Settings, then
    /// Stats or the game.
    private static func depth(_ screen: AppModel.Screen) -> Int {
        switch screen {
        case .home: return 0
        case .themes, .setup, .settings: return 1
        case .stats, .game: return 2
        }
    }

    var body: some View {
        let _ = direction.update(to: app.screen, layoutDirection: layoutDirection) {
            Self.depth($1) < Self.depth($0)
        }

        ZStack {
            Group {
                switch app.screen {
                case .home:
                    HomeView()
                case .themes:
                    ThemePickerView()
                case .setup:
                    SetupView()
                case .settings:
                    SettingsView()
                case .stats:
                    StatsView()
                case .game:
                    if let session = app.session {
                        GameView(session: session)
                    }
                }
            }
            .transition(Style.screenTransition(direction, reduceMotion: reduceMotion))
        }
        .settlesAfterChange(of: app.screen)
        .animation(reduceMotion ? Style.fade : Style.push, value: app.screen)
        // Text still scales with the user's setting, up to the largest
        // standard size. The accessibility sizes beyond that would push the
        // Next hint / Echo got it buttons off the fixed-height game screens.
        .cappedTextSize()
        // The Settings choice, not the phone's. Covers sheets and alerts too.
        .preferredColorScheme(themes.usesDarkMode ? .dark : .light)
    }
}
