import SwiftUI
import XCTest
@testable import Crosstalk

/// Renders each screen to a PNG so layouts can be eyeballed without a device.
/// Only runs when SNAPSHOT_DIR is set (CI sets TEST_RUNNER_SNAPSHOT_DIR);
/// it never fails on looks, it just writes images.
@MainActor
final class ScreenSnapshotTests: XCTestCase {
    private var outputDir: URL!

    override func setUpWithError() throws {
        guard let dir = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], !dir.isEmpty else {
            throw XCTSkip("SNAPSHOT_DIR not set")
        }
        outputDir = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
    }

    /// Longest on-appear animation: the card's flip delay plus its spring.
    private static let settleTime: TimeInterval = 1.4

    private let sizes: [(String, CGSize)] = [
        ("iPhone8", CGSize(width: 375, height: 667)),
        ("iPhone16", CGSize(width: 393, height: 852)),
    ]

    private func session(players n: Int = 5) -> GameSession {
        let theme = ThemeStore.loadBundledThemes(bundle: Bundle(for: GameSession.self)).first { $0.id == "pirate" }!
        let names = ["Alex", "Bea", "Cam", "Dana", "Eli", "Fern", "Gus"].prefix(n)
        return GameSession(players: names.map { Player(name: $0) }, theme: theme, rng: SeededRNG(seed: 42))
    }

    /// Saved parties for the fixtures, in a throwaway defaults suite.
    private static func sampleTemplates() -> (store: PartyTemplateStore, friday: PartyTemplate) {
        let store = PartyTemplateStore(defaults: UserDefaults(suiteName: "snap-\(UUID())")!)
        let friday = store.save(name: "Friday crew", playerNames: ["Alex", "Bea", "Cam", "Dana", "Eli", "Fern"])!
        return (store, friday)
    }

    /// Stats shown by the Stats screenshots: a few finished rounds, recorded
    /// into a throwaway defaults suite (never the real one).
    private func sampleStats(_ stats: StatsStore) {
        stats.record(CompletedRound(echoName: "Bea", clueGiverNames: ["Alex"]))
        stats.record(CompletedRound(echoName: "Dana", clueGiverNames: ["Alex", "Cam", "Alex"]))
        stats.record(CompletedRound(echoName: "Bea", clueGiverNames: ["Cam", "Eli"]))
        stats.record(CompletedRound(echoName: "Fern", clueGiverNames: ["Eli", "Alex", "Cam", "Eli"]))
    }

    private func render<V: View>(
        _ name: String,
        dark: Bool = false,
        textSize: DynamicTypeSize = .large,
        phoneSizes: [(String, CGSize)]? = nil,
        withSampleStats: Bool = false,
        templates preset: PartyTemplateStore? = nil,
        draftNames: [String] = ["Alex", "Bea", "Cam"],
        statsStore: StatsStore? = nil,
        screen: AppModel.Screen = .home,
        scrollToBottom: Bool = false,
        @ViewBuilder _ view: () -> V
    ) throws {
        // Every fixture gets its own isolated stats: nothing here can touch
        // the real ones.
        let stats = statsStore ?? StatsStore(defaults: UserDefaults(suiteName: "snap-\(UUID())")!)
        if withSampleStats { sampleStats(stats) }
        let app = AppModel(stats: stats)
        app.draftPlayers = draftNames.map { Player(name: $0) }
        // Only RootView reads this; it picks the screen RootView shows.
        app.screen = screen
        let themes = ThemeStore(defaults: UserDefaults(suiteName: "snap-\(UUID())")!)
        let templates = preset ?? Self.sampleTemplates().store

        for (device, size) in phoneSizes ?? sizes {
            let content = view()
                .environmentObject(app)
                .environmentObject(themes)
                .environmentObject(templates)
                .environmentObject(stats)
                .environment(\.staticPointers, true)
                .environment(\.dynamicTypeSize, textSize)
            let image = try snapshot(content, size: size, dark: dark, scrollToBottom: scrollToBottom)
            let data = try XCTUnwrap(image.pngData())
            let suffix = (dark ? "-dark" : "") + (textSize == .large ? "" : "-\(textSize)")
            try data.write(to: outputDir.appendingPathComponent("\(name)-\(device)\(suffix).png"))
        }
    }

    /// Hosts the view in a real window and draws the window's hierarchy, so
    /// ScrollView, TextField and other UIKit-backed views render as they do
    /// in the app (ImageRenderer leaves those blank).
    private func snapshot<V: View>(_ view: V, size: CGSize, dark: Bool, scrollToBottom: Bool) throws -> UIImage {
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "No window scene in the test host"
        )
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }

        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        // Let SwiftUI finish its first layout and any on-appear animations
        // (the card turning over, the winning score ticking up).
        RunLoop.main.run(until: Date().addingTimeInterval(Self.settleTime))

        if scrollToBottom {
            let scroll = try XCTUnwrap(verticalOverflow(in: host.view), "Expected usable vertical scrolling at \(size)")
            let bottom = scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom
            let top = -scroll.adjustedContentInset.top
            XCTAssertGreaterThan(bottom - top, 24, "The fixture has real content below the fold")
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: bottom), animated: false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            XCTAssertEqual(scroll.contentOffset.y, bottom, accuracy: 2, "The bottom stays reachable")
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func verticalOverflow(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView,
           scroll.isScrollEnabled, scroll.bounds.height > 80,
           scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom > scroll.bounds.height + 24 {
            return scroll
        }
        for child in view.subviews {
            if let scroll = verticalOverflow(in: child) { return scroll }
        }
        return nil
    }

    func testRenderScreens() throws {
        try render("01-home") { HomeView() }
        try render("01-home", dark: true) { HomeView() }
        try render("02-themes") { ThemePickerView() }
        try render("02-themes", dark: true) { ThemePickerView() }
        try render("03-setup") { SetupView() }
        // Just after Save party: names cleared, the arrow over the new party
        // (shown still, as it is with Reduce Motion).
        let justSaved = Self.sampleTemplates()
        try render("03b-setup-saved-party-arrow", templates: justSaved.store, draftNames: []) {
            SetupView(pointedPartyID: justSaved.friday.id)
        }
        try render("04-rules") { RulesView() }
        try render("04b-settings") { SettingsView() }
        try render("04c-stats-empty") { StatsView() }
        try render("04d-stats", withSampleStats: true) { StatsView() }
        try render("04d-stats", dark: true, withSampleStats: true) { StatsView() }

        let s = session()
        try render("05-reveal-team1") { GameView(session: s) }

        let word = s.round.card(for: s.teams[0].players.first { !s.round.isEcho($0) }!)
        try render("06-card-word") { CardView(name: "Bea", card: word, accent: Style.team1) {} }
        try render("07-card-echo") { CardView(name: "Alex", card: .echo(themeName: "Pirate"), accent: Style.team1) {} }
        try render("08-card-echo-none") { CardView(name: "Alex", card: .echo(themeName: nil), accent: Style.team2) {} }
        try render("06-card-word", dark: true) { CardView(name: "Bea", card: word, accent: Style.team1) {} }

        s.markRevealed(s.teams[0].players[0])
        try render("09-reveal-partial") { GameView(session: s) }
        for p in s.teams.flatMap(\.players) { s.markRevealed(p) }
        try render("10-first-hint") { GameView(session: s) }
        s.nextHint()
        try render("11-hint-2") { GameView(session: s) }
        try render("11-hint-2", dark: true) { GameView(session: s) }
        // Past hint 10 nothing changes: the same screen, still alternating.
        for _ in 0..<10 { s.nextHint() }
        try render("11b-hint-12") { GameView(session: s) }
        s.exitRound()
        try render("12-which-echo-got-it") { GameView(session: s) }
        try render("12-which-echo-got-it", dark: true) { GameView(session: s) }
        s.recordWinner(s.round.echoes[0])
        try render("13-results") { GameView(session: s) }
        try render("13-results", dark: true) { GameView(session: s) }
    }

    func testRenderPracticeTutorial() throws {
        let model = PracticeTutorialModel()
        let phones = [sizes[0], ("iPhone17ProMax", CGSize(width: 440, height: 956))]

        func capture(_ name: String, at step: PracticeTutorialModel.Step) throws {
            XCTAssertEqual(model.step, step)
            try render("practice-\(name)", textSize: .xxxLarge, phoneSizes: phones) {
                PracticeTutorialView(model: model, staticPointer: true)
            }
        }

        try capture("01-intro", at: .intro)
        model.advance(expected: .intro)
        try capture("02-reveal", at: .reveal(0))
        for index in 0..<model.samples.count {
            model.advance(expected: .reveal(index))
            if index == 0 { try capture("03-word", at: .card(index)) }
            if index == 1 { try capture("04-echo", at: .card(index)) }
            model.advance(expected: .card(index))
        }
        try capture("05-first-hint", at: .firstHint)
        model.advance(expected: .firstHint)
        try capture("06-second-hint", at: .secondHint)
        model.advance(expected: .secondHint)
        try capture("07-selection", at: .winner)
        model.advance(expected: .winner, echo: model.guessingEcho)
        try capture("08-result", at: .results)
    }

    /// Worst case for the screens that don't scroll: 20 players with
    /// 20-character names, at the largest text size the app allows.
    func testRenderStressScreens() throws {
        let big = DynamicTypeSize.xxxLarge
        let names = (1...GameRules.maxPlayers).map { i in
            let suffix = " \(i)"
            return String("Maximilian Featherstonehaugh".prefix(GameRules.maxNameLength - suffix.count)) + suffix
        }
        let theme = ThemeStore.loadBundledThemes(bundle: Bundle(for: GameSession.self)).first { $0.id == "pirate" }!
        let s = GameSession(players: names.map { Player(name: $0) }, theme: theme, rng: SeededRNG(seed: 7))

        try render("20-stress-home", textSize: big) { HomeView() }
        try render("21-stress-reveal", textSize: big) { GameView(session: s) }
        try render("22-stress-card-echo", textSize: big) { CardView(name: names[0], card: .echo(themeName: "Movies & TV"), accent: Style.team2) {} }
        try render("23-stress-card-word", textSize: big) { CardView(name: names[0], card: .word("tug of war"), accent: Style.team1) {} }
        for p in s.teams.flatMap(\.players) { s.markRevealed(p) }
        try render("24-stress-hint", textSize: big) { GameView(session: s) }
        for _ in 0..<11 { s.nextHint() }
        try render("24b-stress-hint-12", textSize: big) { GameView(session: s) }
        s.exitRound()
        try render("25-stress-which-echo-got-it", textSize: big) { GameView(session: s) }
        s.recordWinner(s.round.echoes[1])
        try render("26-stress-results", textSize: big) { GameView(session: s) }

        // Stats with the longest names.
        let longStats = StatsStore(defaults: UserDefaults(suiteName: "snap-\(UUID())")!)
        longStats.record(CompletedRound(echoName: names[0], clueGiverNames: [names[1], names[2], names[1]]))
        longStats.record(CompletedRound(echoName: names[3], clueGiverNames: [names[2]]))
        try render("27-stress-stats", textSize: big, statsStore: longStats) { StatsView() }
    }

    /// Large text on the smallest screen the app runs on, plus the screens the
    /// stress test above leaves out. "iPhone8Zoomed" is an iPhone 8 or SE with
    /// Display Zoom: 320 x 568 points.
    ///
    /// The root and the card cap text at `Style.largestTextSize`, so the
    /// "past-cap" images (rendered at accessibility5) should look exactly like
    /// their capped twins. The rules and practice are not capped: they scroll,
    /// and practice has its own one-column layout at the accessibility sizes.
    func testRenderAccessibilityScreens() throws {
        let big = Style.largestTextSize
        let huge = DynamicTypeSize.accessibility5
        let zoomed = ("iPhone8Zoomed", CGSize(width: 320, height: 568))
        let phones = sizes + [zoomed]
        let names = (1...GameRules.maxPlayers).map { i in
            let suffix = " \(i)"
            return String("Maximilian Featherstonehaugh".prefix(GameRules.maxNameLength - suffix.count)) + suffix
        }

        XCTAssertEqual(Set(names).count, GameRules.maxPlayers)

        // Lists that scroll under fixed controls (Back, Save party, Start Game).
        try render("a11y-01-setup-full", textSize: big, phoneSizes: phones, draftNames: names) { SetupView() }
        try render("a11y-01-setup-full", dark: true, textSize: big, phoneSizes: [zoomed], draftNames: names) { SetupView() }
        try render("a11y-02-themes", textSize: big, phoneSizes: phones) { ThemePickerView() }
        try render("a11y-03-settings", textSize: big, phoneSizes: phones) { SettingsView() }
        try render("a11y-04-stats", textSize: big, phoneSizes: [zoomed], withSampleStats: true) { StatsView() }

        // A whole round on the smallest screen, with the longest names.
        let theme = ThemeStore.loadBundledThemes(bundle: Bundle(for: GameSession.self)).first { $0.id == "pirate" }!
        let s = GameSession(players: names.map { Player(name: $0) }, theme: theme, rng: SeededRNG(seed: 7))
        let wordCard = CardView(name: names[0], card: .word("tug of war"), accent: Style.team1) {}
        try render("a11y-05-home", textSize: big, phoneSizes: [zoomed]) { HomeView() }
        try render("a11y-06-reveal", textSize: big, phoneSizes: [zoomed]) { GameView(session: s) }
        try render("a11y-07-card-echo", textSize: big, phoneSizes: [zoomed]) {
            CardView(name: names[0], card: .echo(themeName: "Movies & TV"), accent: Style.team2) {}
        }
        try render("a11y-08-card-word", textSize: big, phoneSizes: [zoomed]) { wordCard }
        for p in s.teams.flatMap(\.players) { s.markRevealed(p) }
        try render("a11y-09-hint", textSize: big, phoneSizes: [zoomed]) { GameView(session: s) }
        try render("a11y-09-hint", dark: true, textSize: big, phoneSizes: [zoomed]) { GameView(session: s) }
        s.exitRound()
        try render("a11y-10-which-echo-got-it", textSize: big, phoneSizes: [zoomed]) { GameView(session: s) }
        s.recordWinner(s.round.echoes[1])
        try render("a11y-11-results", textSize: big, phoneSizes: [zoomed]) { GameView(session: s) }
        try render("a11y-11b-results-bottom", textSize: big, phoneSizes: [zoomed], scrollToBottom: true) { GameView(session: s) }

        // Past the cap. Compare with a11y-08, a11y-05 and a11y-01 (iPhone8Zoomed).
        try render("a11y-12-card-word-past-cap", textSize: huge, phoneSizes: [zoomed]) { wordCard }
        try render("a11y-13-root-home-past-cap", textSize: huge, phoneSizes: [zoomed]) { RootView() }
        try render("a11y-14-root-setup-past-cap", textSize: huge, phoneSizes: [zoomed],
                   draftNames: names, screen: .setup) { RootView() }

        // Not capped: these scroll at the largest accessibility size.
        try render("a11y-15-rules", textSize: huge, phoneSizes: phones) { RulesView() }
        try render("a11y-15b-rules-bottom", textSize: huge, phoneSizes: [zoomed], scrollToBottom: true) { RulesView() }
        let model = PracticeTutorialModel()
        func practice(_ name: String) throws {
            try render("a11y-16-practice-\(name)", textSize: huge, phoneSizes: [sizes[0], zoomed]) {
                PracticeTutorialView(model: model, staticPointer: true)
            }
        }
        try practice("1-intro")
        try render("a11y-16b-practice-bottom", textSize: huge, phoneSizes: [zoomed], scrollToBottom: true) {
            PracticeTutorialView(model: model, staticPointer: true)
        }
        model.advance(expected: .intro)
        for index in 0..<model.samples.count {
            model.advance(expected: .reveal(index))
            if index == 0 { try practice("2-card") }
            model.advance(expected: .card(index))
        }
        model.advance(expected: .firstHint)
        model.advance(expected: .secondHint)
        XCTAssertEqual(model.step, .winner)
        try practice("3-which-echo")
        model.advance(expected: .winner, echo: model.guessingEcho)
        XCTAssertEqual(model.step, .results)
        try practice("4-result")
    }
}
