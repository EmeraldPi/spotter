import Foundation
import SpotterModels

/// The offline upload queue: at most one pending record per source (the newest by stamp), flushed in stamp
/// order. It holds records only while sync is ON; with sync off nothing is ever enqueued (D3), so there are no
/// queued deletes to leak. In memory: after a restart the coordinator re-publishes from the Keychain.
///
/// A record leaves the queue ONLY when it is confirmed: the save was accepted AND a read-back finds a readable
/// stored record whose stamp EQUALS ours. A different, newer stored record (at save time or on read-back) is a
/// conflict: the winner is returned for application and ours stays queued, until
/// `discard(sourceID:supersededBy:)` (the winner was applied) or a newer local record replaces it. Another
/// source's publish therefore never drops it.
///
/// One exception: a TOMBSTONE that meets a strictly newer LIVE record (at save, on read-back, or already cached as
/// a winner) is cancelled (dropped and reported in
/// `cancelledTombstones`). The deletion lost by last-writer-wins and can never win a retry; resurrection is the
/// metadata merge's decision, not the secrets'. An equal, older or absent remote record never cancels it.
public actor SecretsOutbox {
    private let transport: any SecretsTransport
    /// Consulted for EACH record immediately before it is sent. `false` keeps it queued, untouched: nothing leaves
    /// for an account or a binding the caller cannot vouch for right now.
    private let canSend: @Sendable (SecretRecord) async -> Bool
    private var pending: [SourceID: SecretRecord] = [:]
    private var winners: [SourceID: SecretRecord] = [:]

    public init(transport: any SecretsTransport, canSend: @escaping @Sendable (SecretRecord) async -> Bool = { _ in true }) {
        self.transport = transport
        self.canSend = canSend
    }

    public var pendingCount: Int { pending.count }

    /// Keeps the record only if it is newer than the one already queued for the source.
    public func enqueue(_ record: SecretRecord) {
        if let queued = pending[record.sourceID], queued.stamp >= record.stamp { return }
        pending[record.sourceID] = record
        if let winner = winners[record.sourceID], record.stamp > winner.stamp { winners[record.sourceID] = nil }
    }

    /// Drops the queued record of `sourceID` if the applied record `stamp` is newer than it.
    public func discard(sourceID: SourceID, supersededBy stamp: SyncStamp) {
        guard let queued = pending[sourceID], queued.stamp < stamp else { return }
        pending[sourceID] = nil
        winners[sourceID] = nil
    }

    /// Drops the queued LIVE record of `sourceID` (a source delete: a record that never reached the cloud must not
    /// upload after the delete). A queued tombstone is kept: it is the delete itself.
    public func dropLive(sourceID: SourceID) {
        guard let queued = pending[sourceID], !queued.isDeleted else { return }
        pending[sourceID] = nil
    }

    public func flush() async -> SecretsFlushResult {
        var result = SecretsFlushResult()
        for record in pending.values.sorted(by: { $0.stamp < $1.stamp }) {
            // Dequeued (or replaced) while this flush was running: never upload a record that is no longer queued.
            guard pending[record.sourceID]?.stamp == record.stamp else { continue }
            if let winner = winners[record.sourceID], winner.stamp > record.stamp {
                // Known loser: no network call. A tombstone losing to a cached LIVE winner is cancelled.
                conflict(record, winner: winner, into: &result)
                continue
            }
            // The fence is evaluated at send time (after any earlier record's await), never at enqueue time.
            guard await canSend(record), pending[record.sourceID]?.stamp == record.stamp else {
                result.held.append(record.sourceID)
                continue
            }
            do {
                switch try await transport.save(record) {
                case .saved:
                    switch await readBack(record) {
                    case .confirmed:
                        // A newer record may have been enqueued while the save was in flight; keep that one.
                        if pending[record.sourceID]?.stamp == record.stamp { pending[record.sourceID] = nil }
                        result.flushed += 1
                        result.confirmed[record.sourceID] = record.stamp
                        if record.isDeleted { result.confirmedTombstones.insert(record.sourceID) }
                    case .newer(let stored):
                        conflict(record, winner: stored, into: &result)
                    case .unconfirmed:
                        result.unconfirmed.append(record.sourceID)
                    }
                case .stale(let current):
                    conflict(record, winner: current, into: &result)
                }
            } catch SecretsTransportError.unreadableExisting {
                result.blocked.append(record.sourceID)
            } catch {
                result.unavailable = true
                break
            }
        }
        return result
    }

    /// `winner` is strictly newer than `record`.
    private func conflict(_ record: SecretRecord, winner: SecretRecord, into result: inout SecretsFlushResult) {
        if record.isDeleted, !winner.isDeleted {
            if pending[record.sourceID]?.stamp == record.stamp { pending[record.sourceID] = nil }
            winners[record.sourceID] = nil
            result.cancelledTombstones.append(record.sourceID)
            return
        }
        winners[record.sourceID] = winner
        result.superseded.append(winner)
    }

    private enum ReadBack {
        case confirmed
        case newer(SecretRecord)
        case unconfirmed
    }

    private func readBack(_ record: SecretRecord) async -> ReadBack {
        guard let stored = try? await transport.fetch(record.sourceID) else { return .unconfirmed }
        if stored.stamp == record.stamp { return .confirmed }
        return stored.stamp > record.stamp ? .newer(stored) : .unconfirmed
    }
}
