import Foundation
import SpotterModels

/// One source's synced metadata: `id` and `addedAt` plus an independent last-writer-wins register per field.
/// There is no status, secret or guide URL field here, by construction.
///
/// Validation lives in THIS type, so a record is clean by construction whatever path built it:
/// - the server is `nil` or an origin-only http(s) URL with a host (scheme, host, port); anything else THROWS
///   from the public initializer and from decoding (a document skips such a record);
/// - a URL-shaped name is stored as `""` (field-scoped: the rest of the record is kept);
/// - an email- or URL-shaped username is stored as `nil` (field-scoped).
/// Every stored property is immutable, and module code only recombines registers of records that were already
/// validated (merge, field adoption), so merge needs no validation and stays a pure, associative join.
public struct SourceSyncRecord: Codable, Sendable, Equatable {
    public let id: SourceID
    public let addedAt: Date
    public let name: LWWRegister<String>
    public let kind: LWWRegister<SourceKind>
    public let xtreamServer: LWWRegister<URL?>
    public let xtreamUsername: LWWRegister<String?>
    public let hasGuideOverride: LWWRegister<Bool>
    public let isEnabled: LWWRegister<Bool>

    /// Validating initializer: throws `SourceSyncRecordError.serverNotOrigin` for a server that is not origin-only
    /// http(s) with a host; sanitizes the name and username field-scoped (stamps kept).
    public init(
        id: SourceID, addedAt: Date,
        name: LWWRegister<String>, kind: LWWRegister<SourceKind>,
        xtreamServer: LWWRegister<URL?>, xtreamUsername: LWWRegister<String?>,
        hasGuideOverride: LWWRegister<Bool>, isEnabled: LWWRegister<Bool>
    ) throws {
        guard Self.isOriginOnly(xtreamServer.value) else { throw SourceSyncRecordError.serverNotOrigin }
        self.init(
            validated: id, addedAt: addedAt,
            name: LWWRegister(value: Self.safeName(name.value), stamp: name.stamp), kind: kind,
            xtreamServer: xtreamServer,
            xtreamUsername: LWWRegister(value: Self.safeUsername(xtreamUsername.value), stamp: xtreamUsername.stamp),
            hasGuideOverride: hasGuideOverride, isEnabled: isEnabled)
    }

    /// The wire form of a local `Source`, every field written at `stamp`: the server is reduced to its origin
    /// (a non-http(s) or hostless server becomes `nil`), the name and username are sanitized. Never fails.
    init(projecting source: Source, stamp: SyncStamp) {
        self.init(
            validated: source.id, addedAt: source.addedAt,
            name: LWWRegister(value: Self.safeName(source.name), stamp: stamp),
            kind: LWWRegister(value: source.kind, stamp: stamp),
            xtreamServer: LWWRegister(value: Self.origin(of: source.xtreamServer), stamp: stamp),
            xtreamUsername: LWWRegister(value: Self.safeUsername(source.xtreamUsername), stamp: stamp),
            hasGuideOverride: LWWRegister(value: source.hasGuideOverride, stamp: stamp),
            isEnabled: LWWRegister(value: source.isEnabled, stamp: stamp))
    }

    /// Stores already-validated registers. Private: only the validating paths above and the recombination of
    /// validated records below reach it.
    private init(
        validated id: SourceID, addedAt: Date,
        name: LWWRegister<String>, kind: LWWRegister<SourceKind>,
        xtreamServer: LWWRegister<URL?>, xtreamUsername: LWWRegister<String?>,
        hasGuideOverride: LWWRegister<Bool>, isEnabled: LWWRegister<Bool>
    ) {
        self.id = id
        self.addedAt = addedAt
        self.name = name
        self.kind = kind
        self.xtreamServer = xtreamServer
        self.xtreamUsername = xtreamUsername
        self.hasGuideOverride = hasGuideOverride
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, addedAt, name, kind, xtreamServer, xtreamUsername, hasGuideOverride, isEnabled
    }

