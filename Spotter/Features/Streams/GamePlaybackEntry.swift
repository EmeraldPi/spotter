import Matching
import Playback
import SpotterModels

/// Maps game-page taps to playback requests. Pure: no views, engines or network.
enum GamePlaybackEntry {
    /// The Watch button: the first match of the first non-empty kind, or nil when there is nothing to play.
    static func watch(game: Game, matches: GameMatches?) -> PlaybackRequest? {
        guard let matches else { return nil }
        return PlaybackRequest.watch(game: game, matches: matches)
    }

    /// A stream row: starts that row's own channel and continues through the rest of its list.
    static func play(game: Game, match: StreamMatch, matches: GameMatches) -> PlaybackRequest {
        PlaybackRequest.selected(game: game, match: match, matches: matches)
    }

    /// A row's plus button: same routing as `play`, destined for Multiview.
    static func add(game: Game, match: StreamMatch, matches: GameMatches) -> PlaybackRequest {
        PlaybackRequest.selected(game: game, match: match, matches: matches)
    }
}
