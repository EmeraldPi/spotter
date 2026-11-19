import Foundation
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

    @Test func keychainRoundTripAndDelete() async throws {
        let store = KeychainSecretStore(service: "io.github.emeraldpi.Spotter.tests.\(UUID().uuidString)")
        let account = "acct"
        do {
            try await store.setData(Data("one".utf8), for: account)
            try await store.setData(Data("two".utf8), for: account)
            #expect(try await store.data(for: account) == Data("two".utf8))
            try await store.setData(nil, for: account)
            #expect(try await store.data(for: account) == nil)
        } catch let error as KeychainError where error.status == -34018 {
            withKnownIssue("Keychain unavailable under swift test on this host (errSecMissingEntitlement)") {
                throw error
            }
        }
        try? await store.setData(nil, for: account)
    }

    @Test func cacheKeyIsStable() async throws {
        let store = InMemorySecretStore()
        let first = try await store.cacheKey()
        let second = try await store.cacheKey()
        #expect(first == second)
        #expect(first.bitCount == 256)
    }
}
