import CryptoKit
import Foundation
import Testing
@testable import Storage

@Suite struct EncryptedFileStoreTests {
    struct Payload: Codable, Sendable, Equatable {
        var url: String
        var date: Date
    }

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "enc-\(UUID().uuidString)/nested/cache.bin")
    }

    @Test func encryptedRoundTrip() async throws {
        let provider = CacheKeyProvider(store: InMemorySecretStore())
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = EncryptedFileStore<Payload>(fileURL: url, keyProvider: { try await provider.key() })
        let value = Payload(url: "http://host/live/user/pass/1.ts", date: Date(timeIntervalSince1970: 1_700_000_000.5))
        try await store.save(value)
        #expect(try await store.load() == value)
        try await store.delete()
        #expect(try await store.load() == nil)
    }

    @Test func ciphertextHasNoPlaintext() async throws {
        let key = SymmetricKey(size: .bits256)
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
        let store = EncryptedFileStore<Payload>(fileURL: url, keyProvider: { key })
        try await store.save(Payload(url: "http://host/live/user/SECRET/1.ts", date: .now))
        let raw = try Data(contentsOf: url)
        #expect(raw.range(of: Data("SECRET".utf8)) == nil)
    }

    @Test func wrongKeyIsUnreadable() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent()) }
        let writer = EncryptedFileStore<Payload>(fileURL: url, keyProvider: { SymmetricKey(size: .bits256) })
        try await writer.save(Payload(url: "u", date: .now))
        let reader = EncryptedFileStore<Payload>(fileURL: url, keyProvider: { SymmetricKey(size: .bits256) })
        await #expect(throws: EncryptedFileStoreError.unreadable) {
            _ = try await reader.load()
        }
    }

    @Test func missingFileIsNil() async throws {
        let store = EncryptedFileStore<Payload>(fileURL: tempURL(), keyProvider: { SymmetricKey(size: .bits256) })
        #expect(try await store.load() == nil)
    }
}
