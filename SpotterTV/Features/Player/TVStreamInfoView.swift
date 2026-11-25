import Playback
import SwiftUI

/// The stream facts the player is allowed to show (`StreamInfoRows`' allowlist), as a TV sheet.
struct TVStreamInfoView: View {
    let candidate: PlaybackCandidate

    var body: some View {
        NavigationStack {
            List(StreamInfoRows.values(for: candidate), id: \.label) { row in
                LabeledContent(row.label, value: row.value)
            }
            .navigationTitle("Stream information")
        }
    }
}
