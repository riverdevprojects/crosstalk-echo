import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeStore
    @Environment(\.staticPointers) private var staticPointers
    @State private var showingPractice = false

    var body: some View {
        VStack(spacing: Style.gap) {
            Spacer()

            Text("Crosstalk")
                .font(Style.display)
            Text("Theme: \(themes.selected.name)")
                .font(Style.caption)
                .foregroundStyle(Style.muted)

            Spacer()

            Button("Start Game") { app.screen = .setup }
                .buttonStyle(.primaryBox)
                .accessibilityIdentifier("home-start")
            Button("Change Theme") { app.screen = .themes }
                .buttonStyle(.secondaryBox)
                .accessibilityIdentifier("home-theme")

            HStack(spacing: Style.screenMargin) {
                Button("How to play") { showingPractice = true }
                    .buttonStyle(.outlineLink)
                    .accessibilityIdentifier("home-how-to-play")
                Button("Settings") { app.screen = .settings }
                    .buttonStyle(.outlineLink)
                    .accessibilityIdentifier("home-settings")
            }
            .padding(.bottom, Style.gap)
        }
        .screen()
        .fullScreenCover(isPresented: $showingPractice) {
            // UI-test launches keep the pointing hand still, like Setup's arrow,
            // so the app can go idle. Normal launches are unaffected.
            PracticeTutorialView(staticPointer: staticPointers)
        }
    }
}

/// The game, rules and practice palette: navy in dark mode, pale blue-grey in
/// light mode.
enum AfterHours {
    static let ink = Style.dynamic(light: 0xF6F7FC, dark: 0x111729)
    static let text = Style.dynamic(light: 0x111729, dark: 0xF3F4FD)
    static let cool = Style.dynamic(light: 0x34489C, dark: 0xB5C4FA)
    static let warm = Style.dynamic(light: 0x944608, dark: 0xFFC891)
    static let muted = Style.dynamic(light: 0x47506B, dark: 0xC1CBE2)
    static let panel = Style.dynamic(light: 0xE9ECF7, dark: 0x1C263F)
    static let card = Style.dynamic(light: 0xEEF1FB, dark: 0x192746)
    static let cardLight = Style.dynamic(light: 0xE0E6F8, dark: 0x304579)
    static let line = cool.opacity(0.28)
}

struct AfterHoursHeader: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let actionTitle: String
    /// Draws a small back arrow before the action's title.
    var showsBackArrow = false
    /// Puts the action before the title (the in-game Exit) instead of at the
    /// trailing edge (the rules' Close).
    var actionLeading = false
    var actionIdentifier = ""
    let action: () -> Void

    var body: some View {
        HStack(spacing: Style.gap) {
            if actionLeading { actionButton }
            Text("Crosstalk")
                .font(Style.font(24, weight: .bold, relativeTo: .title2))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("after-hours-title")
            Spacer(minLength: 0)
            if !actionLeading { actionButton }
        }
        .foregroundStyle(AfterHours.text)
        .padding(.vertical, Style.tightGap)
    }

    private var actionButton: some View {
        Button(action: action) {
            if textSize.isAccessibilitySize {
                Image(systemName: showsBackArrow ? "chevron.backward" : "xmark")
                    .font(.system(size: 19, weight: .semibold))
                    .frame(width: Style.minTouchTarget, height: Style.minTouchTarget)
                    .overlay(Capsule().strokeBorder(AfterHours.line))
                    .contentShape(Capsule())
            } else {
                HStack(spacing: Style.hairGap) {
                    if showsBackArrow {
                        Image(systemName: "chevron.backward")
                            .font(Style.backIcon)
                            .accessibilityHidden(true)
                    }
                    Text(actionTitle).lineLimit(1)
                }
                .font(.subheadline)
                .fixedSize()
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minWidth: Style.minTouchTarget, minHeight: Style.minTouchTarget)
                .overlay(Capsule().strokeBorder(AfterHours.line))
                .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(actionTitle)
        .accessibilityIdentifier(actionIdentifier)
        .layoutPriority(1)
    }
}

struct AfterHoursButton: ButtonStyle {
    var primary = true

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 36)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52)
            .overlay(alignment: .trailing) {
                if primary {
                    Image(systemName: "chevron.forward")
                        .font(.subheadline.bold())
                        .padding(.trailing, 16)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(primary ? AfterHours.ink : AfterHours.text)
            .background(primary ? AfterHours.cool : AfterHours.panel, in: shape)
            .overlay(shape.strokeBorder(primary ? Color.clear : AfterHours.line))
            .contentShape(shape)
            .opacity(configuration.isPressed ? Style.pressedOpacity : 1)
    }
}

struct RulesView: View {
    @Environment(\.dismiss) private var dismiss

    private struct Rule {
        let title: String
        let text: String
        init(_ title: String, _ text: String) { self.title = title; self.text = text }
    }

    private let rules = [
        Rule("Check your card.", "The app splits \(GameRules.minPlayers)+ players into two teams. Both get the same word. One random player on each team is the Echo and doesn’t see it. Hide your card and pass the phone."),
        Rule("Take turns giving clues.", "Team 1 starts. Teams alternate, and everyone except the Echos takes turns giving one spoken clue. Don’t get too close to the word. The table decides."),
        Rule("Let the Echos guess.", "The Echo on the team that didn’t give the clue goes first, then the other Echo. Each gets \(GameRules.guessesPerEcho) guesses per hint."),
        Rule("Keep going or score it.", "Tap Next hint if neither Echo gets it. There is no hint limit. The first Echo to say the word wins. Tap Echo got it and choose which Echo said it.")
    ]

    var body: some View {
        VStack(spacing: Style.gap) {
            AfterHoursHeader(actionTitle: "Close", actionIdentifier: "rules-close") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("LEARN ONCE, THEN PLAY")
                            .font(.footnote.bold())
                            .tracking(1.5)
                            .foregroundStyle(AfterHours.cool)
                        Text("How to play")
                            .font(Style.font(40, weight: .bold, relativeTo: .largeTitle))
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(rules.indices, id: \.self) { index in
                        let rule = rules[index]
                        HStack(alignment: .firstTextBaseline, spacing: 13) {
                            Text("0\(index + 1)")
                                .font(.footnote.bold().monospacedDigit())
                                .foregroundStyle(AfterHours.cool)
                            VStack(alignment: .leading, spacing: Style.hairGap) {
                                Text(rule.title).font(.headline)
                                Text(rule.text)
                                    .font(.subheadline)
                                    .foregroundStyle(AfterHours.text.opacity(0.9))
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Style.padding)
                .padding(.vertical, Style.tightGap)
                .background {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(LinearGradient(colors: [AfterHours.cardLight, AfterHours.card, AfterHours.panel], startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(AfterHours.cool.opacity(0.38))
                        .allowsHitTesting(false)
                }
            }
            Button("Got it") { dismiss() }
                .buttonStyle(AfterHoursButton())
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, Style.gap)
                .accessibilityIdentifier("rules-done")
        }
        .padding(.horizontal, Style.screenMargin)
        .foregroundStyle(AfterHours.text)
        .background(AfterHours.ink.ignoresSafeArea())
    }
}
