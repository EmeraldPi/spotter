import Foundation
import SpotterModels

public enum GuideLinker {
    /// Sets `guideChannelID`: exact tvg-id match (case/whitespace-insensitive) first, then normalized tvg-name / name
    /// against normalized guide display names, linking only when exactly one guide channel has that name.
    /// Re-links from scratch: an ID that no longer exists in the guide is cleared unless a new match is found.
    public static func link(_ channels: [Channel], to guideChannels: [GuideChannel]) -> [Channel] {
        var byID: [String: String] = [:]
        for guide in guideChannels {
            let key = idKey(guide.id)
            if byID[key] == nil { byID[key] = guide.id }
        }
        var idsByName: [String: Set<String>] = [:]
        for guide in guideChannels {
            for display in guide.displayNames {
                let name = ChannelNameNormalizer.normalize(display)
                if !name.isEmpty { idsByName[name, default: []].insert(guide.id) }
            }
        }
        let knownIDs = Set(guideChannels.map(\.id))

        return channels.map { channel in
            var linked = channel
            if let existing = channel.guideChannelID, !knownIDs.contains(existing) { linked.guideChannelID = nil }
            if let tvgID = channel.tvgID, let match = byID[idKey(tvgID)] {
                linked.guideChannelID = match
                return linked
            }
            for candidate in [channel.tvgName, channel.name] {
                guard let candidate else { continue }
                let name = ChannelNameNormalizer.normalize(candidate)
                if let ids = idsByName[name], ids.count == 1, let only = ids.first {
                    linked.guideChannelID = only
                    return linked
                }
            }
            return linked
        }
    }

    private static func idKey(_ id: String) -> String {
        id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
