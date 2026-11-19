import Foundation
import SpotterModels

public struct ChannelLoad: Sendable {
    public let channels: [Channel]
    public let guideURLs: [URL]
    public let account: XtreamAccount?

    public init(channels: [Channel], guideURLs: [URL], account: XtreamAccount?) {
        self.channels = channels
        self.guideURLs = guideURLs
        self.account = account
    }
}
