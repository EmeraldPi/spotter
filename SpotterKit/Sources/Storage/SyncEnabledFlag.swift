import Foundation

/// The device-only Keychain flag behind the sync toggle (`sync-enabled`).
///
/// It is stored through the same `SecretStore` as every other local item, so it gets the device-only,
/// non-synchronizable accessibility (`AfterFirstUnlockThisDeviceOnly`) and never leaves the device. Task 7's
/// Keychain sync policy makes only `source.`-prefixed accounts synchronizable, which this account is not.
///
/// A missing item reads `nil`. Any other failure (locked, interaction not allowed, a damaged value) throws.
public struct SyncEnabledFlag: Sendable {
    public static let account = "sync-enabled"

    private let store: any SecretStore

    public init(store: any SecretStore = KeychainSecretStore()) {
        self.store = store
    }

    public func read() async throws -> Bool? {
        guard let data = try await store.data(for: Self.account) else { return nil }
        switch String(decoding: data, as: UTF8.self) {
        case "1": return true
        case "0": return false
        default: throw SyncEnabledFlagError.damaged
        }
    }

    /// Atomic per store (`storeIfAbsent`): an explicit write that lands first is never overwritten.
    public func writeIfMissing(_ enabled: Bool) async throws -> Bool {
        let stored = try await store.storeIfAbsent(Data((enabled ? "1" : "0").utf8), for: Self.account)
        switch String(decoding: stored, as: UTF8.self) {
        case "1": return true
        case "0": return false
        default: throw SyncEnabledFlagError.damaged
        }
    }

    public func write(_ enabled: Bool) async throws {
        try await store.setData(Data((enabled ? "1" : "0").utf8), for: Self.account)
    }
}
