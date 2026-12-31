import SwiftUI

/// A plain white icon with a full touch target, dimmed while disabled.
struct MultiviewBarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.title3)
            .foregroundStyle(.white)
            .frame(minWidth: 48, minHeight: 44)
            .contentShape(.rect)
            .opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.6 : 1)
    }
}
