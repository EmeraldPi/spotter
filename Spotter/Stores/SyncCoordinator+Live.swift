import CloudSync
import Foundation
import Storage

extension SyncCoordinator {
    /// The production composition: the real key-value adapter, account probe and CloudKit transport over the
    /// device Keychain. ONLY the app's non-demo, non-test-host path may call this.
    static func live(
        preferences: PreferencesStore, sources: SourcesStore, matches: MatchStore,
        keychain: KeychainSecretStore, library: SourceLibrary
    ) -> SyncCoordinator {
        let state = SyncLocalStateStore(fileURL: StorageLocation.syncStateFile, flag: SyncEnabledFlag(store: keychain))
        let kvs = UbiquitousKeyValueStore()
        let engine = SyncEngine(store: kvs, account: UbiquityAccountProbe(), state: state)
        return SyncCoordinator(
            engine: engine, store: kvs, stateStore: state, transport: CloudKitSecretsTransport(),
            secretStore: keychain, loadSecrets: { try await library.secrets(for: $0) },
            secretStateFile: StorageLocation.syncStateFile.deletingLastPathComponent()
                .appending(path: "sync-secrets.json"),
            preferences: preferences, sources: sources, matches: matches,
            applyPolicy: { await keychain.setPolicy($0) },
            migrateKeychain: { try await keychain.migrateToSynchronizable() })
    }

    /// The demo and unit-test host: inert, over an in-memory cloud. It never constructs the real key-value
    /// adapter, the real account probe or the CloudKit transport, and `start()` does nothing.
    static func disabled(preferences: PreferencesStore, sources: SourcesStore, matches: MatchStore) -> SyncCoordinator {
        let file = URL.temporaryDirectory.appending(path: "spotter-sync-disabled-\(UUID().uuidString)/sync.json")
        let state = SyncLocalStateStore(fileURL: file, flag: InMemorySyncEnabledFlag(value: false))
        let kvs = InMemoryCloud().device()
        let engine = SyncEngine(store: kvs, account: InMemoryAccountProbe(.unavailable), state: state)
        return SyncCoordinator(
            engine: engine, store: kvs, stateStore: state,
            transport: InMemorySecretsTransport(cloud: InMemorySecretsCloud()), secretStore: InMemorySecretStore(),
            loadSecrets: { _ in nil },
            secretStateFile: file.deletingLastPathComponent().appending(path: "sync-secrets.json"),
            preferences: preferences, sources: sources, matches: matches, inert: true)
    }
}
