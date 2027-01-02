import SpotterModels

/// Everything the engine needs from the sources, built once per content revision.
public struct MatchIndex: Sendable {
    /// `SourcesStore.contentRevision` this index was built from.
    public let revision: Int
    let resolver: NetworkResolver
    let sources: [SourceContent]
    /// All sources' channels in source order; `sourceIndexes[i]` is the source of `channels[i]`.
    let channels: [Channel]
    let sourceIndexes: [Int]
    /// First flat index of each source's channels.
    let offsets: [Int]
    let lookup: [ChannelID: Int]
    let broadcast: BroadcastMatcher
    let guide: GuideIndex
    let name: NameIndex
    /// Flat indexes of tennis channels that don't say which match they show.
    let tennisChannels: [Int]

    public static let empty = MatchIndex(sources: [], revision: 0)

    public init(sources: [SourceContent], revision: Int, resolver: NetworkResolver = NetworkResolver()) {
        self.revision = revision
        self.resolver = resolver
        self.sources = sources
        var channels: [Channel] = []
        var sourceIndexes: [Int] = []
        var offsets: [Int] = []
        var lookup: [ChannelID: Int] = [:]
        for (sourceIndex, source) in sources.enumerated() {
            offsets.append(channels.count)
            for channel in source.channels {
                if lookup[channel.id] == nil { lookup[channel.id] = channels.count }
                channels.append(channel)
                sourceIndexes.append(sourceIndex)
            }
        }
        self.channels = channels
        self.sourceIndexes = sourceIndexes
        self.offsets = offsets
        self.lookup = lookup
        self.broadcast = BroadcastMatcher(channels: channels, resolver: resolver)
        self.guide = GuideIndex(sources: sources)
        self.name = NameIndex(sources: sources)
        self.tennisChannels = TennisChannels.indexes(in: channels)
    }
}
