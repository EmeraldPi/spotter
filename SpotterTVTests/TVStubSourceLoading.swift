import Foundation
import IPTVKit
import SpotterModels
@testable import SpotterTV

/// A TV-local, network-free `SourceLoading`: every load returns one fixed channel and counts the call. It is not a share of
/// the iOS `StubSourceLoading` (that file needs `@testable import Spotter`, which would add a fifth shared-file seam, D7).
actor TVStubSourceLoading: SourceLoading {
    static let channelName = "Stub Channel One"

    private(set) var channelCalls = 0
    private(set) var guideCalls = 0

    func loadChannels(
        _ configuration: SourceConfiguration, sourceID: SourceID, progress: (@Sendable (LoadProgress) -> Void)?
    ) async throws -> ChannelLoad {
        channelCalls += 1
        return ChannelLoad(
            channels: [
                Channel(
                    id: ChannelID(sourceID: sourceID, key: "1"), sourceID: sourceID, name: Self.channelName,
                    normalizedName: "stub channel one", tvgID: "stub.one",
                    streamURL: URL(string: "http://stub.example.invalid/1.ts")!)
            ],
            guideURLs: [URL(string: "http://stub.example.invalid/epg.xml")!], account: nil)
    }

    func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad {
        guideCalls += 1
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        return GuideLoad(guide: XMLTVGuide(
            channels: [GuideChannel(id: "stub.one", displayNames: ["Stub"])],
            programmes: [Programme(guideChannelID: "stub.one", start: start, stop: start.addingTimeInterval(3600), title: "Game")]))
    }
}
