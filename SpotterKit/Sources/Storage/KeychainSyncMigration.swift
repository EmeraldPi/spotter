import Foundation
import Security

/// One-time, idempotent, restart-safe move of device-only `source.*` items to synchronizable items.
///
/// Per item, in account order: add a synchronizable copy (`AfterFirstUnlock`), read it back, verify it equals
/// the local value, and only then delete the device-only copy. Any interruption leaves the device-only copy in
/// place, so a restart or a second run simply finishes the job. The listing is scoped to the device-only
/// variant, so synchronizable items are never reprocessed; `cache-key`, `sync-enabled` and every other
/// non-source account are never listed for migration.
///
/// - A synchronizable copy already exists with the same value: nothing is added, the local copy is removed,
///   counted `alreadySynced`.
/// - A synchronizable copy exists with a DIFFERENT value: the local value wins and replaces it (the local item
///   is the one this device's user last wrote, and the migration is the first thing to run after a policy
///   change), then the same read-back verification; counted `migrated`.
/// - Locked or otherwise failing items are counted `failed` and kept; a failing LISTING throws, so a locked
///   Keychain is retried as a whole later.
enum KeychainSyncMigration {
    static func run(
        service: String, policy: KeychainSyncPolicy, backend: any KeychainItemBackend, dataProtection: Bool
    ) throws -> KeychainMigrationReport {
        guard policy == .sourcesOnly else { return KeychainMigrationReport() }

        let listing = backend.copy(
            KeychainQuery.list(service: service, scope: .deviceOnlyVariant, dataProtection: dataProtection))
        switch listing.status {
        case errSecSuccess: break
        case errSecItemNotFound: return KeychainMigrationReport()
        default: throw KeychainError(status: listing.status)
        }

        var report = KeychainMigrationReport()
        let candidates = listing.rows
            .filter { !$0.synchronizable && policy.isSynchronizable(account: $0.account) }
            .sorted { $0.account < $1.account }
        for row in candidates {
            switch migrate(row, service: service, backend: backend, dataProtection: dataProtection) {
            case .migrated: report.migrated += 1
            case .alreadySynced: report.alreadySynced += 1
            case .failed: report.failed += 1
            }
        }
        return report
    }

    private enum Outcome { case migrated, alreadySynced, failed }

    private static func migrate(
        _ row: KeychainRow, service: String, backend: any KeychainItemBackend, dataProtection: Bool
    ) -> Outcome {
        var outcome = Outcome.migrated
        let added = backend.add(KeychainQuery.add(
            service: service, account: row.account, data: row.data, synchronizable: true, dataProtection: dataProtection))
        switch added {
        case errSecSuccess:
            break
        case errSecDuplicateItem:
            let existing = backend.copy(KeychainQuery.read(
                service: service, account: row.account, scope: .synchronizableVariant, dataProtection: dataProtection))
            guard existing.status == errSecSuccess, let cloud = existing.rows.first else { return .failed }
            if cloud.data == row.data {
                outcome = .alreadySynced
            } else {
                let updated = backend.update(
                    KeychainQuery.updateMatch(
                        service: service, account: row.account, synchronizable: true, dataProtection: dataProtection),
                    with: KeychainQuery.updateAttributes(data: row.data, synchronizable: true))
                guard updated == errSecSuccess else { return .failed }
            }
        default:
            return .failed
        }

        // Verify before the local copy is removed.
        let verify = backend.copy(KeychainQuery.read(
            service: service, account: row.account, scope: .synchronizableVariant, dataProtection: dataProtection))
        guard verify.status == errSecSuccess, verify.rows.first?.data == row.data else { return .failed }

        let removed = backend.delete(KeychainQuery.delete(
            service: service, account: row.account, scope: .deviceOnlyVariant, dataProtection: dataProtection))
        guard removed == errSecSuccess || removed == errSecItemNotFound else { return .failed }
        return outcome
    }
}
