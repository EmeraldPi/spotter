import Matching
import SpotterModels

/// Builds the requested-ID channel lookup off the main actor, so a 100,000-channel playlist is never scanned
/// (or copied into observable state) on the main thread. Only requested IDs are retained.
enum PlaybackChannelLookup {
    @concurrent
    static func build(channels: [Channel], requestedIDs: Set<ChannelID>) async -> [ChannelID: Channel] {
        guard !requestedIDs.isEmpty else { return [:] }
        var result: [ChannelID: Channel] = [:]
        result.reserveCapacity(requestedIDs.count)
        for channel in channels where requestedIDs.contains(channel.id) { result[channel.id] = channel }
        return result
    }

    @concurrent
    static func build(content: [SourceContent], requestedIDs: Set<ChannelID>) async -> [ChannelID: Channel] {
        guard !requestedIDs.isEmpty else { return [:] }
        var result: [ChannelID: Channel] = [:]
        result.reserveCapacity(requestedIDs.count)
        for source in content {
            for channel in source.channels where requestedIDs.contains(channel.id) { result[channel.id] = channel }
        }
        return result
    }

    /// Sources with a present, nonempty snapshot. Only these can prove a channel was removed; an absent, unreadable
    /// or empty source is unknown.
    static func completeSources(content: [SourceContent]) -> Set<SourceID> {
        Set(content.filter { !$0.channels.isEmpty }.map(\.sourceID))
    }
}
