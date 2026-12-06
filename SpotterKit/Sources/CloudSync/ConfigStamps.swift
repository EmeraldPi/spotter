import Foundation
import Storage

/// The connection-field stamps of a source's synced metadata: the stamp of the `xtreamServer` register and of
/// the `xtreamUsername` register. A secret record carries the pair it was uploaded for, and applies on another
/// device only while the CURRENT metadata still carries exactly the same pair.
///
/// These are cross-device comparable (hybrid stamps, not wall time) and any local connection edit that changes
/// the wire projection advances one of them, so a mismatch means "the connection moved since these credentials
/// were written". Names, kind-independent flags and `isEnabled` are not part of the binding.
public struct ConfigStamps: Codable, Sendable, Equatable, Hashable {
    public let server: SyncStamp
    public let username: SyncStamp

    public init(server: SyncStamp, username: SyncStamp) {
        self.server = server
        self.username = username
    }

    public init(_ record: SourceSyncRecord) {
        self.init(server: record.xtreamServer.stamp, username: record.xtreamUsername.stamp)
    }

    /// True for the pair of a record the engine seeded without reading the cloud: both stamps are the reserved
    /// seed stamp (zero millis AND zero counter). A local placeholder (made before a source has a synced record)
    /// also has zero millis but always a non-zero counter, so the two never coincide. Seeded pairs are real,
    /// uploadable bindings; they are NOT placeholders.
    public var isSeed: Bool {
        server.millis == 0 && server.counter == 0 && username.millis == 0 && username.counter == 0
    }

    /// The opaque revision `CredentialBinding` compares: the canonical encoding of the pair.
    public var revision: CredentialBinding.Revision {
        String(decoding: (try? SyncCoding.encode(self)) ?? Data(), as: UTF8.self)
    }
}
