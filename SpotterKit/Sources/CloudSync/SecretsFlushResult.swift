import Foundation
import SpotterModels

/// What one `SecretsOutbox.flush()` did.
public struct SecretsFlushResult: Sendable, Equatable {
    /// Records the server stored and a read-back confirmed (stamp EQUAL to the pushed record).
    public var flushed: Int
    /// The confirmed records by source: their stamps are the only thing that may move the CloudKit watermark.
    public var confirmed: [SourceID: SyncStamp]
    /// The confirmed records that were tombstones.
    public var confirmedTombstones: Set<SourceID>
    /// The strictly newer records that beat queued ones (at save time or found on read-back). The losers STAY
    /// queued (never dequeued unconfirmed) until the caller applies the winner with `SecretSyncService.receive`,
    /// which discards what it supersedes.
    public var superseded: [SecretRecord]
    /// Sources whose save was accepted but whose stored record could not be read back (missing, undecodable or
    /// older): not acknowledged, the record stays queued.
    public var unconfirmed: [SourceID]
    /// Sources whose existing cloud record is unreadable: it was kept, the queued record stays, and the other
    /// records were still sent.
    public var blocked: [SourceID]
    /// Tombstones dropped because the cloud holds a strictly newer LIVE record for the source: the deletion lost,
    /// the metadata merge decides about resurrection. This list is the log of that decision; nothing is retried.
    public var cancelledTombstones: [SourceID]
    /// The transport was unavailable (offline, signed out, quota): the remaining records stay queued.
    public var unavailable: Bool
    /// Records the outbound fence refused at send time (wrong account, binding not published yet, switch pending):
    /// they stay queued, untouched, and are retried by the next flush.
    public var held: [SourceID]

    public init(
        flushed: Int = 0, confirmed: [SourceID: SyncStamp] = [:], confirmedTombstones: Set<SourceID> = [], superseded: [SecretRecord] = [],
        blocked: [SourceID] = [], unconfirmed: [SourceID] = [], cancelledTombstones: [SourceID] = [],
        unavailable: Bool = false, held: [SourceID] = []
    ) {
        self.flushed = flushed
        self.confirmed = confirmed
        self.confirmedTombstones = confirmedTombstones
        self.superseded = superseded
        self.blocked = blocked
        self.unconfirmed = unconfirmed
        self.cancelledTombstones = cancelledTombstones
        self.unavailable = unavailable
        self.held = held
    }
}
