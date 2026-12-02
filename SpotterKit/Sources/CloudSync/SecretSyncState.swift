import Foundation
import SpotterModels
import Storage

/// The per-device secrets-sync state that must survive a restart: the config-to-credential binding and the
/// stamp of the last secret record uploaded or applied for each source. Persist it next to `sync.json` (Task 9).
/// Losing it fails closed: with no credential revision a synced source reads "needs login" until its credentials
/// are applied again.
public struct SecretSyncState: Codable, Sendable, Equatable {
    public var binding: CredentialBinding
    public var appliedStamps: [SourceID: SyncStamp]

    public init(binding: CredentialBinding = CredentialBinding(), appliedStamps: [SourceID: SyncStamp] = [:]) {
        self.binding = binding
        self.appliedStamps = appliedStamps
    }
}
