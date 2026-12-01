import Foundation
import Testing
@testable import Storage

@Suite struct SyncEnabledFlagTests {
    @Test func missingReadsNil() async throws {
        let flag = SyncEnabledFlag(store: InMemorySecretStore())
        #expect(try await flag.read() == nil)
    }

    @Test func roundTripsBothValues() async throws {
        let flag = SyncEnabledFlag(store: InMemorySecretStore())
        try await flag.write(false)
        #expect(try await flag.read() == false)
        try await flag.write(true)
        #expect(try await flag.read() == true)
    }

    @Test func writeIfMissingNeverOverwritesAnExplicitValue() async throws {
        let flag = SyncEnabledFlag(store: InMemorySecretStore())
        #expect(try await flag.writeIfMissing(false) == false)
        try await flag.write(true)
        #expect(try await flag.writeIfMissing(false) == true)
        #expect(try await flag.read() == true)
    }

    @Test func aDamagedValueIsUnreadableNotOn() async throws {
        let store = InMemorySecretStore()
        try await store.setData(Data("maybe".utf8), for: SyncEnabledFlag.account)
        let flag = SyncEnabledFlag(store: store)
        await #expect(throws: SyncEnabledFlagError.damaged) { _ = try await flag.read() }
    }

    @Test func aStoreFailureOtherThanNotFoundPropagates() async {
        let flag = SyncEnabledFlag(store: FailingSecretStore())
        await #expect(throws: KeychainError.self) { _ = try await flag.read() }
        await #expect(throws: KeychainError.self) { try await flag.write(true) }
    }

    @Test func accountIsNotASourceAccountSoItNeverBecomesSynchronizable() {
        // Task 7's `.sourcesOnly` policy makes only `source.`-prefixed accounts synchronizable.
        #expect(SyncEnabledFlag.account == "sync-enabled")
        #expect(!SyncEnabledFlag.account.hasPrefix("source."))
    }

    @Test func syncStateFileLivesBesideTheOtherPersistentStores() {
        #expect(StorageLocation.syncStateFile.lastPathComponent == "sync.json")
        #expect(
            StorageLocation.syncStateFile.deletingLastPathComponent()
                == StorageLocation.preferencesFile.deletingLastPathComponent())
    }
}

private struct FailingSecretStore: SecretStore {
    func data(for account: String) async throws -> Data? { throw KeychainError(status: -25308) }  // interaction not allowed
    func setData(_ data: Data?, for account: String) async throws { throw KeychainError(status: -25308) }
    func storeIfAbsent(_ data: Data, for account: String) async throws -> Data { throw KeychainError(status: -25308) }
}
