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
        let first = try await store.cacheKey()
        #expect(first.bitCount == 256)
        #expect(try await store.data(for: "cache-key")?.count == 32)
        #expect(try await store.cacheKey() == first)
    }

    @Test func concurrentFirstCacheKeyCallsAgree() async throws {
        let memory = InMemorySecretStore()
        async let a = memory.cacheKey()
        async let b = memory.cacheKey()
        async let c = memory.cacheKey()
        async let d = memory.cacheKey()
        async let e = memory.cacheKey()
        async let f = memory.cacheKey()
        async let g = memory.cacheKey()
        async let h = memory.cacheKey()
        let keys = try await [a, b, c, d, e, f, g, h]
        #expect(Set(keys.map { $0.withUnsafeBytes { Data($0) } }).count == 1)
    }

    @Test func concurrentFirstCacheKeyCallsAgreeKeychain() async throws {
        let service = "io.github.emeraldpi.Spotter.tests.\(UUID().uuidString)"
        defer { Self.deleteService(service) }
        let store = KeychainSecretStore(service: service)
        do {
            async let a = store.cacheKey()
            async let b = store.cacheKey()
            async let c = store.cacheKey()
            async let d = store.cacheKey()
            async let e = store.cacheKey()
            async let f = store.cacheKey()
            async let g = store.cacheKey()
            async let h = store.cacheKey()
            let keys = try await [a, b, c, d, e, f, g, h]
            #expect(Set(keys.map { $0.withUnsafeBytes { Data($0) } }).count == 1)
        } catch let error as KeychainError where error.status == -34018 {
            withKnownIssue("Keychain unavailable under swift test on this host (errSecMissingEntitlement)") {
                throw error
            }
        }
    }

    @Test func cacheKeyIsStable() async throws {
        let store = InMemorySecretStore()
        let first = try await store.cacheKey()
        let second = try await store.cacheKey()
        #expect(first == second)
        #expect(first.bitCount == 256)
    }
}
