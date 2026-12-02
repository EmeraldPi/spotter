import Foundation
import SpotterModels
import Storage

/// What travels inside a secret record's ENCRYPTED payload field: the source's secrets plus two optional
/// supplements for the connection fields the KVS projection cannot carry.
///
/// - `serverURL` is populated EXACTLY when the local Xtream server is more than its origin (it has a path, query
///   or fragment, or is not http(s)); KVS carries only the origin. Absent otherwise.
/// - `username` is populated EXACTLY when KVS drops the username (an email-shaped or URL-shaped one). Absent
///   otherwise.
///
/// Both are as protected as the password: they exist only inside the encrypted-values part of the cloud record.
public struct SecretPayload: Codable, Sendable, Equatable {
    public var secrets: SourceSecrets
    public var serverURL: URL?
    public var username: String?

    public init(secrets: SourceSecrets, serverURL: URL? = nil, username: String? = nil) {
        self.secrets = secrets
        self.serverURL = serverURL
        self.username = username
    }

    public static func make(secrets: SourceSecrets, source: Source) -> SecretPayload {
        var payload = SecretPayload(secrets: secrets)
        if let server = source.xtreamServer, SourceSyncRecord.origin(of: server) != server {
            payload.serverURL = server
        }
        if let username = source.xtreamUsername, SourceSyncRecord.safeUsername(username) == nil {
            payload.username = username
        }
        return payload
    }

    /// `source` with the supplements applied to the fields it is MISSING, never over a value it already has:
    /// the server is filled only when the local server is exactly the origin the supplement reduces to (what KVS
    /// delivered); the username only when there is none. Call it only under a matching binding.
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
}
