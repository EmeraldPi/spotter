import CryptoKit
import Foundation
import Security

/// Supplies the 256-bit key that encrypts the channel cache, creating (or repairing) it on first use.
///
/// Create exactly one provider per secret store in the app. It memoizes a single in-flight task, so concurrent
/// callers always get the same key; a failed attempt is cleared so the next call retries.
public actor CacheKeyProvider {
    private static let account = "cache-key"

    private let store: any SecretStore
    private var task: Task<SymmetricKey, any Error>?

    public init(store: any SecretStore) {
        self.store = store
    }

    public func key() async throws -> SymmetricKey {
        if let task {
            return try await task.value
        }
        let store = store
        let task = Task { try await Self.loadOrCreate(in: store) }
        self.task = task
        do {
            return try await task.value
        } catch {
            self.task = nil
            throw error
        }
    }

    private static func loadOrCreate(in store: any SecretStore) async throws -> SymmetricKey {
        if let existing = try await store.data(for: account) {
            if existing.count == 32 { return SymmetricKey(data: existing) }
            try await store.setData(nil, for: account)  // malformed: replace
        }
        let fresh = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let stored = try await store.storeIfAbsent(fresh, for: account)
        guard stored.count == 32 else { throw KeychainError(status: errSecDecode) }
        return SymmetricKey(data: stored)
    }
}
