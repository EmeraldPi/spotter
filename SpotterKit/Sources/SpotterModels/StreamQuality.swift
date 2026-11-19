/// Ranking used by matching (Phase 3) to prefer higher-quality channels.
public enum StreamQuality: Int, Codable, Sendable, Hashable, Comparable {
    case sd = 0
    case unknown = 1
    case hd = 2
    case fhd = 3
    case uhd = 4

    public static func < (lhs: StreamQuality, rhs: StreamQuality) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
