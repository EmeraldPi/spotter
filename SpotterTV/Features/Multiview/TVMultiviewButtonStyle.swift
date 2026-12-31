import SwiftUI

/// The round buttons of the Multiview screen, white while focused. Tile buttons carry their title underneath.
struct TVMultiviewButtonStyle: ButtonStyle {
    var showsTitle = false
    var isDimmed = false

    func makeBody(configuration: Configuration) -> some View {
        TVMultiviewButtonBody(configuration: configuration, showsTitle: showsTitle, isDimmed: isDimmed)
    }
}

private struct TVMultiviewButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let showsTitle: Bool
    let isDimmed: Bool
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .labelStyle(TVMultiviewButtonLabelStyle(showsTitle: showsTitle, isFocused: isFocused))
            .opacity(isDimmed || !isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
    }
}

private struct TVMultiviewButtonLabelStyle: LabelStyle {
    let showsTitle: Bool
    let isFocused: Bool

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 10) {
            configuration.icon
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(isFocused ? .black : .white)
                .frame(width: 62, height: 62)
                .background(isFocused ? AnyShapeStyle(.white) : AnyShapeStyle(Color(white: 0.28)), in: .circle)
                .scaleEffect(isFocused ? 1.14 : 1)
            if showsTitle {
                configuration.title
                    .font(.system(size: 21, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 80)
    }
}
