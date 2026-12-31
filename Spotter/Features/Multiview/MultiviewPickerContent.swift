import Foundation
import Playback
import SpotterModels

/// Pure decisions behind the swap picker: which games and streams to offer. No views, stores or engines.
enum MultiviewPickerContent {
    enum Content: Equatable { case matches, fallback, empty }

    /// The tile's game: the latest schedule entry, else the tile's retained snapshot when it is the same game.
    static func currentGame(gameID: String, schedule: [Game], retained: Game?) -> Game? {
        if let latest = schedule.first(where: { $0.id == gameID }) { return latest }
        if let retained, retained.id == gameID { return retained }
        return nil
    }

    /// Other games (schedule order) that currently have at least one match.
    static func otherGames(schedule: [Game], excluding gameID: String?, matches: (String) -> GameMatches?) -> [Game] {
        schedule.filter { game in
            game.id != gameID && (matches(game.id)?.streamCount ?? 0) > 0
        }
    }

    /// A game's streams for the picker, each channel once: Broadcast → Guide → Name.
    static func choices(_ matches: GameMatches) -> [StreamMatch] {
        var seen = Set<ChannelID>()
        return MatchKind.allCases.flatMap(matches.list).filter { seen.insert($0.id).inserted }
    }

    /// Fresh matches win; an aged-out or empty list falls back to the tile's remaining queue; otherwise empty.
    static func content(matches: GameMatches?, fallback: PlaybackRequest?) -> Content {
        if (matches?.streamCount ?? 0) > 0 { return .matches }
        if let fallback, !fallback.queue.loadableRemainingCandidates.isEmpty { return .fallback }
        return .empty
    }

    /// A new forward-only request seeded from `request`'s remaining candidates, starting at `channelID`.
    /// It is built from validated, loadable candidates only, and can only reach channels the request still holds, so a pruned or disabled source cannot reappear.
    static func fallbackRequest(_ request: PlaybackRequest, selecting channelID: ChannelID) -> PlaybackRequest? {
        let remaining = request.queue.loadableRemainingCandidates
        guard let queue = PlaybackQueue(candidates: remaining, selected: channelID) else { return nil }
        return PlaybackRequest(game: request.game, kind: request.kind, queue: queue)
    }

    /// Channels held by tiles other than `tileID` (every tile when nil, for an add); those cannot be chosen again.
    static func occupiedChannels(_ tiles: [(id: UUID, channel: ChannelID)], excluding tileID: UUID?) -> Set<ChannelID> {
        Set(tiles.filter { $0.id != tileID }.map(\.channel))
    }
}
