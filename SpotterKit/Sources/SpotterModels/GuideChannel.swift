import Foundation

public struct GuideChannel: Codable, Sendable, Hashable {
    public let id: String
    public let displayNames: [String]
    public let iconURL: URL?

    public init(id: String, displayNames: [String], iconURL: URL? = nil) {
        self.id = id
        self.displayNames = displayNames
        self.iconURL = iconURL
    }
}
