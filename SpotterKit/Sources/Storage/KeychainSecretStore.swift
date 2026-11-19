import Foundation
import Security

/// A Keychain failure. Carries only the status code — never the account or data.
public struct KeychainError: Error, Equatable, Sendable {
    public let status: OSStatus
}

/// Generic-password Keychain storage, one item per account under a service name.
public actor KeychainSecretStore: SecretStore {
    private let service: String

    public init(service: String = "io.github.emeraldpi.Spotter.secrets") {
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
        let updateStatus = SecItemUpdate(
            baseQuery(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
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

    private func baseQuery(_ account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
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
