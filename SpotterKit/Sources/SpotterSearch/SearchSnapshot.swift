import Matching
import SpotterModels

/// Immutable local search input. Retains copy-on-write game and channel arrays plus source labels and priority;
/// never programme data. Construction touches sources only, never individual channels.
public struct SearchSnapshot: Sendable {
    /// One source's searchable channels, in playlist order.
    struct Source: Sendable {
        let name: String
        let order: Int
        let channels: [Channel]
    }

    public let games: [Game]
    public let revision: Int
    /// In source-priority order (stable for equal priorities).
    let sources: [Source]

    public init(games: [Game], sources: [SourceContent], revision: Int) {
        self.games = games
        self.revision = revision
        self.sources = sources.enumerated()
            .sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }
            .map { Source(name: $0.element.sourceName, order: $0.element.order, channels: $0.element.channels) }
    }
}
