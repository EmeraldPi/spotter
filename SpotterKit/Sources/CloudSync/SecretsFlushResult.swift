import Foundation
import SpotterModels

/// What one `SecretsOutbox.flush()` did.
public struct SecretsFlushResult: Sendable, Equatable {
    /// Records the server stored.
    public var flushed: Int
    /// The strictly newer records that beat queued ones. The losers STAY queued (never dequeued unconfirmed) until
    /// the caller applies the winner with `SecretSyncService.receive`, which discards what it supersedes.
    public var superseded: [SecretRecord]
    /// Sources whose save was accepted but whose stored record could not be read back (missing or undecodable):
    /// not acknowledged, the record stays queued.
    public var unconfirmed: [SourceID]
    /// Sources whose existing cloud record is unreadable: it was kept, the queued record stays, and the other
    /// records were still sent.
    public var blocked: [SourceID]
    /// The transport was unavailable (offline, signed out, quota): the remaining records stay queued.
    public var unavailable: Bool

    public init(flushed: Int = 0, superseded: [SecretRecord] = [], blocked: [SourceID] = [], unconfirmed: [SourceID] = [], unavailable: Bool = false) {
        self.flushed = flushed
        self.superseded = superseded
        self.blocked = blocked
        self.unconfirmed = unconfirmed
        self.unavailable = unavailable
    }
}
