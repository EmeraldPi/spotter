import Foundation
import Security
import Testing
import SpotterModels
@testable import Storage

@Suite struct SecretStoreTests {
    @Test func inMemoryRoundTripAndDelete() async throws {
        let store = InMemorySecretStore()
        #expect(try await store.data(for: "a") == nil)
        try await store.setData(Data("x".utf8), for: "a")
        #expect(try await store.data(for: "a") == Data("x".utf8))
        try await store.setData(nil, for: "a")
        #expect(try await store.data(for: "a") == nil)

        let id = SourceID.new()
        let secrets = SourceSecrets(
            xtreamPassword: "pw", m3uURL: URL(string: "http://h/p.m3u?token=SECRET"), guideOverrideURL: nil)
        try await store.setSourceSecrets(secrets, for: id)
        #expect(try await store.sourceSecrets(id) == secrets)
        try await store.setSourceSecrets(nil, for: id)
        #expect(try await store.sourceSecrets(id) == nil)
    }

    @Test func defaultServiceIsTheReleaseIdentifier() {
        #expect(KeychainSecretStore.defaultService == "com.emeraldpi.spotter.secrets")
    }

    private static func deleteService(_ service: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }

    @Test func keychainRoundTripAndDelete() async throws {
        let service = "io.github.emeraldpi.Spotter.tests.\(UUID().uuidString)"
        defer { Self.deleteService(service) }
        let store = KeychainSecretStore(service: service)
        let account = "acct"
        do {
            try await store.setData(Data("one".utf8), for: account)
            try await store.setData(Data("two".utf8), for: account)
            #expect(try await store.data(for: account) == Data("two".utf8))

            // Accessibility must be enforced after an update too (legacy macOS keychain may not report it).
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnAttributes as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var result: CFTypeRef?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
                let attributes = result as? [String: Any],
                let accessible = attributes[kSecAttrAccessible as String] as? String
            {
                #expect(accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
            }

            try await store.setData(nil, for: account)
            #expect(try await store.data(for: account) == nil)
        } catch let error as KeychainError where error.status == -34018 {
            withKnownIssue("Keychain unavailable under swift test on this host (errSecMissingEntitlement)") {
                throw error
            }
        }
    }

    @Test func malformedCacheKeyIsRepaired() async throws {
        let store = InMemorySecretStore()
        try await store.setData(Data([1, 2, 3, 4, 5]), for: "cache-key")
        let provider = CacheKeyProvider(store: store)
        let first = try await provider.key()
        #expect(first.bitCount == 256)
        #expect(try await store.data(for: "cache-key")?.count == 32)
        #expect(try await provider.key() == first)
    }

    @Test func concurrentRepairOfMalformedKeyAgrees() async throws {
        let store = InMemorySecretStore()
        try await store.setData(Data([1, 2, 3, 4, 5]), for: "cache-key")
        let provider = CacheKeyProvider(store: store)
        async let a = provider.key()
        async let b = provider.key()
        async let c = provider.key()
        async let d = provider.key()
        async let e = provider.key()
        async let f = provider.key()
        async let g = provider.key()
        async let h = provider.key()
        let keys = try await [a, b, c, d, e, f, g, h].map { $0.withUnsafeBytes { Data($0) } }
        #expect(Set(keys).count == 1)
        let stored = try await store.data(for: "cache-key")
        #expect(stored?.count == 32)
        #expect(stored == keys[0])
    }

    @Test func concurrentFirstCacheKeyCallsAgree() async throws {
        let memory = CacheKeyProvider(store: InMemorySecretStore())
        async let a = memory.key()
        async let b = memory.key()
        async let c = memory.key()
        async let d = memory.key()
        async let e = memory.key()
        async let f = memory.key()
        async let g = memory.key()
        async let h = memory.key()
        let keys = try await [a, b, c, d, e, f, g, h]
        #expect(Set(keys.map { $0.withUnsafeBytes { Data($0) } }).count == 1)
    }

    @Test func concurrentFirstCacheKeyCallsAgreeKeychain() async throws {
        let service = "io.github.emeraldpi.Spotter.tests.\(UUID().uuidString)"
        defer { Self.deleteService(service) }
        let provider = CacheKeyProvider(store: KeychainSecretStore(service: service))
        do {
            async let a = provider.key()
            async let b = provider.key()
            async let c = provider.key()
            async let d = provider.key()
            async let e = provider.key()
            async let f = provider.key()
            async let g = provider.key()
            async let h = provider.key()
            let keys = try await [a, b, c, d, e, f, g, h]
            #expect(Set(keys.map { $0.withUnsafeBytes { Data($0) } }).count == 1)
        } catch let error as KeychainError where error.status == -34018 {
            withKnownIssue("Keychain unavailable under swift test on this host (errSecMissingEntitlement)") {
                throw error
            }
        }
    }

    @Test func cacheKeyIsStable() async throws {
        let provider = CacheKeyProvider(store: InMemorySecretStore())
        let first = try await provider.key()
        let second = try await provider.key()
        #expect(first == second)
        #expect(first.bitCount == 256)
    }
}
