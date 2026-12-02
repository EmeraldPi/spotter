import Foundation
import SpotterModels

/// One source's secret record: a live payload or a tombstone, the config stamps it belongs to, and its
/// last-writer-wins stamp. One record per source, in the default zone of the private database.
public struct SecretRecord: Sendable, Equatable {
    public static let recordType = "SpotterSourceSecret"

    public enum DecodingFailure: Error, Equatable, Sendable { case corrupt }

    public let sourceID: SourceID
    /// `nil` exactly for a tombstone.
    public let payload: SecretPayload?
    /// The connection stamps the credentials were written for (a tombstone: the pair it deletes, if known).
    public let configStamps: ConfigStamps?
    public let stamp: SyncStamp

    public var isDeleted: Bool { payload == nil }

    public static func live(
        sourceID: SourceID, payload: SecretPayload, configStamps: ConfigStamps, stamp: SyncStamp
    ) -> SecretRecord {
        SecretRecord(sourceID: sourceID, payload: payload, configStamps: configStamps, stamp: stamp)
    }

    /// A tombstone CARRIES the connection pair of the source it deletes, so a receiver removes its credentials
    /// only when its own live source still has exactly that pair (or has no such source at all). `nil` means the
    /// writer knew no pair; such a tombstone can only remove credentials of a source that no longer exists.
    public static func tombstone(sourceID: SourceID, configStamps: ConfigStamps? = nil, stamp: SyncStamp) -> SecretRecord {
        SecretRecord(sourceID: sourceID, payload: nil, configStamps: configStamps, stamp: stamp)
    }

    private init(sourceID: SourceID, payload: SecretPayload?, configStamps: ConfigStamps?, stamp: SyncStamp) {
        self.sourceID = sourceID
        self.payload = payload
        self.configStamps = configStamps
        self.stamp = stamp
    }

    public func fields() throws -> SecretRecordFields {
        SecretRecordFields(
            sourceID: sourceID.rawValue.uuidString,
            configStamp: try configStamps.map { try SyncCoding.encode($0) } ?? Data(),
            stamp: try SyncCoding.encode(stamp),
            deleted: isDeleted ? 1 : 0,
            encryptedPayload: try payload.map { try SyncCoding.encode($0) } ?? Data())
    }

    public init(fields: SecretRecordFields) throws {
        guard let uuid = UUID(uuidString: fields.sourceID) else { throw DecodingFailure.corrupt }
        let stamp = try SyncCoding.decode(SyncStamp.self, from: fields.stamp)
        switch fields.deleted {
        case 1:
            self.init(
                sourceID: SourceID(rawValue: uuid), payload: nil,
                configStamps: fields.configStamp.isEmpty ? nil : try SyncCoding.decode(ConfigStamps.self, from: fields.configStamp),
                stamp: stamp)
        case 0:
            guard !fields.configStamp.isEmpty, !fields.encryptedPayload.isEmpty else { throw DecodingFailure.corrupt }
            self.init(
                sourceID: SourceID(rawValue: uuid),
                payload: try SyncCoding.decode(SecretPayload.self, from: fields.encryptedPayload),
                configStamps: try SyncCoding.decode(ConfigStamps.self, from: fields.configStamp), stamp: stamp)
        default:
            throw DecodingFailure.corrupt
        }
    }
}
