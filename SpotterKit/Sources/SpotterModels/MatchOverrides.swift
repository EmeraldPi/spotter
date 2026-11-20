import Foundation

public struct MatchOverrides: Codable, Sendable, Hashable {
    public var pins: [NetworkPin]
    public var exclusions: [GameExclusion]

    public init(pins: [NetworkPin] = [], exclusions: [GameExclusion] = []) {
        self.pins = pins
        self.exclusions = exclusions
    }

    private enum CodingKeys: String, CodingKey { case pins, exclusions }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pins = try container.decodeIfPresent([NetworkPin].self, forKey: .pins) ?? []
        exclusions = try container.decodeIfPresent([GameExclusion].self, forKey: .exclusions) ?? []
    }

    /// Replaces any pin for `(networkKey, sourceID)`.
    public mutating func pin(_ channelID: ChannelID, sourceID: SourceID, networkKey: String) {
        unpin(networkKey: networkKey, sourceID: sourceID)
        pins.append(NetworkPin(networkKey: networkKey, sourceID: sourceID, channelID: channelID))
    }

    public mutating func unpin(networkKey: String, sourceID: SourceID) {
        pins.removeAll { $0.networkKey == networkKey && $0.sourceID == sourceID }
    }

    /// Idempotent.
    public mutating func exclude(_ channelID: ChannelID, gameID: String, now: Date) {
        guard !isExcluded(channelID, gameID: gameID) else { return }
        exclusions.append(GameExclusion(gameID: gameID, channelID: channelID, createdAt: now))
    }

    public mutating func pruneExclusions(before cutoff: Date) {
        exclusions.removeAll { $0.createdAt < cutoff }
    }

    public func pinnedChannel(networkKey: String, sourceID: SourceID) -> ChannelID? {
        pins.first { $0.networkKey == networkKey && $0.sourceID == sourceID }?.channelID
    }

    public func isExcluded(_ channelID: ChannelID, gameID: String) -> Bool {
        exclusions.contains { $0.gameID == gameID && $0.channelID == channelID }
    }
}
