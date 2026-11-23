import Foundation
import Security
import Testing
@testable import Storage

@Suite struct KeychainServiceMigrationTests {
    private static func deleteService(_ service: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func services() -> (new: String, legacy: String) {
        let id = UUID().uuidString
        return ("com.emeraldpi.spotter.tests.\(id)", "com.emeraldpi.spotter.tests.legacy.\(id)")
    }

    @Test func defaultServiceIsTheNewIdentifier() async {
        #expect(KeychainSecretStore.defaultService == "com.emeraldpi.spotter.secrets")
        #expect(KeychainSecretStore.legacyService == "io.github.emeraldpi.Spotter.secrets")
        #expect(await KeychainSecretStore().service == "com.emeraldpi.spotter.secrets")
    }

    @Test func migrationCopiesThenDeletesLegacyItems() async throws {
        let (new, legacy) = Self.services()
        defer { Self.deleteService(new); Self.deleteService(legacy) }
        do {
            let key = Data((0..<32).map { UInt8($0) })
            let old = KeychainSecretStore(service: legacy)
            try await old.setData(Data("secret-a".utf8), for: "source.A")
            try await old.setData(key, for: "cache-key")

            let store = KeychainSecretStore(service: new, migratingFrom: legacy)
            #expect(try await store.data(for: "source.A") == Data("secret-a".utf8))
            #expect(try await store.data(for: "cache-key") == key)

            let after = KeychainSecretStore(service: legacy)
            #expect(try await after.data(for: "source.A") == nil)
            #expect(try await after.data(for: "cache-key") == nil)

            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: new,
                kSecAttrAccount as String: "source.A",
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
        } catch let error as KeychainError where error.status == -34018 {
            withKnownIssue("Keychain unavailable under swift test on this host (errSecMissingEntitlement)") {
                throw error
            }
        }
    }

    @Test func migrationKeepsAnExistingNewValue() async throws {
        let (new, legacy) = Self.services()
        defer { Self.deleteService(new); Self.deleteService(legacy) }
        do {
            try await KeychainSecretStore(service: new).setData(Data("new".utf8), for: "cache-key")
            try await KeychainSecretStore(service: legacy).setData(Data("old".utf8), for: "cache-key")

            let store = KeychainSecretStore(service: new, migratingFrom: legacy)
            #expect(try await store.data(for: "cache-key") == Data("new".utf8))
            #expect(try await KeychainSecretStore(service: legacy).data(for: "cache-key") == nil)
        } catch let error as KeychainError where error.status == -34018 {
            withKnownIssue("Keychain unavailable under swift test on this host (errSecMissingEntitlement)") {
                throw error
            }
        }
    }

    @Test func absentLegacyServiceIsANoOp() async throws {
        let (new, legacy) = Self.services()
        defer { Self.deleteService(new); Self.deleteService(legacy) }
        do {
            let store = KeychainSecretStore(service: new, migratingFrom: legacy)
            try await store.setData(Data("v".utf8), for: "a")
            #expect(try await store.data(for: "a") == Data("v".utf8))

            let same = KeychainSecretStore(service: new, migratingFrom: new)
            #expect(try await same.data(for: "a") == Data("v".utf8))
            try await same.setData(Data("w".utf8), for: "a")
            #expect(try await same.data(for: "a") == Data("w".utf8))
        } catch let error as KeychainError where error.status == -34018 {
            withKnownIssue("Keychain unavailable under swift test on this host (errSecMissingEntitlement)") {
                throw error
            }
        }
    }
}
