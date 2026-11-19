import Foundation

public struct SourceStatus: Codable, Sendable, Hashable {
    public var channelCount: Int
    public var linkedChannelCount: Int
    public var programmeCount: Int
    public var channelsRefreshedAt: Date?
    public var guideRefreshedAt: Date?
    public var channelsProblem: SourceProblem?
    public var guideProblem: SourceProblem?
    public var accountExpiresAt: Date?
    public var maxConnections: Int?

    public init(
        channelCount: Int = 0,
        linkedChannelCount: Int = 0,
        programmeCount: Int = 0,
        channelsRefreshedAt: Date? = nil,
        guideRefreshedAt: Date? = nil,
        channelsProblem: SourceProblem? = nil,
        guideProblem: SourceProblem? = nil,
        accountExpiresAt: Date? = nil,
        maxConnections: Int? = nil
    ) {
        self.channelCount = channelCount
        self.linkedChannelCount = linkedChannelCount
        self.programmeCount = programmeCount
        self.channelsRefreshedAt = channelsRefreshedAt
        self.guideRefreshedAt = guideRefreshedAt
        self.channelsProblem = channelsProblem
        self.guideProblem = guideProblem
        self.accountExpiresAt = accountExpiresAt
        self.maxConnections = maxConnections
    }

    public static let empty = SourceStatus()
}
