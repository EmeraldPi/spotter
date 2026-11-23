import Foundation
import Security

/// Generic-password Keychain storage, one item per account under a service name.
public actor KeychainSecretStore: SecretStore {
    public static let defaultService = "com.emeraldpi.spotter.secrets"

    private let service: String

    public init(service: String = KeychainSecretStore.defaultService) {
        self.service = service
    }

    public func data(for account: String) throws -> Data? {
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
        let status = SecItemAdd(addQuery(account, data) as CFDictionary, nil)
        switch status {
        case errSecSuccess: return data
        case errSecDuplicateItem:
            if let existing = try self.data(for: account) { return existing }
            throw KeychainError(status: errSecItemNotFound)
        default: throw KeychainError(status: status)
        }
    }

    private func baseQuery(_ account: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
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
