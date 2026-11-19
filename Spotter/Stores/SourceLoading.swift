import Foundation
import IPTVKit
import SpotterModels

/// App-side seam over `SourceLoader` so stores can be tested without a network.
protocol SourceLoading: Sendable {
    func loadChannels(_ configuration: SourceConfiguration, sourceID: SourceID) async throws -> ChannelLoad
    func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad
}
