import Foundation

public struct Competitor: Codable, Sendable, Hashable {
    public let key: TeamKey
    public let displayName: String
    public let shortName: String
    public let abbreviation: String
    public let location: String?
    public let colorHex: String?
    public let alternateColorHex: String?
    public let logoURL: URL?
    public let logoDarkURL: URL?
    public let score: String?
    public let isHome: Bool

    public init(
        key: TeamKey, displayName: String, shortName: String, abbreviation: String, location: String?,
        colorHex: String?, alternateColorHex: String?, logoURL: URL?, logoDarkURL: URL?, score: String?,
        isHome: Bool
    ) {
        self.key = key
        self.displayName = displayName
        self.shortName = shortName
        self.abbreviation = abbreviation
        self.location = location
        self.colorHex = colorHex
        self.alternateColorHex = alternateColorHex
        self.logoURL = logoURL
        self.logoDarkURL = logoDarkURL
        self.score = score
        self.isHome = isHome
    }
}
