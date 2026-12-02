import Foundation
import Security
import Testing

@testable import Storage

@Suite struct KeychainSyncMigrationTests {
    static let service = KeychainSecretStore.defaultService
    static func acct(_ n: Int) -> String { "source.00000000-0000-0000-0000-00000000000\(n)" }

    private func fixture(items: Int = 3) -> (KeychainSecretStore, InMemoryKeychainBackend) {
        let backend = InMemoryKeychainBackend()
        for n in 1...items { backend.seed(account: Self.acct(n), data: Data([UInt8(n)]), synchronizable: false) }
        backend.seed(account: "cache-key", data: Data(repeating: 7, count: 32), synchronizable: false)
        return (KeychainSecretStore(service: Self.service, policy: .sourcesOnly, backend: backend), backend)
    }

    @Test func migratesThreeSourceItemsAndLeavesTheCacheKeyAlone() async throws {
        let (store, backend) = fixture()
        let report = try await store.migrateToSynchronizable()
        #expect(report == KeychainMigrationReport(migrated: 3, alreadySynced: 0, failed: 0))
        let sources = backend.items.filter { $0.account.hasPrefix("source.") }
        #expect(sources.count == 3)
        #expect(sources.allSatisfy { $0.synchronizable && $0.accessible == kSecAttrAccessibleAfterFirstUnlock as String })
        let cache = backend.items.filter { $0.account == "cache-key" }
        #expect(cache.count == 1 && !cache[0].synchronizable && cache[0].data == Data(repeating: 7, count: 32))
        #expect(try await store.data(for: Self.acct(2)) == Data([2]))
    }

    @Test func aSecondRunDoesNothing() async throws {
        let (store, backend) = fixture()
        _ = try await store.migrateToSynchronizable()
        let before = backend.items
        let again = try await store.migrateToSynchronizable()
        #expect(again == KeychainMigrationReport(migrated: 0, alreadySynced: 0, failed: 0))
        #expect(backend.items == before)
    }

    @Test func aDuplicateWithTheSameValueIsAlreadySyncedAndTheLocalCopyIsRemoved() async throws {
        let (store, backend) = fixture(items: 1)
        backend.seed(account: Self.acct(1), data: Data([1]), synchronizable: true)
        let report = try await store.migrateToSynchronizable()
        #expect(report == KeychainMigrationReport(migrated: 0, alreadySynced: 1, failed: 0))
        #expect(backend.items.filter { $0.account == Self.acct(1) }.map(\.synchronizable) == [true])
    }

    @Test func aDifferingCloudCopyIsReplacedByTheLocalValueNotLost() async throws {
        let (store, backend) = fixture(items: 1)
        backend.seed(account: Self.acct(1), data: Data([99]), synchronizable: true)
        let report = try await store.migrateToSynchronizable()
        #expect(report == KeychainMigrationReport(migrated: 1, alreadySynced: 0, failed: 0))
        let rows = backend.items.filter { $0.account == Self.acct(1) }
        #expect(rows.count == 1 && rows[0].synchronizable && rows[0].data == Data([1]))
    }

    @Test func aFailureOnTheSecondItemIsReportedKeepsItsLocalCopyAndTheNextRunFinishesIt() async throws {
        let (store, backend) = fixture()
        backend.fail(.add, account: Self.acct(2), status: errSecInteractionNotAllowed)
        let first = try await store.migrateToSynchronizable()
        #expect(first == KeychainMigrationReport(migrated: 2, alreadySynced: 0, failed: 1))
        #expect(backend.items.contains { $0.account == Self.acct(2) && !$0.synchronizable })
        #expect(try await store.data(for: Self.acct(2)) == Data([2]))
        let second = try await store.migrateToSynchronizable()
        #expect(second == KeychainMigrationReport(migrated: 1, alreadySynced: 0, failed: 0))
        #expect(backend.items.filter { $0.account.hasPrefix("source.") }.allSatisfy { $0.synchronizable })
    }

    @Test func aFailedReadBackNeverDeletesTheLocalCopy() async throws {
        let (store, backend) = fixture(items: 1)
        backend.fail(.copy, account: Self.acct(1), match: .synchronizable, status: errSecItemNotFound)
        let report = try await store.migrateToSynchronizable()
        #expect(report.failed == 1 && report.migrated == 0)
        #expect(backend.items.contains { $0.account == Self.acct(1) && !$0.synchronizable })
    }

    @Test func aLockedKeychainFailsTheListingAndChangesNothing() async throws {
        let (store, backend) = fixture()
        let before = backend.items
        backend.failListing(status: errSecInteractionNotAllowed)
        await #expect(throws: KeychainError(status: errSecInteractionNotAllowed)) {
            _ = try await store.migrateToSynchronizable()
        }
        #expect(backend.items == before)
    }

    @Test func aMissingKeychainIsAnEmptyReport() async throws {
        let backend = InMemoryKeychainBackend()
        let store = KeychainSecretStore(service: Self.service, policy: .sourcesOnly, backend: backend)
        #expect(try await store.migrateToSynchronizable() == KeychainMigrationReport())
    }

    @Test func theListingIsScopedToDeviceOnlyItemsSoCloudItemsAreNeverReprocessed() async throws {
        let (store, backend) = fixture(items: 1)
        backend.seed(account: Self.acct(5), data: Data([5]), synchronizable: true)
        backend.resetCalls()
        _ = try await store.migrateToSynchronizable()
        let listing = backend.calls.first { $0.operation == .copy && $0.account == nil }
        #expect(listing?.match == .deviceOnly)
    }

    @Test func neverPolicyDoesNotMigrate() async throws {
        let backend = InMemoryKeychainBackend()
        backend.seed(account: Self.acct(1), data: Data([1]), synchronizable: false)
        let store = KeychainSecretStore(service: Self.service, policy: .never, backend: backend)
        #expect(try await store.migrateToSynchronizable() == KeychainMigrationReport())
        #expect(backend.items.allSatisfy { !$0.synchronizable })
    }

    @Test func otherServicesAreNotTouched() async throws {
        let (store, backend) = fixture(items: 1)
        backend.seed(service: "other.service", account: Self.acct(9), data: Data([9]), synchronizable: false)
        _ = try await store.migrateToSynchronizable()
        #expect(backend.items.contains { $0.service == "other.service" && !$0.synchronizable })
    }
}
