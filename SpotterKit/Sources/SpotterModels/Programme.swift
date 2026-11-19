import Foundation

public struct Programme: Codable, Sendable, Hashable {
    public let guideChannelID: String
    public let start: Date
    public let stop: Date
    public let title: String
    public let subtitle: String?
    public let summary: String?
    public let categories: [String]

    public init(
        guideChannelID: String,
        start: Date,
        stop: Date,
        title: String,
        subtitle: String? = nil,
        summary: String? = nil,
        categories: [String] = []
    ) {
        self.guideChannelID = guideChannelID
        self.start = start
        self.stop = stop
        self.title = title
        self.subtitle = subtitle
        self.summary = summary
        self.categories = categories
    }
}
