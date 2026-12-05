import Foundation
import SpotterModels
import Storage

/// The per-device secrets-sync state that must survive a restart. Persist it next to `sync.json` (Task 9).
/// Losing it fails closed: with no credential revision a synced source reads "needs login" until its credentials
/// are applied again.
///
/// - `binding`: the config-to-credential gate.
/// - `appliedStamps`: the CloudKit WATERMARK, the stamp of the last secret record this device saw CONFIRMED in the
///   cloud (an upload whose read-back returned exactly that stamp) or applied from it. Only confirmed writes move
///   it; it is the evidence that synced state exists for a source.
/// - `localIntentStamps`: the stamp of the newest LOCAL intent (a validated commit, a queued upload, a removal).
///   It only keeps older remote records from overwriting local state; it is never evidence of sync.
/// - `uploadedSources`: proof that this device wrote the source to CloudKit (a confirmed live upload); the only
///   ground for writing a tombstone.
/// - `configPairs`: the working current pair per source, restored on load so a restart resumes the binding.
public struct SecretSyncState: Codable, Sendable, Equatable {
    public var binding: CredentialBinding
    public var appliedStamps: [SourceID: SyncStamp]
    public var localIntentStamps: [SourceID: SyncStamp]
    public var uploadedSources: Set<SourceID>
    public var configPairs: [SourceID: ConfigStamps]

    public init(
        binding: CredentialBinding = CredentialBinding(), appliedStamps: [SourceID: SyncStamp] = [:],
        localIntentStamps: [SourceID: SyncStamp] = [:], uploadedSources: Set<SourceID> = [],
        configPairs: [SourceID: ConfigStamps] = [:]
    ) {
        self.binding = binding
        self.appliedStamps = appliedStamps
        self.localIntentStamps = localIntentStamps
        self.uploadedSources = uploadedSources
        self.configPairs = configPairs
    }

    private enum CodingKeys: String, CodingKey { case binding, appliedStamps, localIntentStamps, uploadedSources, configPairs }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        binding = try c.decode(CredentialBinding.self, forKey: .binding)
        appliedStamps = try c.decode([SourceID: SyncStamp].self, forKey: .appliedStamps)
        localIntentStamps = try c.decodeIfPresent([SourceID: SyncStamp].self, forKey: .localIntentStamps) ?? [:]
        uploadedSources = try c.decodeIfPresent(Set<SourceID>.self, forKey: .uploadedSources) ?? []
        configPairs = try c.decodeIfPresent([SourceID: ConfigStamps].self, forKey: .configPairs) ?? [:]
    }
}
