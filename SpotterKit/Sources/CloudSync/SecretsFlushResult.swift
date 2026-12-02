import Foundation

/// What one `SecretsOutbox.flush()` did.
public struct SecretsFlushResult: Sendable, Equatable {
    /// Records the server stored.
    public var flushed: Int
    /// Records the server rejected because it holds a strictly newer one (the newer record is here). They left
    /// the queue; the caller should feed them to `SecretSyncService.receive`.
    public var superseded: [SecretRecord]
    /// The transport was unavailable (offline, signed out, quota): the remaining records stay queued.
    public var unavailable: Bool

    public init(flushed: Int = 0, superseded: [SecretRecord] = [], unavailable: Bool = false) {
        self.flushed = flushed
        self.superseded = superseded
        self.unavailable = unavailable
    }
}
