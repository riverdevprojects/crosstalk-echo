import SwiftUI

/// A screen's title with a small back arrow right before it. Replaces a
/// separate Back row on screens that have a title (Theme, Settings, Stats).
struct ScreenTitleBar: View {
    let title: String
    let onBack: () -> Void

    var body: some View {
        // The arrow's 44pt box overlaps the title a little so the two read as
        // one unit; the arrow stays on top so its whole box remains tappable.
        HStack(spacing: -8) {
            Button(action: onBack) {
                Image(systemName: "chevron.backward")
                    .font(Style.backIcon)
                    .frame(width: Style.minTouchTarget, height: Style.minTouchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Style.ink)
            .accessibilityLabel("Back")
            .accessibilityIdentifier("screen-back")
            .padding(.leading, -14)
            .zIndex(1)

            Text(title)
                .font(Style.title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("screen-title")
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
