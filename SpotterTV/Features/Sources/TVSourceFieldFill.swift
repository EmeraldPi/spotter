import SwiftUI

/// The resting fill behind a source editor field, so an empty field still reads as a field. The system draws its own
/// white capsule over it on focus.
struct TVSourceFieldFill: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background(
            TVSettingsPalette(colorScheme: colorScheme, reduceTransparency: reduceTransparency).row, in: .capsule)
    }
}
