/// What ties a guide or name match to its game, strongest first.
public enum MatchBasis: Sendable, Hashable {
    /// The text names both teams or players (also used for broadcast matches).
    case teams
    /// The text names only the tournament, so the stream may show another of its matches.
    case tournament
    /// The channel only belongs to the game's sport.
    case sport
}
