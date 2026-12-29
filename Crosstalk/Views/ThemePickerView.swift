import SwiftUI

struct ThemePickerView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeStore

    var body: some View {
        VStack(spacing: 0) {
            ScreenTitleBar(title: "Theme") { app.screen = .home }
                .padding(.bottom, Style.gap)

            ScrollView {
                VStack(spacing: Style.gap) {
                    ForEach(themes.themes) { theme in
                        let isSelected = theme.id == themes.selectedID
                        Button {
                            themes.selectedID = theme.id
                        } label: {
                            ThemeRow(theme: theme, isSelected: isSelected)
                        }
                        .buttonStyle(.row)
                        // The selected state belongs on the control VoiceOver
                        // lands on, the button, not only on its label.
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityIdentifier("theme-\(theme.id)")
                    }
                }
                .padding(.bottom, Style.screenMargin)
            }
        }
        .screen()
    }
}

private struct ThemeRow: View {
    let theme: WordTheme
    let isSelected: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: Style.hairGap) {
                Text(theme.name).font(Style.headline)
                Text(theme.showsNameToEcho
                     ? "\(theme.cleanWords.count) words"
                     : "Any word. No theme for the Echo.")
                    .font(Style.caption)
                    .foregroundStyle(Style.muted)
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark")
                    .font(Style.icon)
                    .accessibilityHidden(true) // the button carries the selected trait
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .box(filled: isSelected)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Minimal top bar with optional text actions on each side.
struct TopBar: View {
    var leading: (String, () -> Void)? = nil
    /// Draws a small back arrow before the leading text.
    var leadingArrow = false
    var leadingIdentifier = ""
    var trailing: (String, () -> Void)? = nil
    var trailingIdentifier = ""

    var body: some View {
        HStack {
            if let leading {
                Button(action: leading.1) {
                    HStack(spacing: Style.hairGap) {
                        if leadingArrow {
                            Image(systemName: "chevron.backward")
                                .font(Style.backIcon)
                                .accessibilityHidden(true)
                        }
                        Text(leading.0)
                    }
                }
                .buttonStyle(.textLink)
                .accessibilityLabel(leading.0)
                .accessibilityIdentifier(leadingIdentifier)
            }
            Spacer()
            if let trailing {
                // Only Setup's Save party / Done uses this; it gets the faint outline.
                Button(trailing.0, action: trailing.1)
                    .buttonStyle(.outlineLink)
                    .accessibilityIdentifier(trailingIdentifier)
            }
        }
        .frame(minHeight: Style.minTouchTarget)
    }
}
