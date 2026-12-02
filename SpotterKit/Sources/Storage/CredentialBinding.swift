import Foundation
import SpotterModels

/// The config-to-credential gate. No provider request may be issued for a source unless `mayRequest(sourceID:)`.
///
/// Two revisions are tracked per source, both opaque strings (CloudSync derives them from the server and
/// username stamps of the synced metadata, `ConfigStamps.revision`):
/// - `config`: the connection-field revision of the CURRENT local metadata (what the source now points at);
/// - `credential`: the connection-field revision the stored secrets were written or applied for.
///
/// A request is allowed only when the two are EQUAL, including both absent (a source this gate does not track,
/// for example one that was never synced). Metadata ahead of the secret, the secret ahead of the metadata, a
/// concurrent edit, a delete and re-add, an account change and a late arrival all leave the two different, so
/// the source reads "needs login" and no request carries an old password to a new server.
///
/// CONTRACT for the SourcesStore wiring (Task 8): every connection-field commit (server, username, kind, M3U
/// URL) MUST advance `config` for that source, even with sync OFF (with sync off use a local counter); the
/// commit sets `credential` to the same revision only when it also wrote the secrets in the same commit. The
/// gate is checked before every refresh, validation or forced load.
///
/// The value is `Codable` so it is persisted next to the sync state. Losing it fails closed: config present and
/// credential absent blocks until the credentials are applied again.
public struct CredentialBinding: Sendable, Equatable, Codable {
    public typealias Revision = String

    public private(set) var config: [SourceID: Revision]
    public private(set) var credential: [SourceID: Revision]

    public init(config: [SourceID: Revision] = [:], credential: [SourceID: Revision] = [:]) {
        self.config = config
        self.credential = credential
    }

    public mutating func setConfig(_ revision: Revision?, for id: SourceID) {
        config[id] = revision
    }

    public mutating func setCredential(_ revision: Revision?, for id: SourceID) {
        credential[id] = revision
    }

    public mutating func remove(_ id: SourceID) {
        config[id] = nil
        credential[id] = nil
    }

    public func mayRequest(sourceID id: SourceID) -> Bool {
        config[id] == credential[id]
    }
}
