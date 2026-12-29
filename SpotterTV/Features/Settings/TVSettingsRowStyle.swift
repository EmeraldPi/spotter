import SwiftUI

/// The Settings capsule: translucent charcoal at rest, bright white with dark text, a soft shadow and a small lift only while
/// it has focus. Focus only highlights; the button's action runs on a click. `fillsWidth: false` sizes the capsule to its
/// label (the conflict choices). `circle: true` draws a round icon button (the hour steppers).
struct TVSettingsRowStyle: ButtonStyle {
    var fillsWidth = true
    var circle = false

    func makeBody(configuration: Configuration) -> some View {
        TVSettingsRowBody(label: configuration.label, isPressed: configuration.isPressed, fillsWidth: fillsWidth, circle: circle)
    }
}

private struct TVSettingsRowBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let fillsWidth: Bool
    let circle: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.tvSettingsRowHeight) private var height

    var body: some View {
        let palette = TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let size = circle ? height * 0.86 : height
        label
            .font(.headline.weight(.medium))
            .lineLimit(2)
            .foregroundStyle(isFocused ? palette.focusedLabel : palette.label)
            .padding(.horizontal, circle ? 0 : height * 0.45)
            .frame(minWidth: size, maxWidth: fillsWidth ? .infinity : nil, minHeight: size, alignment: circle ? .center : .leading)
            .background {
                Capsule()
                    .fill(isFocused ? palette.focusedRow : palette.row)
                    .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: 18, y: 10)
            }
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(isFocused && !isPressed ? 1.03 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
    }
}