    /// Decodes through the validating initializer: an invalid server throws (the document skips the record).
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: try c.decode(SourceID.self, forKey: .id),
            addedAt: try c.decode(Date.self, forKey: .addedAt),
            name: try c.decode(LWWRegister<String>.self, forKey: .name),
            kind: try c.decode(LWWRegister<SourceKind>.self, forKey: .kind),
            xtreamServer: try c.decode(LWWRegister<URL?>.self, forKey: .xtreamServer),
            xtreamUsername: try c.decode(LWWRegister<String?>.self, forKey: .xtreamUsername),
            hasGuideOverride: try c.decode(LWWRegister<Bool>.self, forKey: .hasGuideOverride),
            isEnabled: try c.decode(LWWRegister<Bool>.self, forKey: .isEnabled))
    }

    /// The newest stamp of any field: a tombstone removes the record only when strictly newer than this.
    public var latestStamp: SyncStamp {
        [name.stamp, kind.stamp, xtreamServer.stamp, xtreamUsername.stamp, hasGuideOverride.stamp, isEnabled.stamp]
            .max()!
    }

    /// The local `Source` this record projects to (no status; secrets are never part of it).
    public var source: Source {
        Source(
            id: id, name: name.value, kind: kind.value, xtreamServer: xtreamServer.value,
            xtreamUsername: xtreamUsername.value, hasGuideOverride: hasGuideOverride.value,
            isEnabled: isEnabled.value, addedAt: addedAt)
    }

    /// Field-wise last-writer-wins; `addedAt` keeps the earliest value (commutative, associative, idempotent).
    /// Each merged register is one of the two validated inputs' registers, so the result is valid.
    public func merged(with other: SourceSyncRecord) -> SourceSyncRecord {
        guard id == other.id else { return self }
        return SourceSyncRecord(
            validated: id, addedAt: min(addedAt, other.addedAt),
            name: name.merged(with: other.name),
            kind: kind.merged(with: other.kind),
            xtreamServer: xtreamServer.merged(with: other.xtreamServer),
            xtreamUsername: xtreamUsername.merged(with: other.xtreamUsername),
            hasGuideOverride: hasGuideOverride.merged(with: other.hasGuideOverride),
            isEnabled: isEnabled.merged(with: other.isEnabled))
    }

    /// This record with the flagged fields' registers taken from `other` (same ID; both already validated).
    func adopting(
        _ other: SourceSyncRecord, name takeName: Bool = false, kind takeKind: Bool = false,
        server takeServer: Bool = false, username takeUsername: Bool = false,
        guideOverride takeOverride: Bool = false, enabled takeEnabled: Bool = false
    ) -> SourceSyncRecord {
        guard id == other.id else { return self }
        return SourceSyncRecord(
            validated: id, addedAt: addedAt,
            name: takeName ? other.name : name,
            kind: takeKind ? other.kind : kind,
            xtreamServer: takeServer ? other.xtreamServer : xtreamServer,
            xtreamUsername: takeUsername ? other.xtreamUsername : xtreamUsername,
            hasGuideOverride: takeOverride ? other.hasGuideOverride : hasGuideOverride,
            isEnabled: takeEnabled ? other.isEnabled : isEnabled)
    }

    // MARK: Field rules (the only copy)

    /// scheme + host + port, or `nil` when the URL is not http(s) with a host. Path, query, fragment and
    /// userinfo are dropped.
    static func origin(of url: URL?) -> URL? {
        guard let url, let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty else { return nil }
        var out = URLComponents()
        out.scheme = scheme
        out.host = host
        out.port = c.port
        return out.url
    }

    /// `nil`, or exactly the origin form an honest writer emits.
    static func isOriginOnly(_ url: URL?) -> Bool {
        guard let url else { return true }
        return origin(of: url) == url
    }

    static func isSafeText(_ text: String) -> Bool {
        !text.contains("://")
    }

    static func isSafeUsername(_ text: String) -> Bool {
        isSafeText(text) && !text.contains("@")
    }

    static func safeName(_ name: String) -> String {
        isSafeText(name) ? name : ""
    }

    static func safeUsername(_ username: String?) -> String? {
        username.flatMap { isSafeUsername($0) ? $0 : nil }
    }
}
