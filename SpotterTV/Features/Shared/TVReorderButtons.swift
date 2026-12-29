import SwiftUI

/// Move Up / Move Down (disabled at the edges) and an optional Remove for one row, as bordered buttons: each is its own
/// focus stop, named for the row ("Move <name> up", "Move <name> down", "Remove <name>").
struct TVReorderButtons: View {
    let index: Int
    let count: Int
    let name: String
    let onMove: (TVReorderStep.Direction) -> Void
    var onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 16) {
            Button { onMove(.up) } label: {
                Label("Move \(name) up", systemImage: "chevron.up").labelStyle(.iconOnly)
            }
            .disabled(TVReorderStep.move(index, .up, count: count) == nil)
            Button { onMove(.down) } label: {
                Label("Move \(name) down", systemImage: "chevron.down").labelStyle(.iconOnly)
            }
            .disabled(TVReorderStep.move(index, .down, count: count) == nil)
            if let onRemove {
                Button(action: onRemove) {
                    Label("Remove \(name)", systemImage: "trash").labelStyle(.iconOnly)
                }
            }
        }
        .buttonStyle(.bordered)
        // Long names wrap; the buttons keep their size.
        .fixedSize()
    }
}
