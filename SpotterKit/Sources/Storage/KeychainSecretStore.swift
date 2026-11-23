import Foundation
import Security

/// Generic-password Keychain storage, one item per account under a service name.
public actor KeychainSecretStore: SecretStore {
    public static let defaultService = "com.emeraldpi.spotter.secrets"
    /// The pre-release service (bundle ID `io.github.emeraldpi.Spotter`), migrated once.
    public static let legacyService = "io.github.emeraldpi.Spotter.secrets"

    let service: String
    private let legacyService: String?
    private var migrated = false

    public init(service: String = KeychainSecretStore.defaultService, migratingFrom legacyService: String? = nil) {
        self.service = service
        self.legacyService = legacyService
    }

    /// Copies each legacy item into `service` (an existing value wins), then deletes the legacy item.
    /// Tolerant: failures leave legacy items for the next launch and are never thrown.
    private func migrateIfNeeded() {
        guard !migrated else { return }
        migrated = true
        guard let legacy = legacyService, legacy != service else { return }

        var list = baseQuery(nil, service: legacy)
        list[kSecMatchLimit as String] = kSecMatchLimitAll
        list[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(list as CFDictionary, &result) == errSecSuccess,
            let rows = result as? [[String: Any]]
        else { return }

        for row in rows {
            guard let account = row[kSecAttrAccount as String] as? String else { continue }
            var read = baseQuery(account, service: legacy)
            read[kSecReturnData as String] = true
            read[kSecMatchLimit as String] = kSecMatchLimitOne
            var value: CFTypeRef?
            guard SecItemCopyMatching(read as CFDictionary, &value) == errSecSuccess,
                let data = value as? Data
            else { continue }
            let add = SecItemAdd(addQuery(account, data) as CFDictionary, nil)
            guard add == errSecSuccess || add == errSecDuplicateItem else { continue }
            SecItemDelete(baseQuery(account, service: legacy) as CFDictionary)
        }
    }

    public func data(for account: String) throws -> Data? {
        migrateIfNeeded()
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw KeychainError(status: status)
        }
    }

    public func setData(_ data: Data?, for account: String) throws {
        migrateIfNeeded()
        guard let data else {
            let status = SecItemDelete(baseQuery(account) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(baseQuery(account) as CFDictionary, attributes as CFDictionary)
        switch updateStatus {
        case errSecSuccess: return
        case errSecItemNotFound:
            let addStatus = SecItemAdd(addQuery(account, data) as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        default: throw KeychainError(status: updateStatus)
        }
    }

    public func storeIfAbsent(_ data: Data, for account: String) throws -> Data {
        migrateIfNeeded()
        let status = SecItemAdd(addQuery(account, data) as CFDictionary, nil)
        switch status {
        case errSecSuccess: return data
        case errSecDuplicateItem:
            if let existing = try self.data(for: account) { return existing }
            throw KeychainError(status: errSecItemNotFound)
        default: throw KeychainError(status: status)
        }
    }

    private func baseQuery(_ account: String?, service: String? = nil) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service ?? self.service,
        ]
        if let account { query[kSecAttrAccount as String] = account }
        #if os(iOS) || os(tvOS)
        query[kSecUseDataProtectionKeychain as String] = true
        #endif
        return query
    }

    private func addQuery(_ account: String, _ data: Data) -> [String: Any] {
        var query = baseQuery(account)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return query
    }
}
