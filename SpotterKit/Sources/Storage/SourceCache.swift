import Foundation
import SpotterModels

/// A source's cached channel list and guide, as returned by `SourceLibrary.cache(for:)`.
public struct SourceCache: Codable, Sendable {
    public var channels: [Channel]
    public var discoveredGuideURLs: [URL]
    public var guideChannels: [GuideChannel]
    public var programmes: [Programme]

    public init(
        channels: [Channel] = [],
        discoveredGuideURLs: [URL] = [],
        guideChannels: [GuideChannel] = [],
        programmes: [Programme] = []
    ) {
        self.channels = channels
        self.discoveredGuideURLs = discoveredGuideURLs
        self.guideChannels = guideChannels
        self.programmes = programmes
    }
}
