import Foundation
import IPTVKit
import SpotterModels

/// App-side seam over `SourceLoader` so stores can be tested without a network.
protocol SourceLoading: Sendable {
    func loadChannels(
        _ configuration: SourceConfiguration, sourceID: SourceID, progress: (@Sendable (LoadProgress) -> Void)?
    ) async throws -> ChannelLoad
    func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad
}

extension SourceLoading {
    func loadChannels(_ configuration: SourceConfiguration, sourceID: SourceID) async throws -> ChannelLoad {
        try await loadChannels(configuration, sourceID: sourceID, progress: nil)
    }
}
