import Foundation

/// The one place that decides how long ESPN's "in progress" state is believed.
///
/// A cached game can stay `.live` long after it ended (its league's query kept failing, so the cache covered it).
/// Expiry only changes how a game is *interpreted*; stored games are never rewritten. A game is live iff its raw
/// state is `.live` **and** `now < startDate + maximumAge(for: sport)`; at exactly the cutoff it is not live.
public enum LiveGameValidity {
    /// Age ceiling measured from `Game.startDate`. Each value allows the longest realistic game plus delay margin.
    public static func maximumAge(for sport: Sport) -> Duration {
        switch sport {
        case .soccer: .seconds(4 * 3600)
        case .basketball: .seconds(5 * 3600)
        case .baseball: .seconds(6 * 3600)
        case .football: .seconds(6 * 3600)
        case .hockey: .seconds(6 * 3600)
        case .tennis: .seconds(8 * 3600)
        case .mma: .seconds(9 * 3600)
        }
    }

    public static func isLive(_ game: Game, at now: Date) -> Bool {
        guard game.status.state == .live else { return false }
        let components = maximumAge(for: game.league.sport).components
        let ceiling = TimeInterval(components.seconds)
        return now < game.startDate.addingTimeInterval(ceiling)
    }
}
