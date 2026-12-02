import Foundation
import SpotterModels

/// The offline upload queue: at most one pending record per source (the newest by stamp), flushed in stamp
/// order. It holds records only while sync is ON; with sync off nothing is ever enqueued (D3), so there are no
/// queued deletes to leak. In memory: after a restart the coordinator re-publishes from the Keychain.
///
/// A record leaves the queue ONLY when it is confirmed: the save was accepted AND a read-back finds a readable
/// stored record with a stamp no older than ours. A record that lost to a newer one stays queued, with the
/// winner kept for the caller, until `discard(sourceID:supersededBy:)` (the winner was applied) or a newer local
/// record replaces it. Another source's publish therefore never drops it.
public actor SecretsOutbox {
    private let transport: any SecretsTransport
    private var pending: [SourceID: SecretRecord] = [:]
    private var winners: [SourceID: SecretRecord] = [:]

    public init(transport: any SecretsTransport) {
        self.transport = transport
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

    public func flush() async -> SecretsFlushResult {
        var result = SecretsFlushResult()
        for record in pending.values.sorted(by: { $0.stamp < $1.stamp }) {
            if let winner = winners[record.sourceID], winner.stamp > record.stamp {
                result.superseded.append(winner)  // known loser: no network call, stays queued
                continue
            }
            do {
                switch try await transport.save(record) {
                case .saved:
                    if await confirmed(record) {
                        // A newer record may have been enqueued while the save was in flight; keep that one.
                        if pending[record.sourceID]?.stamp == record.stamp { pending[record.sourceID] = nil }
                        result.flushed += 1
                    } else {
                        result.unconfirmed.append(record.sourceID)
                    }
                case .stale(let current):
                    winners[record.sourceID] = current
                    result.superseded.append(current)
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

    private func confirmed(_ record: SecretRecord) async -> Bool {
        guard let stored = try? await transport.fetch(record.sourceID) else { return false }
        return stored.stamp >= record.stamp
    }
}
