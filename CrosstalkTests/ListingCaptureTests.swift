import SwiftUI
import XCTest
@testable import Crosstalk

/// Puts real app screens full-screen in the running app so that
/// `tools/listing-capture.sh` can take genuine simulator screenshots
/// (`xcrun simctl io <udid> screenshot`) of them.
///
/// This test takes no pictures itself. It only runs when LISTING_CAPTURE_DIR is
/// set (the script passes TEST_RUNNER_LISTING_CAPTURE_DIR), so normal test runs
/// and the existing ScreenSnapshotTests are unaffected; here it is skipped.
///
/// Hand-off with the script, per screen `<name>`:
///   1. the test shows the screen and lets animations settle,
///   2. it writes `<dir>/ready/<name>`,
///   3. it waits for `<dir>/done/<name>`, which the script creates after the
///      screenshot has been written.
@MainActor
final class ListingCaptureTests: XCTestCase {
    private var captureDir: URL!
    private var suiteNames: [String] = []

    /// Longest on-appear animation (card flip delay plus spring), plus margin.
    private static let settleTime: TimeInterval = 2.0
    /// How long to wait for the script to take each screenshot.
    private static let handshakeTimeout: TimeInterval = 120

    override func setUpWithError() throws {
        guard let dir = ProcessInfo.processInfo.environment["LISTING_CAPTURE_DIR"], !dir.isEmpty else {
            throw XCTSkip("LISTING_CAPTURE_DIR not set")
        }
        captureDir = URL(fileURLWithPath: dir)
        for sub in ["ready", "done"] {
            try FileManager.default.createDirectory(
                at: captureDir.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
    }

    override func tearDown() {
        for name in suiteNames { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        suiteNames = []
        super.tearDown()
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "listing-\(UUID())"
        suiteNames.append(name)
        return UserDefaults(suiteName: name)!
    }

    private func pirateTheme() -> WordTheme {
        ThemeStore.loadBundledThemes(bundle: Bundle(for: GameSession.self)).first { $0.id == "pirate" }!
    }

    private func makeSession() -> GameSession {
        let names = ["Alex", "Bea", "Cam", "Dana", "Eli", "Fern"]
        return GameSession(players: names.map { Player(name: $0) }, theme: pirateTheme(), rng: SeededRNG(seed: 42))
    }

    /// Shows `view` as the root of the app's real window (full screen, real
    /// safe areas), waits for it to settle, then hands off to the script.
    private func show<V: View>(
        _ name: String, app: AppModel, themes: ThemeStore, templates: PartyTemplateStore,
        stats: StatsStore,
        @ViewBuilder _ view: () -> V
    ) throws {
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "No window scene in the test host")
        let window = try XCTUnwrap(
            scene.windows.first { $0.isKeyWindow } ?? scene.windows.first, "No window in the test host")

        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(
            rootView: view()
                .environmentObject(app)
                .environmentObject(themes)
                .environmentObject(templates)
                .environmentObject(stats))
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(Self.settleTime))

        let ready = captureDir.appendingPathComponent("ready/\(name)")
        let done = captureDir.appendingPathComponent("done/\(name)")
        try Data().write(to: ready)

        let deadline = Date().addingTimeInterval(Self.handshakeTimeout)
        while !FileManager.default.fileExists(atPath: done.path) {
            guard Date() < deadline else {
                XCTFail("Timed out waiting for the capture script to finish screen \(name)")
                throw CancellationError()
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
    }

    func testPresentListingScreens() throws {
        // Isolated stats: this fixture never reads or writes the real ones.
        let stats = StatsStore(defaults: isolatedDefaults())
        let app = AppModel(stats: stats)
        app.draftPlayers = ["Alex", "Bea", "Cam", "Dana", "Eli", "Fern"].map { Player(name: $0) }
        let themes = ThemeStore(defaults: isolatedDefaults())
        let templates = PartyTemplateStore(defaults: isolatedDefaults())
        templates.save(name: "Friday crew", playerNames: ["Alex", "Bea", "Cam", "Dana", "Eli", "Fern"])

        func present<V: View>(_ name: String, @ViewBuilder _ view: () -> V) throws {
            try show(name, app: app, themes: themes, templates: templates, stats: stats, view)
        }

        // Top-level screens through the app's own router (RootView / AppModel.screen).
        app.screen = .home
        try present("01-home") { RootView() }
        app.screen = .themes
        try present("02-themes") { RootView() }
        app.screen = .setup
        try present("03-setup") { RootView() }

        // Game phases through the real GameView.
        let s = makeSession()
        let firstTeam = s.teams[0]
        let nonEcho = firstTeam.players.first { !s.round.isEcho($0) }!
        let echo = firstTeam.players.first { s.round.isEcho($0) }!
        try present("04-reveal") { GameView(session: s) }
        try present("05-card-word") {
            CardView(name: nonEcho.name, card: s.round.card(for: nonEcho), accent: Style.team1) {}
        }
        try present("06-card-echo") {
            CardView(name: echo.name, card: s.round.card(for: echo), accent: Style.team1) {}
        }
        for p in s.teams.flatMap(\.players) { s.markRevealed(p) }
        s.nextHint()
        try present("07-hint") { GameView(session: s) }
        s.exitRound()
        // Screen names stay as they are: tools/listing-capture.sh lists them.
        // "08-who-said-it" is now the named "Which Echo got it?" picker.
        try present("08-who-said-it") { GameView(session: s) }
        s.recordWinner(s.round.echoes[0])
        try present("09-results") { GameView(session: s) }

        app.screen = .settings
        try present("10-settings") { RootView() }
        stats.record(CompletedRound(echoName: "Bea", clueGiverNames: ["Alex", "Cam", "Alex"]))
        stats.record(CompletedRound(echoName: "Cam", clueGiverNames: ["Eli"]))
        app.screen = .stats
        try present("11-stats") { RootView() }
    }
}
