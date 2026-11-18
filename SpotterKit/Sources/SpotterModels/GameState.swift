/// Mapped from ESPN `pre` / `in` / `post`; anything else is `.unknown`.
public enum GameState: String, Codable, Sendable, Hashable {
    case scheduled, live, final, unknown

    public init(espnState: String?) {
        switch espnState?.lowercased() {
        case "pre": self = .scheduled
        case "in": self = .live
        case "post": self = .final
        default: self = .unknown
        }
    }
}
