import Foundation
import Security

/// Generic-password Keychain storage, one item per account under a service name.
///
/// `policy` decides which items may be iCloud-Keychain synchronizable (see `KeychainSyncPolicy`); the default
/// `.never` keeps every item device-only, exactly as before. The policy doubles as the sync switch: while it is
/// `.sourcesOnly` a delete removes both variants, while it is `.never` (sync off, D3) a delete removes the
/// device-only variant only and a synchronizable copy is left alone.
///
/// A device-only copy shadows a synchronizable one on read, so a local edit made while sync was off is what the
/// device reads. A synchronized write removes a device-only copy of the same account.
public actor KeychainSecretStore: SecretStore {
    public static let defaultService = "com.emeraldpi.spotter.secrets"

    /// The data-protection Keychain is used on iOS and tvOS. (This file is the one place that branches on the
    /// platform for the Keychain; `KeychainQuery` just takes the flag.)
    private static let platformDataProtection: Bool = {
        #if os(iOS) || os(tvOS)
        true
        #else
        false
        #endif
    }()

    private let service: String
    private let backend: any KeychainItemBackend
    private let dataProtection = KeychainSecretStore.platformDataProtection
    private var policy: KeychainSyncPolicy

    public init(
        service: String = KeychainSecretStore.defaultService, policy: KeychainSyncPolicy = .never,
        backend: any KeychainItemBackend = SecurityKeychainBackend()
    ) {
        self.service = service
        self.policy = policy
        self.backend = backend
    }

    public var currentPolicy: KeychainSyncPolicy { policy }

    /// Changes the policy for later operations. Existing items are not converted; use
    /// `migrateToSynchronizable()` after switching to `.sourcesOnly`.
    public func setPolicy(_ policy: KeychainSyncPolicy) {
        self.policy = policy
    }

    public func data(for account: String) throws -> Data? {
        // Reserved and non-source accounts are device-only ALWAYS: a synchronizable decoy is never accepted.
        let scopes: [KeychainQuery.ReadScope] = KeychainSyncPolicy.canBeSynchronizable(account: account)
            ? [.deviceOnlyVariant, .anyVariant] : [.deviceOnlyVariant]
        for scope in scopes {
            let result = backend.copy(
                KeychainQuery.read(service: service, account: account, scope: scope, dataProtection: dataProtection))
            switch result.status {
            case errSecSuccess:
                guard let row = result.rows.first else { throw KeychainError(status: errSecDecode) }
                return row.data
            case errSecItemNotFound: continue
            default: throw KeychainError(status: result.status)
            }
        }
        return nil
    }

    public func setData(_ data: Data?, for account: String) throws {
        let synchronizable = policy.isSynchronizable(account: account)
        guard let data else {
            let scope: KeychainQuery.DeleteScope = synchronizable ? .anyVariant : .deviceOnlyVariant
            let status = backend.delete(
                KeychainQuery.delete(service: service, account: account, scope: scope, dataProtection: dataProtection))
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        let updateStatus = backend.update(
            KeychainQuery.updateMatch(
                service: service, account: account, synchronizable: synchronizable, dataProtection: dataProtection),
            with: KeychainQuery.updateAttributes(data: data, synchronizable: synchronizable))
        switch updateStatus {
        case errSecSuccess: break
        case errSecItemNotFound:
            let addStatus = backend.add(KeychainQuery.add(
                service: service, account: account, data: data, synchronizable: synchronizable,
                dataProtection: dataProtection))
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        default: throw KeychainError(status: updateStatus)
        }
        if synchronizable {
            // A device-only copy would shadow the value just written.
            let status = backend.delete(KeychainQuery.delete(
                service: service, account: account, scope: .deviceOnlyVariant, dataProtection: dataProtection))
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
        }
    }

    public func storeIfAbsent(_ data: Data, for account: String) throws -> Data {
        let synchronizable = policy.isSynchronizable(account: account)
        // A synchronizable add cannot collide with an existing device-only copy, so look first.
        if synchronizable, let existing = try self.data(for: account) { return existing }
        let status = backend.add(KeychainQuery.add(
            service: service, account: account, data: data, synchronizable: synchronizable,
            dataProtection: dataProtection))
        switch status {
        case errSecSuccess: return data
        case errSecDuplicateItem:
            if let existing = try self.data(for: account) { return existing }
            throw KeychainError(status: errSecItemNotFound)
        default: throw KeychainError(status: status)
        }
    }

    /// Moves device-only `source.*` items to synchronizable items (see `KeychainSyncMigration`). A no-op under
    /// `.never`. Throws only when the Keychain cannot be listed (for example before first unlock).
    public func migrateToSynchronizable() throws -> KeychainMigrationReport {
        try KeychainSyncMigration.run(
            service: service, policy: policy, backend: backend, dataProtection: dataProtection)
    }
}
