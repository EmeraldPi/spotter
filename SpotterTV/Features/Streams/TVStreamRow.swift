import SwiftUI
import SpotterModels

/// A stream row: a `.card` play button, and beside it a focusable bordered "Add to Multiview" button. The play button's
/// long-press menu is ONE composed menu (pin/unpin, Wrong Game, plus Add), mirrored for VoiceOver; the adjacent button and
/// the menu's Add both run this row's own `onAddToMultiview`.
struct TVStreamRow: View {
    let match: StreamMatch
    let gameID: String
    let networks: [NetworkRef]
    let index: Int
    let onPlay: () -> Void
    let onAddToMultiview: () -> Void

    static func secondaryLine(for match: StreamMatch) -> String {
        if match.kind == .guide, let programme = match.programme {
            let start = programme.start.formatted(date: .omitted, time: .shortened)
            let stop = programme.stop.formatted(date: .omitted, time: .shortened)
            return "\(programme.title) · \(start)–\(stop)"
        }
        let group = match.channel.group?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return group.isEmpty ? match.sourceName : "\(group) · \(match.sourceName)"
    }

    static func accessibilityText(for match: StreamMatch) -> String {
        var parts = [match.channel.name, match.sourceName]
        if match.kind == .guide, let programme = match.programme { parts.append(programme.title) }
        if !match.alsoIn.isEmpty {
            let kinds = match.alsoIn.map { StreamKindSelection.title(for: $0) }
            parts.append("also in \(kinds.formatted(.list(type: .and)))")
        }
        if match.isPinned { parts.append("pinned") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 24) {
            Button(action: onPlay) {
                HStack(spacing: 20) {
                    ChannelLogoView(url: match.channel.logoURL)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Text(match.channel.name)
                                .font(.headline)
                                .lineLimit(2)
                            QualityBadge(quality: match.channel.quality)
                            if match.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(Self.secondaryLine(for: match))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        AlsoInTags(kinds: match.alsoIn)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            }
            .buttonStyle(.card)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.accessibilityText(for: match))
            .accessibilityIdentifier("stream-row.\(match.kind.rawValue).\(index)")
            .contextMenu {
                StreamRowMenuButtons(match: match, gameID: gameID, networks: networks)
                Button("Add to Multiview", systemImage: "plus.rectangle.on.rectangle", action: onAddToMultiview)
            }
            .accessibilityActions {
                StreamRowMenuButtons(match: match, gameID: gameID, networks: networks)
                Button("Add to Multiview", action: onAddToMultiview)
            }

            Button("Add to Multiview", systemImage: "plus.rectangle.on.rectangle", action: onAddToMultiview)
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("stream-add.\(match.kind.rawValue).\(index)")
        }
        .focusSection()
    }
}
