import SwiftUI

/// The tile button's look: the label itself, scaled slightly while pressed. No system focus effect: focus is shown by
/// `TVTileHighlight` (a white border plus the teams/score strip), so a lifted card cannot overlap its neighbours.
struct TVTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}
