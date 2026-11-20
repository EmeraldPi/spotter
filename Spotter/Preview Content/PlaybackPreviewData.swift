#if DEBUG
import Foundation
import Playback
import SpotterModels

/// Deterministic fake streams for demos and previews. Hosts are `.invalid` and are never opened.
enum PlaybackPreviewData {
    static let source = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000D0D0")!)

    static func candidate(_ name: String, quality: StreamQuality = .fhd) -> PlaybackCandidate {
        let key = name.lowercased().replacingOccurrences(of: " ", with: "-")
        let channel = Channel(
            id: ChannelID(sourceID: source, key: key), sourceID: source, name: name, normalizedName: key,
            quality: quality, streamURL: URL(string: "https://demo.invalid/\(key)")!)
        return PlaybackCandidate(channel: channel, sourceName: "Demo Source")
    }

    static func request(_: PlaybackDemoScenario) -> PlaybackRequest {
        let names = ["Demo Sports 1", "Demo Sports 2"]
        return request(names: names)
    }

    /// The channel a replacement scenario switches to after the first one appears.
    static var replacementRequest: PlaybackRequest { request(names: ["Demo Sports 3"]) }

    static func request(names: [String]) -> PlaybackRequest {
        let candidates = names.map { candidate($0) }
        let queue = PlaybackQueue(candidates: candidates, selected: candidates[0].id)!
        return PlaybackRequest(game: nil, kind: .name, queue: queue)
    }
}
#endif

#if DEBUG
extension PlaybackPreviewData {
    /// Four distinct fake channels, each with its own game. "Limited" channels fail with a connection limit.
    static func multiviewRequests(_ scenario: MultiviewDemoScenario) -> [PlaybackRequest] {
        let games = [PreviewData.games[0], PreviewData.games[1], PreviewData.games[6 % PreviewData.games.count], PreviewData.games[2]]
        let names = ["Demo Sports 1", "Demo Sports 2", "Demo Sports 3", "Demo Sports 4"]
        return (0..<scenario.tileCount).map { index in
            let name = scenario == .connectionLimit && index == 1 ? "Limited Sports 2" : names[index]
            let alternate = candidate("\(name) Backup")
            let primary = candidate(name)
            let queue = PlaybackQueue(candidates: [primary, alternate], selected: primary.id)!
            return PlaybackRequest(game: games[index], kind: .name, queue: queue)
        }
    }
}
#endif
