import Foundation
import SpotterModels

/// The identity of one game exclusion: a channel removed from one game's matches. Its `createdAt` lives beside it
/// in the document (the earliest one is kept).
///
/// Validated at the type, like `PinKey`: empty, over-long or URL-shaped identifiers throw from the initializer
/// and from decoding.
public struct ExclusionKey: Codable, Hashable, Sendable {
    public let gameID: String
    public let channelID: ChannelID

    public init(gameID: String, channelID: ChannelID) throws {
        guard OverridesSyncError.isValid(identifier: gameID), OverridesSyncError.isValid(identifier: channelID.rawValue)
        else { throw OverridesSyncError.invalidIdentifier }
        self.gameID = gameID
        self.channelID = channelID
    }

    private enum CodingKeys: String, CodingKey { case gameID, channelID }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            gameID: try c.decode(String.self, forKey: .gameID),
            channelID: try c.decode(ChannelID.self, forKey: .channelID))
    }
}
