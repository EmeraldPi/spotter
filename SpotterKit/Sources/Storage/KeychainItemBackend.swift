import Foundation
import Security

/// One generic-password item as the backend reports it.
public struct KeychainRow: Sendable, Equatable {
    public let service: String
    public let account: String
    public let synchronizable: Bool
    public let data: Data

    public init(service: String, account: String, synchronizable: Bool, data: Data) {
        self.service = service
        self.account = account
        self.synchronizable = synchronizable
        self.data = data
    }
}

/// The four Keychain calls, taking the dictionaries `KeychainQuery` builds. The production implementation is
/// `SecurityKeychainBackend`; `InMemoryKeychainBackend` serves tests, previews and the demo (no real Keychain).
///
/// Calls are synchronous and blocking, exactly like `SecItem*`. They are made from inside the owning actor
/// (`KeychainSecretStore`), so the `[String: Any]` arguments never cross an isolation boundary.
public protocol KeychainItemBackend: Sendable {
    /// `SecItemCopyMatching` for a query that returns attributes and data. Rows are empty unless the status
    /// is `errSecSuccess`.
    func copy(_ query: [String: Any]) -> (status: OSStatus, rows: [KeychainRow])
    func add(_ attributes: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], with attributes: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}
