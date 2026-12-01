import Foundation
import SpotterModels

/// The identity of one pin: a network within one source. The pinned channel is the element stored under it.
///
/// Validated at the type: the initializer and decoding throw for an empty, over-long or URL-shaped network key,
/// so no unvalidated key exists to merge or encode. (The pinned channel element is validated where it enters the
/// document: seeding, recording, joining and decoding.)
public struct PinKey: Codable, Hashable, Sendable {
    public let networkKey: String
    public let sourceID: SourceID

    public init(networkKey: String, sourceID: SourceID) throws {
        guard OverridesSyncError.isValid(identifier: networkKey) else { throw OverridesSyncError.invalidIdentifier }
        self.networkKey = networkKey
        self.sourceID = sourceID
    }

    private enum CodingKeys: String, CodingKey { case networkKey, sourceID }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            networkKey: try c.decode(String.self, forKey: .networkKey),
            sourceID: try c.decode(SourceID.self, forKey: .sourceID))
    }
}
