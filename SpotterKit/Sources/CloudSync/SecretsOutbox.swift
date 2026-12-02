import Foundation
import SpotterModels

/// The offline upload queue: at most one pending record per source (the newest by stamp), flushed in stamp
/// order. It holds records only while sync is ON; with sync off nothing is ever enqueued (D3), so there are no
/// queued deletes to leak. In memory: after a restart the coordinator re-publishes from the Keychain.
public actor SecretsOutbox {
    private let transport: any SecretsTransport
    private var pending: [SourceID: SecretRecord] = [:]

    public init(transport: any SecretsTransport) {
        self.transport = transport
    }

    public var pendingCount: Int { pending.count }

    /// Keeps the record only if it is newer than the one already queued for the source.
    public func enqueue(_ record: SecretRecord) {
        if let queued = pending[record.sourceID], queued.stamp >= record.stamp { return }
        pending[record.sourceID] = record
    }

    public func flush() async -> SecretsFlushResult {
        var result = SecretsFlushResult()
        for record in pending.values.sorted(by: { $0.stamp < $1.stamp }) {
            do {
                switch try await transport.save(record) {
                case .saved: result.flushed += 1
                case .stale(let current): result.superseded.append(current)
                }
                // A newer record may have been enqueued while the save was in flight; keep that one.
                if pending[record.sourceID]?.stamp == record.stamp { pending[record.sourceID] = nil }
            } catch SecretsTransportError.unreadableExisting {
                result.blocked.append(record.sourceID)
            } catch {
                result.unavailable = true
                break
            }
        }
        return result
    }
}
