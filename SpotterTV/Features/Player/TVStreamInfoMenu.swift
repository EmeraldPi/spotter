import Playback
import SwiftUI

/// A round player button that opens the stream facts (`StreamInfoRows`' allowlist) in a native menu, like `TVTrackMenu`.
/// The rows are buttons only so focus can move through them; picking one just closes the menu.
struct TVStreamInfoMenu: View {
    let controller: PlaybackController
    let onPick: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        let rows = StreamInfoRows.values(for: controller.currentCandidate, facts: controller.mediaFacts, locale: locale)
        Menu {
            Section("Stream information") {
                ForEach(rows, id: \.label) { row in
                    Button(action: onPick) {
                        // A menu row draws the second text as a subtitle.
                        Text(row.label)
                        Text(row.value)
                    }
                }
            }
        } label: {
            Image(systemName: "info.circle")
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Stream information")
    }
}
