public struct FavoriteTeam: Identifiable, Codable, Sendable, Hashable {
    public let key: TeamKey
    public let displayName: String
    public let abbreviation: String

    public var id: TeamKey { key }

    public init(key: TeamKey, displayName: String, abbreviation: String) {
        self.key = key
        self.displayName = displayName
        self.abbreviation = abbreviation
    }
}
