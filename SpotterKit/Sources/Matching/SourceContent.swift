import SpotterModels

/// One source's channels and guide data, as the matcher sees it. `order` is the source's priority (0 first).
public struct SourceContent: Sendable {
    public let sourceID: SourceID
    public let sourceName: String
    public let order: Int
    public let channels: [Channel]
    public let guideChannelIDs: Set<String>
    public let programmes: [Programme]

    public init(
        sourceID: SourceID, sourceName: String, order: Int, channels: [Channel], guideChannelIDs: Set<String>,
        programmes: [Programme]
    ) {
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.order = order
        self.channels = channels
        self.guideChannelIDs = guideChannelIDs
        self.programmes = programmes
    }
}
