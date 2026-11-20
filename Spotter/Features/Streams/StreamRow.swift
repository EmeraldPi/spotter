import SwiftUI
import SpotterModels

struct StreamRow: View {
    let match: StreamMatch
    let gameID: String
    let networks: [NetworkRef]
    let onPlay: () -> Void
    let onAddToMultiview: () -> Void

    private var secondaryLine: String {
        if match.kind == .guide, let programme = match.programme {
            let start = programme.start.formatted(date: .omitted, time: .shortened)
            let stop = programme.stop.formatted(date: .omitted, time: .shortened)
            return "\(programme.title) · \(start)–\(stop)"
        }
        let group = match.channel.group?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return group.isEmpty ? match.sourceName : "\(group) · \(match.sourceName)"
    }

    private var accessibilityText: String {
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
        HStack(spacing: 8) {
            Button(action: onPlay) {
                HStack(spacing: 12) {
                    ChannelLogoView(url: match.channel.logoURL)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(match.channel.name)
                                .font(.body)
                                .lineLimit(2)
                            QualityBadge(quality: match.channel.quality)
                            if match.isPinned {
                                Image(systemName: "pin.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(secondaryLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        AlsoInTags(kinds: match.alsoIn)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .streamRowMenu(for: match, gameID: gameID, networks: networks)

            Button("Add to Multiview", systemImage: "plus.circle", action: onAddToMultiview)
                .labelStyle(.iconOnly)
                .font(.title3)
                .buttonStyle(.borderless)
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.vertical, 8)
    }
}
