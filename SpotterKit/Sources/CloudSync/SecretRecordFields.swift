import Foundation

/// The wire form of one `SpotterSourceSecret` record, split by protection class.
///
/// Plain fields are what a CloudKit query or index can see; `encryptedPayload` must only ever be written through
/// the encrypted-values API of the cloud record, never as a plain field, so it is neither queryable nor readable by the index.
/// `CloudKitSecretsTransport` is the only code that maps these onto a cloud record.
public struct SecretRecordFields: Sendable, Equatable {
    /// Plain field names (no secret in any of them). `sourceID` is the queryable index.
    public static let plainKeys = ["sourceID", "configStamp", "stamp", "deleted"]
    /// Fields that exist only in `encryptedValues`.
    public static let encryptedKeys = ["payload"]

    public var sourceID: String
    /// Encoded `ConfigStamps`; empty for a tombstone written without one.
    public var configStamp: Data
    /// Encoded `SyncStamp`: the record's last-writer-wins stamp.
    public var stamp: Data
    /// 1 for a tombstone, 0 otherwise.
    public var deleted: Int64
    /// Encoded `SecretPayload`; empty for a tombstone.
    public var encryptedPayload: Data

    public init(sourceID: String, configStamp: Data, stamp: Data, deleted: Int64, encryptedPayload: Data) {
        self.sourceID = sourceID
        self.configStamp = configStamp
        self.stamp = stamp
        self.deleted = deleted
        self.encryptedPayload = encryptedPayload
    }

    /// Everything a plain-field reader (query, index, dashboard) could see.
    public var plainBytes: Data {
        var bytes = Data(sourceID.utf8)
        bytes.append(configStamp)
        bytes.append(stamp)
        bytes.append(Data(String(deleted).utf8))
        return bytes
    }
}
