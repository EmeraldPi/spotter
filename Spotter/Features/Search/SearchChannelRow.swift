import SwiftUI
import SpotterModels
import SpotterSearch

/// A live channel: name, group, source and quality. Tapping plays exactly this channel; there are no game-specific
/// match controls here.
struct SearchChannelRow: View {
    let result: ChannelSearchResult
    let onPlay: () -> Void

    private var secondaryLine: String {
        let group = result.channel.group?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return group.isEmpty ? result.sourceName : "\(group) · \(result.sourceName)"
    }

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                ChannelLogoView(url: result.channel.logoURL)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(result.channel.name).font(.body).lineLimit(2)
                        QualityBadge(quality: result.channel.quality)
                    }
                    Text(secondaryLine).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.channel.name), \(result.sourceName)")
        .accessibilityHint("Plays this channel")
        .accessibilityAddTraits(.isButton)
    }
}
