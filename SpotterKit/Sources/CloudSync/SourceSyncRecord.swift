import Foundation
import SpotterModels

/// One source's synced metadata: `id` and `addedAt` plus an independent last-writer-wins register per field.
/// There is no status, secret, URL-with-credentials or guide URL here, by construction; the init and decoding
/// reduce every value to its wire-safe form (`SourceSyncProjection`).
public struct SourceSyncRecord: Codable, Sendable, Equatable {
    public let id: SourceID
    public var addedAt: Date
    public var name: LWWRegister<String>
    public var kind: LWWRegister<SourceKind>
    public var xtreamServer: LWWRegister<URL?>
    public var xtreamUsername: LWWRegister<String?>
    public var hasGuideOverride: LWWRegister<Bool>
    public var isEnabled: LWWRegister<Bool>

    public init(
        id: SourceID, addedAt: Date,
        name: LWWRegister<String>, kind: LWWRegister<SourceKind>,
        xtreamServer: LWWRegister<URL?>, xtreamUsername: LWWRegister<String?>,
        hasGuideOverride: LWWRegister<Bool>, isEnabled: LWWRegister<Bool>
    ) {
        self.id = id
        self.addedAt = addedAt
        self.name = LWWRegister(value: SourceSyncProjection.sanitizedName(name.value), stamp: name.stamp)
        self.kind = kind
        self.xtreamServer = LWWRegister(
            value: SourceSyncProjection.sanitizedServer(xtreamServer.value), stamp: xtreamServer.stamp)
        self.xtreamUsername = LWWRegister(
            value: SourceSyncProjection.sanitizedUsername(xtreamUsername.value), stamp: xtreamUsername.stamp)
        self.hasGuideOverride = hasGuideOverride
        self.isEnabled = isEnabled
    }

    /// Every field written at `stamp`. Use `SourceSyncProjection.record(from:stamp:)` to also refuse unsafe sources.
    init(source: Source, stamp: SyncStamp) {
        self.init(
            id: source.id, addedAt: source.addedAt,
            name: LWWRegister(value: source.name, stamp: stamp),
            kind: LWWRegister(value: source.kind, stamp: stamp),
            xtreamServer: LWWRegister(value: source.xtreamServer, stamp: stamp),
            xtreamUsername: LWWRegister(value: source.xtreamUsername, stamp: stamp),
            hasGuideOverride: LWWRegister(value: source.hasGuideOverride, stamp: stamp),
            isEnabled: LWWRegister(value: source.isEnabled, stamp: stamp))
    }

    private enum CodingKeys: String, CodingKey {
        case id, addedAt, name, kind, xtreamServer, xtreamUsername, hasGuideOverride, isEnabled
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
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
    public func merged(with other: SourceSyncRecord) -> SourceSyncRecord {
        guard id == other.id else { return self }
        return SourceSyncRecord(
            id: id, addedAt: min(addedAt, other.addedAt),
            name: name.merged(with: other.name),
            kind: kind.merged(with: other.kind),
            xtreamServer: xtreamServer.merged(with: other.xtreamServer),
            xtreamUsername: xtreamUsername.merged(with: other.xtreamUsername),
            hasGuideOverride: hasGuideOverride.merged(with: other.hasGuideOverride),
            isEnabled: isEnabled.merged(with: other.isEnabled))
    }
}
