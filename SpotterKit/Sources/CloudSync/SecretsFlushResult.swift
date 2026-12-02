import Foundation
import SpotterModels

/// What one `SecretsOutbox.flush()` did.
public struct SecretsFlushResult: Sendable, Equatable {
    /// Records the server stored.
    public var flushed: Int
    /// Records the server rejected because it holds a strictly newer one (the newer record is here). They left
    /// the queue; the caller should feed them to `SecretSyncService.receive`.
    public var superseded: [SecretRecord]
    /// Sources whose existing cloud record is unreadable: it was kept, the queued record stays, and the other
    /// records were still sent.
    public var blocked: [SourceID]
    /// The transport was unavailable (offline, signed out, quota): the remaining records stay queued.
    public var unavailable: Bool

    public init(flushed: Int = 0, superseded: [SecretRecord] = [], blocked: [SourceID] = [], unavailable: Bool = false) {
        self.flushed = flushed
        self.superseded = superseded
        self.blocked = blocked
        self.unavailable = unavailable
    }
}
