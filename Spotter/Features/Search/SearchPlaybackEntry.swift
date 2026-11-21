import Playback
import SpotterModels
import SpotterSearch

/// Builds the playback request for a tapped Search channel. Pure: the real coordinator and driver own source
/// lookup and validation, so nothing here resolves channels, rewrites URLs or constructs engines.
enum SearchPlaybackEntry {
    /// A one-candidate queue for exactly the tapped channel: no game, kind `.name`, no unrelated "next" result.
    static func request(for result: ChannelSearchResult) -> PlaybackRequest {
        let candidate = PlaybackCandidate(channel: result.channel, sourceName: result.sourceName)
        // A queue always contains its own selected candidate.
        let queue = PlaybackQueue(candidates: [candidate], selected: result.id)!
        return PlaybackRequest(game: nil, kind: .name, queue: queue)
    }
}
