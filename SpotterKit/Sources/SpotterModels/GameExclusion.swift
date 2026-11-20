import Foundation

/// The user removed a channel from one game's matches.
public struct GameExclusion: Codable, Sendable, Hashable {
    public let gameID: String
    public let channelID: ChannelID
    public let createdAt: Date

    public init(gameID: String, channelID: ChannelID, createdAt: Date) {
        self.gameID = gameID
        self.channelID = channelID
        self.createdAt = createdAt
    }
}
