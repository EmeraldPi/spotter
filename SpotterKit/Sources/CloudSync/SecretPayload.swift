import Foundation
import SpotterModels
import Storage

/// What travels inside a secret record's ENCRYPTED payload field: the source's secrets plus two optional
/// supplements for the connection fields KVS holds only partially.
///
/// - `serverURL` is populated ONLY when KVS holds the server origin-only, i.e. the local http(s) server has a
///   path, query or fragment that the projection dropped. Absent otherwise.
/// - `username` is populated whenever the local source HAS one that its KVS record LACKS, whatever the reason
///   (email drop, URL-shape drop, any future drop). There is no shape logic here: the local source is compared
///   with its KVS projection and what KVS lacks is supplemented. A username KVS carries is never duplicated.
/// - An Xtream source with no http(s) server (nil or unprojectable) keeps its KVS record (a nil server
///   publishes no endpoint) but stays local for secrets: `make` returns `nil`, nothing is uploaded and no
///   tombstone is written (`SecretSyncService.remove(sourceID:source:)`).
///
/// All of it exists only inside the encrypted-values part of the cloud record.
public struct SecretPayload: Codable, Sendable, Equatable {
    public var secrets: SourceSecrets
    public var serverURL: URL?
    public var username: String?

    public init(secrets: SourceSecrets, serverURL: URL? = nil, username: String? = nil) {
        self.secrets = secrets
        self.serverURL = serverURL
        self.username = username
    }

    /// `true` for an Xtream source KVS cannot represent (no http(s) server with a host). Such a source has no
    /// CloudKit payload either.
    public static func staysLocal(_ source: Source) -> Bool {
        source.kind == .xtream && SourceSyncRecord.origin(of: source.xtreamServer) == nil
    }

    public static func make(secrets: SourceSecrets, source: Source) -> SecretPayload? {
        guard !staysLocal(source) else { return nil }
        var payload = SecretPayload(secrets: secrets)
        if let server = source.xtreamServer, let origin = SourceSyncRecord.origin(of: server), origin != server {
            payload.serverURL = server
        }
        let kvs = SourceSyncProjection.record(from: source, stamp: SyncStamp(millis: 0, counter: 0, device: DeviceID.new()))
        if let username = source.xtreamUsername, kvs.xtreamUsername.value == nil {
            payload.username = username
        }
        return payload
    }

    /// `source` with the supplements applied to the fields it is MISSING, never over a value it already has:
    /// the server is filled only when the local server is exactly the origin the supplement reduces to (what KVS
    /// delivered); the username only when there is none. Used for records no newer than what was already
    /// applied. Call it only under a matching binding.
    public func filling(_ source: Source) -> Source {
        var result = source
        if let serverURL, result.xtreamServer == SourceSyncRecord.origin(of: serverURL) {
            result.xtreamServer = serverURL
        }
        if let username, result.xtreamUsername == nil {
            result.xtreamUsername = username
        }
        return result
    }

    /// `source` with the WHOLE connection this NEWER record was written for: the full server (the supplement,
    /// else the KVS origin) and the username (the supplement, else KVS's). A newer password is never installed
    /// under an older endpoint, which a same-origin path edit would otherwise allow because it leaves the KVS
    /// stamps unchanged. Call it only under a matching binding, together with the secrets write.
    public func adopting(_ source: Source, kvs: SourceSyncRecord) -> Source {
        var result = source
        result.xtreamServer = serverURL ?? kvs.xtreamServer.value
        result.xtreamUsername = username ?? kvs.xtreamUsername.value
        return result
    }
}
