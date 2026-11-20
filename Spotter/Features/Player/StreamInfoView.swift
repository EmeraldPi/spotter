import Playback
import SwiftUI

struct StreamInfoView: View {
    let candidate: PlaybackCandidate

    var body: some View {
        NavigationStack {
            List(StreamInfoRows.values(for: candidate), id: \.label) { row in
                LabeledContent(row.label, value: row.value)
            }
            .navigationTitle("Stream information")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
    }
}
