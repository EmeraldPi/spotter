import Foundation
import Security
import Testing

@testable import Storage

@Suite struct KeychainQueryTests {
    static let service = KeychainSecretStore.defaultService
    static let source = "source.11111111-1111-1111-1111-111111111111"

    private static func string(_ query: [String: Any], _ key: CFString) -> String? {
        query[key as String] as? String
    }

    // MARK: pure dictionaries

    @Test func readAnyVariantAsksForEitherCopyAndReturnsData() {
        let q = KeychainQuery.read(service: Self.service, account: Self.source, scope: .anyVariant, dataProtection: false)
        #expect(Self.string(q, kSecClass) == kSecClassGenericPassword as String)
        #expect(Self.string(q, kSecAttrService) == Self.service)
        #expect(Self.string(q, kSecAttrAccount) == Self.source)
        #expect(Self.string(q, kSecAttrSynchronizable) == kSecAttrSynchronizableAny as String)
        #expect(q[kSecReturnData as String] as? Bool == true)
        #expect(q[kSecReturnAttributes as String] as? Bool == true)
        #expect(Self.string(q, kSecMatchLimit) == kSecMatchLimitOne as String)
    }

    @Test func readScopesPinTheSynchronizableAttribute() {
        let local = KeychainQuery.read(service: Self.service, account: Self.source, scope: .deviceOnlyVariant, dataProtection: false)
        #expect(local[kSecAttrSynchronizable as String] as? Bool == false)
        let cloud = KeychainQuery.read(service: Self.service, account: Self.source, scope: .synchronizableVariant, dataProtection: false)
        #expect(cloud[kSecAttrSynchronizable as String] as? Bool == true)
    }

    @Test func listingScopesToTheDeviceOnlyVariantAndReturnsEverything() {
        let q = KeychainQuery.list(service: Self.service, scope: .deviceOnlyVariant, dataProtection: false)
        #expect(q[kSecAttrAccount as String] == nil)
        #expect(q[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(Self.string(q, kSecMatchLimit) == kSecMatchLimitAll as String)
        #expect(q[kSecReturnData as String] as? Bool == true)
        #expect(q[kSecReturnAttributes as String] as? Bool == true)
    }

    @Test func deleteAnyVariantRemovesLocalAndSynchronizableCopies() {
        let q = KeychainQuery.delete(service: Self.service, account: Self.source, scope: .anyVariant, dataProtection: false)
        #expect(Self.string(q, kSecAttrSynchronizable) == kSecAttrSynchronizableAny as String)
        #expect(q[kSecValueData as String] == nil)
    }

    @Test func deleteDeviceOnlyVariantNeverTargetsASynchronizableCopy() {
        let q = KeychainQuery.delete(service: Self.service, account: Self.source, scope: .deviceOnlyVariant, dataProtection: false)
        #expect(q[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(Self.string(q, kSecAttrSynchronizable) != kSecAttrSynchronizableAny as String)
    }

    @Test func addSynchronizableUsesAfterFirstUnlock() {
        let q = KeychainQuery.add(
            service: Self.service, account: Self.source, data: Data([1]), synchronizable: true, dataProtection: false)
        #expect(q[kSecAttrSynchronizable as String] as? Bool == true)
        #expect(Self.string(q, kSecAttrAccessible) == kSecAttrAccessibleAfterFirstUnlock as String)
        #expect(q[kSecValueData as String] as? Data == Data([1]))
    }

    @Test func addDeviceOnlyUsesThisDeviceOnlyAccessibility() {
        let q = KeychainQuery.add(
            service: Self.service, account: "cache-key", data: Data([2]), synchronizable: false, dataProtection: false)
        #expect(q[kSecAttrSynchronizable as String] as? Bool == false)
        #expect(Self.string(q, kSecAttrAccessible) == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func updateMatchesOneVariantAndCarriesCompatibleAccessibility() {
        let match = KeychainQuery.updateMatch(
            service: Self.service, account: Self.source, synchronizable: true, dataProtection: false)
        #expect(match[kSecAttrSynchronizable as String] as? Bool == true)
        let cloud = KeychainQuery.updateAttributes(data: Data([3]), synchronizable: true)
        #expect(cloud[kSecValueData as String] as? Data == Data([3]))
        #expect(Self.string(cloud, kSecAttrAccessible) == kSecAttrAccessibleAfterFirstUnlock as String)
        let local = KeychainQuery.updateAttributes(data: Data([3]), synchronizable: false)
        #expect(Self.string(local, kSecAttrAccessible) == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func dataProtectionKeychainIsSetOnEveryOperationWhenRequested() {
        let on = true, off = false
        for flag in [on, off] {
            let dicts: [[String: Any]] = [
                KeychainQuery.read(service: Self.service, account: Self.source, scope: .anyVariant, dataProtection: flag),
                KeychainQuery.list(service: Self.service, scope: .deviceOnlyVariant, dataProtection: flag),
                KeychainQuery.delete(service: Self.service, account: Self.source, scope: .anyVariant, dataProtection: flag),
                KeychainQuery.add(service: Self.service, account: Self.source, data: Data(), synchronizable: true, dataProtection: flag),
                KeychainQuery.updateMatch(service: Self.service, account: Self.source, synchronizable: false, dataProtection: flag),
            ]
            for q in dicts {
                #expect((q[kSecUseDataProtectionKeychain as String] as? Bool) == (flag ? true : nil))
            }
        }
    }

