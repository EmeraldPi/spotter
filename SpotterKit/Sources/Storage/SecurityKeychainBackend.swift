import Foundation
import Security

/// The real Keychain.
public struct SecurityKeychainBackend: KeychainItemBackend {
    public init() {}

    public func copy(_ query: [String: Any]) -> (status: OSStatus, rows: [KeychainRow]) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return (status, []) }
        let dictionaries: [[String: Any]]
        if let many = result as? [[String: Any]] {
            dictionaries = many
        } else if let one = result as? [String: Any] {
            dictionaries = [one]
        } else {
            return (errSecDecode, [])
        }
        let fallbackService = query[kSecAttrService as String] as? String ?? ""
        let rows = dictionaries.compactMap { dict -> KeychainRow? in
            guard let account = dict[kSecAttrAccount as String] as? String,
                  let data = dict[kSecValueData as String] as? Data else { return nil }
            return KeychainRow(
                service: dict[kSecAttrService as String] as? String ?? fallbackService, account: account,
                synchronizable: (dict[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue ?? false,
                data: data)
        }
        return (rows.count == dictionaries.count ? errSecSuccess : errSecDecode, rows)
    }

    public func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public func update(_ query: [String: Any], with attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    public func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}
