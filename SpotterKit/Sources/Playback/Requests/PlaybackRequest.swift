import Foundation
import SpotterModels

/// A request to play a channel, optionally on behalf of a game. Memory-only and never logged.
public struct PlaybackRequest: Identifiable, Sendable {
    public let id: UUID
    public let game: Game?
    public let kind: MatchKind
    public var queue: PlaybackQueue

    public init(game: Game?, kind: MatchKind, queue: PlaybackQueue) {
        self.id = UUID()
        self.game = game
        self.kind = kind
        self.queue = queue
    }

    /// Starts the first match of the first non-empty kind (Broadcast → Guide → Name, National before Local).
    public static func watch(game: Game, matches: GameMatches) -> PlaybackRequest? {
        guard let kind = matches.firstNonEmptyKind, let first = matches.list(kind).first else { return nil }
        return selected(game: game, match: first, matches: matches)
    }

    /// Starts at `match` and continues through the rest of its list. A match that vanished during a rematch
    /// is seeded at the front.
    public static func selected(game: Game, match: StreamMatch, matches: GameMatches) -> PlaybackRequest {
        var list = match.basis == .sport ? matches.tennisChannels : matches.list(match.kind)
        if !list.contains(where: { $0.id == match.id }) { list.insert(match, at: 0) }
        let candidates = list.map { PlaybackCandidate(channel: $0.channel, sourceName: $0.sourceName) }
        // `match` is always in `list`, so the queue always exists.
        let queue = PlaybackQueue(candidates: candidates, selected: match.id)!
        return PlaybackRequest(game: game, kind: match.kind, queue: queue)
    }
}
