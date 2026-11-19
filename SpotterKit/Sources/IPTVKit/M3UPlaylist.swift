import Foundation
import SpotterModels

public struct M3UPlaylist: Sendable {
    public let guideURLs: [URL]
    public let channels: [Channel]

    public init(guideURLs: [URL], channels: [Channel]) {
        self.guideURLs = guideURLs
        self.channels = channels
    }
}
