import SwiftUI

/// The one row look of the Sources tab, for Add Source and every source. Focus turns the row white with dark text and never
/// resizes it, so all rows keep the same width (the system menu card grew when focused).
struct TVSourceRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVSourceRowBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct TVSourceRowBody<Label: View>: View {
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
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(isFocused ? palette.focusedRow : palette.row)
                    .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: 18, y: 10)
            }
            .opacity(isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
    }
}
