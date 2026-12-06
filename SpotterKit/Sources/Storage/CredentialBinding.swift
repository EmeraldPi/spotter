import Foundation
import SpotterModels

/// The config-to-credential gate. No provider request may be issued for a source unless `mayRequest(sourceID:)`.
///
/// Two revisions are tracked per source, both opaque strings (CloudSync derives them from the server and
/// username stamps of the synced metadata, `ConfigStamps.revision`):
/// - `config`: the connection-field revision of the CURRENT local metadata (what the source now points at);
/// - `credential`: the connection-field revision the stored secrets were written or applied for.
///
/// Each side also carries a LOCAL fencing generation. Every `setConfig` issues a new, never-reused generation for
/// the source, even when the revision is unchanged (a path-only server edit or an email-username edit leaves the
/// synced stamps alone). `setCredential` binds the credential to the generation current at that moment. A request
/// is allowed only when the revisions AND the generations are EQUAL (both absent counts as equal: a source this
/// gate does not track, for example one that was never synced). So any connection change, visible in the stamps or
/// not, blocks requests until credentials are committed for it again.
///
/// CONTRACT for the SourcesStore wiring (Task 8): every connection-field commit (server, username, kind, M3U
/// URL) MUST call `setConfig` for that source, even with sync OFF and even when the synced stamps do not move;
/// the commit sets `credential` only when it also wrote the secrets in the same commit. The gate is checked before
/// every refresh, validation or forced load. Names are not connection fields.
///
/// The value is `Codable` so it is persisted next to the sync state. Losing it fails closed: config present and
/// credential absent blocks until the credentials are applied again. Data written before the generations existed
/// decodes with none, which still compares equal (absent == absent).
public struct CredentialBinding: Sendable, Equatable, Codable {
    public typealias Revision = String

    public private(set) var config: [SourceID: Revision]
    public private(set) var credential: [SourceID: Revision]
    public private(set) var configGeneration: [SourceID: Int]
    public private(set) var credentialGeneration: [SourceID: Int]
    private var nextGeneration: Int

    public init(config: [SourceID: Revision] = [:], credential: [SourceID: Revision] = [:]) {
        self.config = config
        self.credential = credential
        self.configGeneration = [:]
        self.credentialGeneration = [:]
        self.nextGeneration = 1
    }

    /// Records the current connection revision and issues a new fencing generation (`nil` forgets the source's
    /// config side and its generation).
    public mutating func setConfig(_ revision: Revision?, for id: SourceID) {
        config[id] = revision
        if revision == nil {
            configGeneration[id] = nil
        } else {
            configGeneration[id] = nextGeneration
            nextGeneration += 1
        }
    }

    /// Binds the stored credentials to `revision` AND to the current fencing generation.
    public mutating func setCredential(_ revision: Revision?, for id: SourceID) {
        credential[id] = revision
        credentialGeneration[id] = configGeneration[id]
    }

    /// Explicitly blocks requests for the source until credentials are committed again (`setCredential`): used when
    /// the stored secrets may no longer match any committed state.
    public mutating func invalidate(_ id: SourceID) {
        credential[id] = nil
        credentialGeneration[id] = Self.invalidGeneration
    }

    /// Never issued by `setConfig`, so it never equals a config generation (nor an absent one).
    static let invalidGeneration = -1

    public mutating func remove(_ id: SourceID) {
        config[id] = nil
        credential[id] = nil
        configGeneration[id] = nil
        credentialGeneration[id] = nil
    }

    /// True when a connection revision is known for the source but credentials were NEVER bound to any revision on this
    /// device and were not explicitly invalidated: the state a source is in when its first sync pair arrived while its
    /// locally stored credentials predate sync. (An invalidated source has the never-issued generation; a source that
    /// was bound once keeps its old credential revision, so a later connection change is NOT this state.)
    public func isNeverBound(_ id: SourceID) -> Bool {
        config[id] != nil && credential[id] == nil && credentialGeneration[id] == nil
    }

    public func mayRequest(sourceID id: SourceID) -> Bool {
        config[id] == credential[id] && configGeneration[id] == credentialGeneration[id]
    }

    private enum CodingKeys: String, CodingKey {
        case config, credential, configGeneration, credentialGeneration, nextGeneration
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        config = try c.decode([SourceID: Revision].self, forKey: .config)
        credential = try c.decode([SourceID: Revision].self, forKey: .credential)
        configGeneration = try c.decodeIfPresent([SourceID: Int].self, forKey: .configGeneration) ?? [:]
        credentialGeneration = try c.decodeIfPresent([SourceID: Int].self, forKey: .credentialGeneration) ?? [:]
        let highest = (configGeneration.values.max() ?? 0)
        nextGeneration = max(try c.decodeIfPresent(Int.self, forKey: .nextGeneration) ?? 1, highest + 1)
    }
}
