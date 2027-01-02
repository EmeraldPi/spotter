import Playback
import SwiftUI

/// Layout and Close under the tiles. Full width, so Down from any tile reaches it.
struct TVMultiviewControlBar: View {
    let layout: MultiviewLayout
    var focus: FocusState<TVMultiviewFocus?>.Binding
    let onLayout: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 28) {
            Button("Layout", systemImage: layoutImage, action: onLayout)
                .focused(focus, equals: .layout)
                .accessibilityValue(layoutName)
            Button("Close Multiview", systemImage: "xmark", action: onClose)
                .focused(focus, equals: .closeAll)
        }
        .buttonStyle(TVMultiviewButtonStyle())
        .frame(maxWidth: .infinity)
        .focusSection()
    }

    private var layoutImage: String {
        switch layout {
        case .grid: "square.grid.2x2"
        case .focus: "inset.filled.bottomthird.rectangle"
        case .side: "inset.filled.trailingthird.rectangle"
        }
    }

    private var layoutName: String {
        switch layout {
        case .grid: "Grid"
        case .focus: "Featured, others below"
        case .side: "Featured, others beside"
        }
    }
}