    // MARK: policy

    @Test func neverMakesNothingSynchronizable() {
        for account in [Self.source, "cache-key", "sync-enabled", "anything"] {
            #expect(!KeychainSyncPolicy.never.isSynchronizable(account: account))
        }
    }

    @Test func sourcesOnlyMakesOnlySourceAccountsSynchronizable() {
        let policy = KeychainSyncPolicy.sourcesOnly
        #expect(policy.isSynchronizable(account: Self.source))
        #expect(!policy.isSynchronizable(account: "cache-key"))
        #expect(!policy.isSynchronizable(account: "sync-enabled"))
        #expect(!policy.isSynchronizable(account: "other"))
        #expect(!policy.isSynchronizable(account: "xsource.1"))
    }

    // MARK: store x policy against the in-memory backend

    private func store(_ policy: KeychainSyncPolicy, _ backend: InMemoryKeychainBackend) -> KeychainSecretStore {
        KeychainSecretStore(service: Self.service, policy: policy, backend: backend)
    }

    @Test func neverPolicyWritesOnlyDeviceOnlyItems() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.never, backend)
        try await s.setData(Data([1]), for: Self.source)
        try await s.setData(Data([2]), for: "cache-key")
        #expect(backend.items.allSatisfy { !$0.synchronizable })
        #expect(backend.items.allSatisfy { $0.accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String })
        #expect(try await s.data(for: Self.source) == Data([1]))
    }

    @Test func sourcesOnlyWritesSourcesSynchronizableAndEverythingElseDeviceOnly() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.sourcesOnly, backend)
        try await s.setData(Data([1]), for: Self.source)
        try await s.setData(Data([2]), for: "cache-key")
        _ = try await s.storeIfAbsent(Data([3]), for: "sync-enabled")
        let byAccount = Dictionary(uniqueKeysWithValues: backend.items.map { ($0.account, $0) })
        #expect(byAccount[Self.source]?.synchronizable == true)
        #expect(byAccount[Self.source]?.accessible == kSecAttrAccessibleAfterFirstUnlock as String)
        #expect(byAccount["cache-key"]?.synchronizable == false)
        #expect(byAccount["sync-enabled"]?.synchronizable == false)
    }

    @Test func theSyncEnabledFlagAndCacheKeyStayDeviceOnlyAndAtomicUnderSourcesOnly() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.sourcesOnly, backend)
        let flag = SyncEnabledFlag(store: s)
        #expect(try await flag.writeIfMissing(false) == false)
        #expect(try await flag.writeIfMissing(true) == false)  // atomic: the first write stands
        let keys = CacheKeyProvider(store: s)
        _ = try await keys.key()
        #expect(backend.items.filter { $0.account == "sync-enabled" || $0.account == "cache-key" }.count == 2)
        #expect(backend.items.allSatisfy { !$0.synchronizable })
    }

    @Test func readFindsEitherVariantAndPrefersTheDeviceOnlyCopy() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.sourcesOnly, backend)
        backend.seed(account: Self.source, data: Data([9]), synchronizable: true)
        #expect(try await s.data(for: Self.source) == Data([9]))
        backend.seed(account: Self.source, data: Data([7]), synchronizable: false)
        #expect(try await s.data(for: Self.source) == Data([7]))
        #expect(try await s.data(for: "missing") == nil)
    }

    @Test func nilWriteWithSyncOnDeletesBothVariants() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.sourcesOnly, backend)
        backend.seed(account: Self.source, data: Data([1]), synchronizable: true)
        backend.seed(account: Self.source, data: Data([2]), synchronizable: false)
        try await s.setData(nil, for: Self.source)
        #expect(backend.items.isEmpty)
        try await s.setData(nil, for: Self.source)  // missing is fine
    }

    @Test func nilWriteWithSyncOffDeletesOnlyTheDeviceOnlyVariantAndLeavesTheSynchronizableCopy() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.never, backend)
        backend.seed(account: Self.source, data: Data([1]), synchronizable: true)
        backend.seed(account: Self.source, data: Data([2]), synchronizable: false)
        backend.resetCalls()
        try await s.setData(nil, for: Self.source)
        #expect(backend.items.map(\.synchronizable) == [true])
        #expect(backend.calls.filter { $0.operation == .delete }.allSatisfy { $0.match == .deviceOnly })
    }

    @Test func offWriteNeverTouchesTheSynchronizableCopyAndReadsTheNewLocalValue() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.never, backend)
        backend.seed(account: Self.source, data: Data([1]), synchronizable: true)
        try await s.setData(Data([5]), for: Self.source)
        #expect(backend.items.first { $0.synchronizable }?.data == Data([1]))
        #expect(try await s.data(for: Self.source) == Data([5]))
    }

    @Test func syncedWriteRemovesAShadowingDeviceOnlyCopy() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.sourcesOnly, backend)
        backend.seed(account: Self.source, data: Data([1]), synchronizable: false)
        try await s.setData(Data([4]), for: Self.source)
        #expect(backend.items.count == 1)
        #expect(backend.items[0].synchronizable)
        #expect(try await s.data(for: Self.source) == Data([4]))
        try await s.setData(Data([6]), for: Self.source)  // update path
        #expect(try await s.data(for: Self.source) == Data([6]))
    }

    @Test func failuresSurfaceAsKeychainErrorWithTheStatusOnly() async {
        let backend = InMemoryKeychainBackend()
        let s = store(.sourcesOnly, backend)
        backend.fail(.copy, status: errSecInteractionNotAllowed, times: 10)
        await #expect(throws: KeychainError(status: errSecInteractionNotAllowed)) { _ = try await s.data(for: Self.source) }
    }

    @Test func cacheKeyIsNeverRewrittenSynchronizableByAnyOperation() async throws {
        let backend = InMemoryKeychainBackend()
        let s = store(.sourcesOnly, backend)
        try await s.setData(Data([1]), for: "cache-key")
        try await s.setData(Data([2]), for: "cache-key")
        _ = try await s.storeIfAbsent(Data([3]), for: "cache-key")
        #expect(backend.items.count == 1)
        #expect(backend.items[0].synchronizable == false)
        #expect(backend.items[0].data == Data([2]))
    }
}

