/// Which list a stream match belongs to. Declaration order is display order.
public enum MatchKind: String, Codable, Sendable, Hashable, CaseIterable {
    case broadcast, guide, name
}
