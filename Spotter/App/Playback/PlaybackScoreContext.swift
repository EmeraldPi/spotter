import Foundation
import SpotterModels

/// A snapshot of what playback chrome is rendered and which games it shows, taken from the coordinator and fed to
/// `PlaybackScoreDemand`. Equatable so the view modifier can react to changes with a plain `onChange`.
struct PlaybackScoreContext: Equatable {
    var singleGame: Game?
    var multiviewGames: [Game]
    var rendersSingle: Bool
    var rendersMultiview: Bool
    var isForeground: Bool

    /// The single player's game as the schedule last reported it; a game that has aged out keeps the player's copy.
    func refreshed(using lookup: (String) -> Game?) -> PlaybackScoreContext {
        var copy = self
        if let game = singleGame { copy.singleGame = lookup(game.id) ?? game }
        return copy
    }
}
