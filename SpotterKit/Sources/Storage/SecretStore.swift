import CryptoKit
import Foundation
import Security
import SpotterModels

/// Stores small secrets (passwords, credential-bearing URLs, keys) by account name.
public protocol SecretStore: Sendable {
    func data(for account: String) async throws -> Data?
    /// Passing `nil` deletes the item.
    func setData(_ data: Data?, for account: String) async throws
    /// Stores `data` only if nothing exists yet; returns whatever is stored afterwards. Atomic per store.
    func storeIfAbsent(_ data: Data, for account: String) async throws -> Data
}

public extension SecretStore {
    func sourceSecrets(_ id: SourceID) async throws -> SourceSecrets? {
        guard let data = try await data(for: "source.\(id.rawValue.uuidString)") else { return nil }
        return try JSONDecoder().decode(SourceSecrets.self, from: data)
    }

    func setSourceSecrets(_ secrets: SourceSecrets?, for id: SourceID) async throws {
        let data = try secrets.map { try JSONEncoder().encode($0) }
        try await setData(data, for: "source.\(id.rawValue.uuidString)")
    }

    /// 256-bit key for the encrypted channel cache; created on first use. Racing first callers get the same key.
    func cacheKey() async throws -> SymmetricKey {
        let account = "cache-key"
        for _ in 0..<4 {
            if let existing = try await data(for: account) {
                if existing.count == 32 { return SymmetricKey(data: existing) }
                try await setData(nil, for: account)  // malformed: replace
            }
            let fresh = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            let stored = try await storeIfAbsent(fresh, for: account)
            if stored.count == 32 { return SymmetricKey(data: stored) }
        }
        throw KeychainError(status: errSecDecode)
    }
}
