import Playback
import SwiftUI

/// Read-only facts about the stream. Reads the controller, so the video, format and audio rows update while it is
/// open (they appear once the engine reports them).
struct StreamInfoView: View {
    let candidate: PlaybackCandidate
    let controller: PlaybackController
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List(StreamInfoRows.values(for: candidate, facts: controller.mediaFacts, locale: locale), id: \.label) { row in
                LabeledContent(row.label, value: row.value)
            }
            .navigationTitle("Stream information")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
