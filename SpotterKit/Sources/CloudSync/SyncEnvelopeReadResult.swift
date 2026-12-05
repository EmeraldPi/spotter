import Foundation

public enum SyncEnvelopeReadResult<Body: Codable & Sendable>: Sendable {
    case readable(SyncEnvelope<Body>)
    /// Written by a newer app version; the key is read-only here.
    case newerSchema(Int)
    case malformed
}

extension SyncEnvelopeReadResult: Equatable where Body: Equatable {}
