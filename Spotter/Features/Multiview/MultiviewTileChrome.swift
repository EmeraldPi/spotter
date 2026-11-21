import SwiftUI

/// The bottom strip of a tile: speaker state, channel, score and playlist name. Compact at accessibility sizes (the full text
/// stays available to VoiceOver on the tile).
struct MultiviewTileChrome: View {
    let channelName: String
    let scoreText: String
    let sourceName: String
    let isAudible: Bool
    let isMuted: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: speakerSymbol)
                .font(.caption.weight(.bold))
                .frame(minWidth: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(channelName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if !typeSize.isAccessibilitySize {
                    Text(MultiviewTileReadout.detail(scoreText: scoreText, sourceName: sourceName))
                        .font(.caption2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 0)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.black.opacity(0.55))
    }

    private var speakerSymbol: String {
        guard isAudible else { return "speaker.slash.fill" }
        return isMuted ? "speaker.slash" : "speaker.wave.2.fill"
    }
}
