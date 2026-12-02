import Foundation
import Security

/// Pure Keychain query and attribute dictionaries. Nothing here calls the Keychain, so every operation is
/// testable against `InMemoryKeychainBackend`. `dataProtection` selects the data-protection Keychain
/// (`kSecUseDataProtectionKeychain`, iOS and tvOS); the platform decision lives in `KeychainSecretStore`.
public enum KeychainQuery {
    /// Which variant a read or listing looks at.
    public enum ReadScope: Sendable, Equatable {
        /// Either copy (`kSecAttrSynchronizableAny`).
        case anyVariant
        /// Only the device-only copy (`kSecAttrSynchronizable = false`).
        case deviceOnlyVariant
        /// Only the iCloud-Keychain copy.
        case synchronizableVariant
    }

    /// Which variant a delete removes.
    public enum DeleteScope: Sendable, Equatable {
        /// Sync ON: the device-only copy AND any synchronizable copy.
        case anyVariant
        /// Sync OFF (D3): `kSecAttrSynchronizable = false` ONLY. A synchronizable copy is never touched, because
        /// deleting a synchronizable item deletes it on the user's other devices.
        case deviceOnlyVariant
    }

    public static func read(service: String, account: String, scope: ReadScope, dataProtection: Bool) -> [String: Any] {
        var query = base(service: service, account: account, dataProtection: dataProtection)
        query[kSecAttrSynchronizable as String] = synchronizableValue(scope)
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        return query
    }

    /// Every item of the service in `scope` (the migration lists the device-only variant only).
    public static func list(service: String, scope: ReadScope, dataProtection: Bool) -> [String: Any] {
        var query = base(service: service, account: nil, dataProtection: dataProtection)
        query[kSecAttrSynchronizable as String] = synchronizableValue(scope)
        query[kSecReturnData as String] = true
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        return query
    }

    public static func delete(service: String, account: String, scope: DeleteScope, dataProtection: Bool) -> [String: Any] {
        var query = base(service: service, account: account, dataProtection: dataProtection)
        switch scope {
        case .anyVariant: query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        case .deviceOnlyVariant: query[kSecAttrSynchronizable as String] = false
        }
        return query
    }

    /// A synchronizable item is `AfterFirstUnlock` (the `ThisDeviceOnly` classes cannot sync); a device-only item
    /// is `AfterFirstUnlockThisDeviceOnly`.
    public static func add(
        service: String, account: String, data: Data, synchronizable: Bool, dataProtection: Bool
    ) -> [String: Any] {
        var query = base(service: service, account: account, dataProtection: dataProtection)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = accessibility(synchronizable: synchronizable)
        query[kSecAttrSynchronizable as String] = synchronizable
        return query
    }

    /// Matches exactly one variant for `SecItemUpdate`.
    public static func updateMatch(
        service: String, account: String, synchronizable: Bool, dataProtection: Bool
    ) -> [String: Any] {
        var query = base(service: service, account: account, dataProtection: dataProtection)
        query[kSecAttrSynchronizable as String] = synchronizable
        return query
    }

    public static func updateAttributes(data: Data, synchronizable: Bool) -> [String: Any] {
        [kSecValueData as String: data, kSecAttrAccessible as String: accessibility(synchronizable: synchronizable)]
    }

    private static func base(service: String, account: String?, dataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        if dataProtection { query[kSecUseDataProtectionKeychain as String] = true }
        return query
    }

    private static func synchronizableValue(_ scope: ReadScope) -> Any {
        switch scope {
        case .anyVariant: kSecAttrSynchronizableAny
        case .deviceOnlyVariant: false
        case .synchronizableVariant: true
        }
    }

    private static func accessibility(synchronizable: Bool) -> CFString {
        synchronizable ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    }
}
