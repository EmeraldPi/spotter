public struct Broadcast: Codable, Sendable, Hashable {
    public let name: String
    public let shortName: String
    public let callLetters: String?
    public let slug: String?
    public let medium: BroadcastMedium
    public let isNational: Bool
    public let priority: Int

    public init(
        name: String, shortName: String, callLetters: String?, slug: String?, medium: BroadcastMedium,
        isNational: Bool, priority: Int
    ) {
        self.name = name
        self.shortName = shortName
        self.callLetters = callLetters
        self.slug = slug
        self.medium = medium
        self.isNational = isNational
        self.priority = priority
    }
}
