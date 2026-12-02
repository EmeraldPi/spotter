import CloudSync
import Foundation

/// The persisted `SecretSyncState` (binding, watermarks, proofs, working pairs), next to `sync.json`.
///
/// Nothing in it is secret (revisions, stamps and source IDs only). Losing it fails closed: sources read "needs
/// login" until their credentials are applied again. Writes are atomic and ordered: a save carries a sequence
/// number taken BEFORE the state was read, and an older number never overwrites a newer one.
actor SyncSecretStateFile {
    private let url: URL
    private var lastSequence = 0

    init(url: URL) {
        self.url = url
    }

    /// Synchronous read for the coordinator's initializer (a small file; any failure yields a fresh state).
    nonisolated static func load(from url: URL) -> SecretSyncState {
        guard let data = try? Data(contentsOf: url),
              let state = try? SyncCoding.decode(SecretSyncState.self, from: data) else { return SecretSyncState() }
        return state
    }

    @discardableResult
    func save(_ state: SecretSyncState, sequence: Int) -> Bool {
        guard sequence > lastSequence else { return true }
        guard let data = try? SyncCoding.encode(state) else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            lastSequence = sequence
            return true
        } catch {
            return false
        }
    }
}
