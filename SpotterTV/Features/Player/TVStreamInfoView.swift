import Playback
import SwiftUI

/// The stream facts the player is allowed to show (`StreamInfoRows`' allowlist), as a TV sheet. Reads the controller, so
/// the video, format and audio rows update while it is open. The title sits above the rows, never over them.
struct TVStreamInfoView: View {
    let controller: PlaybackController
    @Environment(\.locale) private var locale

    var body: some View {
        let rows = StreamInfoRows.values(for: controller.currentCandidate, facts: controller.mediaFacts, locale: locale)
        VStack(spacing: 12) {
            Text("Stream information")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            TVSettingsColumn {
                ForEach(rows, id: \.label) { row in TVSettingsInfoRow(title: row.label, value: row.value) }
            }
        }
    }
}
