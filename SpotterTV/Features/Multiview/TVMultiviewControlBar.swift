import Playback
import SwiftUI

/// Stop All (with confirmation) and the Grid / Focus choice. Both are focusable buttons; Layout changes on click only,
/// like every `TVChoiceButtons` group. A full-width focus section, so Up from the top tile row reaches it.
struct TVMultiviewControlBar: View {
    @Binding var layout: MultiviewLayout
    let onStopAll: () -> Void
    @State private var confirmsStopAll = false

    var body: some View {
        HStack {
            Button("Stop All", role: .destructive) { confirmsStopAll = true }
            Spacer()
            TVChoiceButtons(
                title: "Layout", options: MultiviewLayout.allCases, label: { $0 == .grid ? "Grid" : "Focus" },
                selection: $layout)
        }
        .frame(maxWidth: .infinity)
        .focusSection()
        .confirmationDialog("Stop all streams?", isPresented: $confirmsStopAll, titleVisibility: .visible) {
            Button("Stop All", role: .destructive, action: onStopAll)
        } message: {
            Text("This clears every stream from Multiview.")
        }
    }
}
