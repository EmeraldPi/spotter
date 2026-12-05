import Foundation
import SpotterModels

/// Per-device sync state, persisted as `sync.json`. Nothing here is secret and none of it syncs.
///
/// Decoding is tolerant: a damaged field falls back to its own default (a damaged `device` gets a fresh
/// one), and a damaged conflict row is skipped without dropping the others.
public struct SyncLocalState: Codable, Sendable, Equatable {
    public var device: DeviceID
    /// A mirror of the Keychain `sync-enabled` flag. Only `SyncLocalStateStore` changes it, so it cannot
    /// drift from the flag through a stale copy.
    public internal(set) var isEnabled: Bool
    /// The last stamp this device issued (the clock resumes from it after a restart).
    public var lastStamp: SyncStamp?
    public var accountFingerprint: Data?
    /// Last canonical document bytes per KVS key, used to skip no-op pushes.
    public var documents: [String: Data]
    /// Merge bases per KVS key (dropped on an account change).
    public var bases: [String: Data]
    public var conflicts: [SyncConflict]
    public var keychainMigrated: Bool
    public var lastSyncedAt: Date?
    public var problem: SyncLocalProblem?

    public init(
        device: DeviceID = .new(), isEnabled: Bool = true, lastStamp: SyncStamp? = nil,
        accountFingerprint: Data? = nil, documents: [String: Data] = [:], bases: [String: Data] = [:],
        conflicts: [SyncConflict] = [], keychainMigrated: Bool = false, lastSyncedAt: Date? = nil,
        problem: SyncLocalProblem? = nil
    ) {
        self.device = device
        self.isEnabled = isEnabled
        self.lastStamp = lastStamp
        self.accountFingerprint = accountFingerprint
        self.documents = documents
        self.bases = bases
        self.conflicts = conflicts
        self.keychainMigrated = keychainMigrated
        self.lastSyncedAt = lastSyncedAt
        self.problem = problem
    }

    private enum CodingKeys: String, CodingKey {
        case device, isEnabled, lastStamp, accountFingerprint, documents, bases, conflicts
        case keychainMigrated, lastSyncedAt, problem
    }

    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        device = (try? c.decode(DeviceID.self, forKey: .device)) ?? .new()
        isEnabled = (try? c.decode(Bool.self, forKey: .isEnabled)) ?? true
        lastStamp = try? c.decode(SyncStamp.self, forKey: .lastStamp)
        accountFingerprint = try? c.decode(Data.self, forKey: .accountFingerprint)
        documents = (try? c.decode([String: Data].self, forKey: .documents)) ?? [:]
        bases = (try? c.decode([String: Data].self, forKey: .bases)) ?? [:]
        conflicts = ((try? c.decode([Lossy<SyncConflict>].self, forKey: .conflicts)) ?? []).compactMap(\.value)
        keychainMigrated = (try? c.decode(Bool.self, forKey: .keychainMigrated)) ?? false
        lastSyncedAt = try? c.decode(Date.self, forKey: .lastSyncedAt)
        problem = try? c.decode(SyncLocalProblem.self, forKey: .problem)
    }
}
