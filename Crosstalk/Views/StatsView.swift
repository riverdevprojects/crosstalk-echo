import SwiftUI

/// Home > Settings: Stats and the dark mode switch.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeStore

    var body: some View {
        VStack(spacing: 0) {
            ScreenTitleBar(title: "Settings") { app.screen = .home }
                .padding(.bottom, Style.gap)

            ScrollView {
                VStack(spacing: Style.gap) {
                    Button { app.screen = .stats } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: Style.hairGap) {
                                Text("Stats").font(Style.headline)
                                Text("Best Echo and hint success")
                                    .font(Style.caption)
                                    .foregroundStyle(Style.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.forward")
                                .font(Style.icon)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .box()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.row)
                    .accessibilityIdentifier("settings-stats")

                    Text("Stats are kept on this phone only.")
                        .font(Style.caption)
                        .foregroundStyle(Style.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Style.hairGap)

                    Toggle(isOn: $themes.usesDarkMode) {
                        Text("Dark mode").font(Style.headline)
                    }
                    .box()
                    .padding(.top, Style.gap)
                    .accessibilityIdentifier("settings-dark-mode")
                }
                .padding(.bottom, Style.screenMargin)
            }
        }
        .screen()
    }
}

/// Local, aggregate stats: who is the best Echo and whose hints land.
struct StatsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var stats: StatsStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let book = stats.book
        VStack(spacing: 0) {
            ScreenTitleBar(title: "Stats") { app.screen = .settings }
                .padding(.bottom, Style.gap)

            ScrollView {
                VStack(alignment: .leading, spacing: Style.gap) {
                    if book.isEmpty {
                        empty
                    } else {
                        section("Best Echo", caption: "Most successful guesses.")
                        ForEach(Array(book.bestEchos.enumerated()), id: \.element.key) { index, record in
                            echoRow(rank: index + 1, record)
                        }

                        section("Hint success", caption: "Clues that ended a round, out of clues given.")
                            .padding(.top, Style.gap)
                        ForEach(Array(book.hintLeaders.enumerated()), id: \.element.key) { index, record in
                            hintRow(rank: index + 1, record)
                        }

                        Text("\(book.roundsCompleted) \(book.roundsCompleted == 1 ? "round" : "rounds") counted. Practice and unfinished rounds are not.")
                            .font(Style.caption)
                            .foregroundStyle(Style.muted)
                            .padding(.top, Style.gap)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Style.screenMargin)
            }
        }
        .screen()
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Style.tightGap) {
            Text("No stats yet")
                .font(Style.headline)
            Text("Finish a round and name the Echo who got it. Practice and unfinished games are not counted.")
                .font(Style.caption)
                .foregroundStyle(Style.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .box(filled: false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("stats-empty")
    }

    private func section(_ title: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: Style.hairGap) {
            Text(title)
                .font(Style.headline)
                .accessibilityAddTraits(.isHeader)
            Text(caption)
                .font(Style.caption)
                .foregroundStyle(Style.muted)
        }
    }

    private func echoRow(rank: Int, _ record: PlayerRecord) -> some View {
        let count = record.echoSuccesses
        let detail = "\(count) \(count == 1 ? "guess" : "guesses")"
        return row(rank: rank, name: record.displayName, detail: detail)
            .accessibilityLabel("\(rank), \(record.displayName), \(count) successful \(count == 1 ? "guess" : "guesses")")
            .accessibilityIdentifier("stats-echo-\(record.key)")
    }

    private func hintRow(rank: Int, _ record: PlayerRecord) -> some View {
        let percent = record.hintPercent ?? 0
        let detail = "\(record.hintSuccesses) of \(record.hintOpportunities) · \(percent)%"
        return row(rank: rank, name: record.displayName, detail: detail)
            .accessibilityLabel("\(rank), \(record.displayName), \(record.hintSuccesses) successful hints out of \(record.hintOpportunities), \(percent) percent")
            .accessibilityIdentifier("stats-hint-\(record.key)")
    }

    private func row(rank: Int, name: String, detail: String) -> some View {
        let rankText = Text("\(rank)")
            .font(Style.caption)
            .foregroundStyle(Style.muted)
            .monospacedDigit()

        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                stackedRow(rankText: rankText, name: name, detail: detail)
            } else {
                ViewThatFits(in: .horizontal) {
                    // Inline: only chosen when the ideal name, detail and rank fit.
                    HStack(spacing: Style.gap) {
                        rankText
                            .fixedSize(horizontal: true, vertical: false)
                        Text(name)
                            .font(Style.headline)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: Style.gap)
                        Text(detail)
                            .font(Style.body)
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    stackedRow(rankText: rankText, name: name, detail: detail)
                }
            }
        }
        .box()
        .accessibilityElement(children: .combine)
    }

    /// Name can wrap fully; the detail sits on its own line under the name.
    private func stackedRow(rankText: some View, name: String, detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Style.gap) {
            rankText
            VStack(alignment: .leading, spacing: Style.hairGap) {
                Text(name)
                    .font(Style.headline)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(Style.body)
                    .monospacedDigit()
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
