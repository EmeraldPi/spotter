import SwiftUI
import SpotterModels
import SpotterSearch

/// A live channel: name, group, source and quality. Selecting plays exactly this channel; there are no game-specific match
/// controls here. The row's identifier is its position in the (bounded) channel section.
struct TVSearchChannelRow: View {
    let result: ChannelSearchResult
    let index: Int
    /// Lets the Search view put focus back on this row when the player it opened closes.
    var focus: FocusState<ChannelSearchResult.ID?>.Binding?
    let onPlay: () -> Void

    private var secondaryLine: String {
        let group = result.channel.group?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return group.isEmpty ? result.sourceName : "\(group) · \(result.sourceName)"
    }

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 24) {
                ChannelLogoView(url: result.channel.logoURL)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        Text(result.channel.name).lineLimit(2)
                        QualityBadge(quality: result.channel.quality)
                    }
                    Text(secondaryLine).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.channel.name), \(result.sourceName)")
        .accessibilityHint("Plays this channel")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("search-channel.\(index)")
        .modifier(OptionalFocus(binding: focus, id: result.id))
    }
}

private struct OptionalFocus: ViewModifier {
    let binding: FocusState<ChannelSearchResult.ID?>.Binding?
    let id: ChannelSearchResult.ID

    func body(content: Content) -> some View {
        if let binding {
            content.focused(binding, equals: id)
        } else {
            content
        }
    }
}