@Suite struct KeychainReservedAccountTests {
    static let service = KeychainSecretStore.defaultService

    @Test(arguments: ["cache-key", "sync-enabled"])
    func aSynchronizableDecoyIsNeverAcceptedForAReservedAccount(account: String) async throws {
        for policy in [KeychainSyncPolicy.never, .sourcesOnly] {
            let backend = InMemoryKeychainBackend()
            backend.seed(account: account, data: Data([6]), synchronizable: true)
            let store = KeychainSecretStore(policy: policy, backend: backend)
            #expect(try await store.data(for: account) == nil)
            // The device-only creation path is untouched by the decoy.
            #expect(try await store.storeIfAbsent(Data([1]), for: account) == Data([1]))
            #expect(try await store.data(for: account) == Data([1]))
            #expect(backend.items.filter { !$0.synchronizable }.count == 1)
        }
    }

    @Test func theSyncEnabledFlagIgnoresADecoy() async throws {
        let backend = InMemoryKeychainBackend()
        backend.seed(account: SyncEnabledFlag.account, data: Data("1".utf8), synchronizable: true)
        let flag = SyncEnabledFlag(store: KeychainSecretStore(policy: .sourcesOnly, backend: backend))
        #expect(try await flag.read() == nil)
    }

    @Test func anyNonSourceAccountIsDeviceOnlyOnReads() async throws {
        let backend = InMemoryKeychainBackend()
        backend.seed(account: "other", data: Data([4]), synchronizable: true)
        let store = KeychainSecretStore(policy: .sourcesOnly, backend: backend)
        #expect(try await store.data(for: "other") == nil)
    }
}
