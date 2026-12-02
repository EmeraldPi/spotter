import Foundation
import SpotterModels
import Storage

/// What travels inside a secret record's ENCRYPTED payload field: the source's secrets plus two optional
/// supplements for the connection fields KVS holds only partially.
///
/// - `serverURL` is populated ONLY when KVS holds the server origin-only, i.e. the local http(s) server has a
///   path, query or fragment that the projection dropped. Absent otherwise.
/// - `username` is populated ONLY for an email-shaped username, which KVS drops. Other usernames travel in KVS
///   and are never duplicated here.
/// - A source whose connection KVS cannot represent at all (an Xtream source whose server is missing or not
///   http(s) with a host) stays fully local: `make` returns `nil` and nothing is uploaded.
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
        if let username = source.xtreamUsername, username.contains("@"),
           SourceSyncRecord.safeUsername(username) == nil {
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
