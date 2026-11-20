import Foundation
import IPTVKit
import SpotterModels
import SpotterNetworking

/// Production `SourceLoading`: one `SourceLoader` over the shared URLSession loader.
struct LiveSourceLoading: SourceLoading {
    private let loader = SourceLoader(
        loader: URLSessionLoader(),
        workDirectory: URL.temporaryDirectory.appending(path: "SpotterSourceWork", directoryHint: .isDirectory))

    func loadChannels(
        _ configuration: SourceConfiguration, sourceID: SourceID, progress: (@Sendable (LoadProgress) -> Void)?
    ) async throws -> ChannelLoad {
        try await loader.loadChannels(configuration, sourceID: sourceID, progress: progress)
    }

    func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad {
        try await loader.loadGuide(urls: urls, window: window)
    }
}
