import Playback
import SwiftUI

/// Add, Layout and Close, under the tiles while the chrome shows.
struct MultiviewControlBar: View {
    let layout: MultiviewLayout
    let canAdd: Bool
    /// False in portrait, where the tiles are always one column.
    let canChangeLayout: Bool
    let onAdd: () -> Void
    let onLayout: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 40) {
            Button("Add stream", systemImage: "plus.rectangle.on.rectangle", action: onAdd)
                .disabled(!canAdd)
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
