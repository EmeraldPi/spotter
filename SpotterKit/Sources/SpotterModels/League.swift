public struct League: Identifiable, Codable, Sendable, Hashable {
    /// `"\(sport.rawValue)/\(slug)"`
    public let id: String
    public let sport: Sport
    public let slug: String
    public let name: String
    public let abbreviation: String

    public init(id: String, sport: Sport, slug: String, name: String, abbreviation: String) {
        self.id = id
        self.sport = sport
        self.slug = slug
        self.name = name
        self.abbreviation = abbreviation
    }
}
