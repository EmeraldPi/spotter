import Foundation

/// Why a `SourceSyncRecord` could not be built: the record type refuses values it cannot carry safely.
public enum SourceSyncRecordError: Error, Sendable, Equatable {
    /// The server is not an origin-only http(s) URL with a host (it has a path, query, fragment or userinfo,
    /// another scheme, or no host).
    case serverNotOrigin
}
