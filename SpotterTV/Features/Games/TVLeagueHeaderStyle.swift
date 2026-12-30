import SwiftUI

/// The league title above a row of games: plain text at rest, a white capsule around the whole title when focused.
/// The system borderless style highlighted only the chevron image, which drew a thin bubble around that one character.
struct TVLeagueHeaderStyle: ButtonStyle {
    /// Space between the title and the capsule's edge; the row outdents by this much so titles still align with the cards.
    static let horizontalInset: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        TVLeagueHeaderBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct TVLeagueHeaderBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let palette = TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        label
            .foregroundStyle(isFocused ? palette.focusedLabel : palette.label)
            .padding(.horizontal, TVLeagueHeaderStyle.horizontalInset)
            .padding(.vertical, 10)
            .background {
                Capsule()
                    .fill(isFocused ? palette.focusedRow : .clear)
                    .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: 18, y: 10)
            }
            .contentShape(.capsule)
            .opacity(isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
    }
}
