import Playback
import SwiftUI

/// Games (iPhone only), Layout and Close, under the tiles while the chrome shows.
/// Streams are added from a game page, so there is no Add button.
struct MultiviewControlBar: View {
    let layout: MultiviewLayout
    /// iPhone only: the bar stands in for the hidden tab bar, so it needs a way out. Streams stay open.
    let showsGames: Bool
    /// False in portrait, where the tiles are always one column.
    let canChangeLayout: Bool
    let onGames: () -> Void
    let onLayout: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 40) {
            if showsGames {
                Button("Games", systemImage: "sportscourt", action: onGames)
            }
            Button(
                "Layout", systemImage: layout == .grid ? "square.grid.2x2" : "inset.filled.bottomthird.rectangle",
                action: onLayout
            )
            .disabled(!canChangeLayout)
            .accessibilityValue(layout == .grid ? "Grid" : "Featured")
            Button("Close Multiview", systemImage: "xmark", action: onClose)
        }
        .buttonStyle(MultiviewBarButtonStyle())
        .frame(maxWidth: .infinity)
    }
}
