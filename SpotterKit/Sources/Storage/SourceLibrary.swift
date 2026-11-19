import Foundation
import SpotterModels

/// Persists the sources list, per-source secrets, and each source's channel and guide caches.
///
/// Channel URLs (and discovered guide URLs) can embed credentials, so they live only in the encrypted
/// `channels.bin`. `sources.json` and `guide.json` never contain secrets.
public actor SourceLibrary {
    private struct SourcesFile: Codable, Sendable {
        struct StatusEntry: Codable, Sendable {
            var id: SourceID
            var status: SourceStatus
        }
        var sources: [Source]
        var statuses: [StatusEntry]
    }

    private struct ChannelsFile: Codable, Sendable {
        var channels: [Channel]
        var discoveredGuideURLs: [URL]
    }

    private struct GuideFile: Codable, Sendable {
        var guideChannels: [GuideChannel]
        var programmes: [Programme]
    }

    private let secretStore: any SecretStore
    private let sourcesStore: JSONFileStore<SourcesFile>
    private let cacheRoot: @Sendable (SourceID) -> URL
    private let keyProvider: CacheKeyProvider

    public init(
        secrets: any SecretStore,
        sourcesFile: URL = StorageLocation.sourcesFile,
        cacheRoot: @escaping @Sendable (SourceID) -> URL = StorageLocation.sourceCacheDirectory
    ) {
        self.secretStore = secrets
        self.sourcesStore = JSONFileStore(fileURL: sourcesFile)
        self.cacheRoot = cacheRoot
        self.keyProvider = CacheKeyProvider(store: secrets)
    }

    public func load() async throws -> (sources: [Source], statuses: [SourceID: SourceStatus]) {
        guard let file = try await sourcesStore.load() else { return ([], [:]) }
        var statuses: [SourceID: SourceStatus] = [:]
        for entry in file.statuses { statuses[entry.id] = entry.status }
        return (file.sources, statuses)
    }

    public func save(sources: [Source], statuses: [SourceID: SourceStatus]) async throws {
        let entries = sources.compactMap { source in
            statuses[source.id].map { SourcesFile.StatusEntry(id: source.id, status: $0) }
        }
        try await sourcesStore.save(SourcesFile(sources: sources, statuses: entries))
    }

    public func secrets(for id: SourceID) async throws -> SourceSecrets? {
        try await secretStore.sourceSecrets(id)
    }

    public func setSecrets(_ secrets: SourceSecrets?, for id: SourceID) async throws {
        try await secretStore.setSourceSecrets(secrets, for: id)
    }

    /// An unreadable or undecodable cache file (key lost, corruption) is deleted and treated as missing.
    /// Returns `nil` only when both files are missing.
    public func cache(for id: SourceID) async throws -> SourceCache? {
        var channelsFile: ChannelsFile?
        let encrypted = channelsStore(for: id)
        do {
            channelsFile = try await encrypted.load()
        } catch EncryptedFileStoreError.unreadable {
            try await encrypted.delete()
        }

        var guideFile: GuideFile?
        let plain = guideStore(for: id)
        do {
            guideFile = try await plain.load()
        } catch is DecodingError {
            try? FileManager.default.removeItem(at: guideURL(for: id))
        }

        guard channelsFile != nil || guideFile != nil else { return nil }
        return SourceCache(
            channels: channelsFile?.channels ?? [],
            discoveredGuideURLs: channelsFile?.discoveredGuideURLs ?? [],
            guideChannels: guideFile?.guideChannels ?? [],
            programmes: guideFile?.programmes ?? [])
    }

    public func saveChannels(_ channels: [Channel], discoveredGuideURLs: [URL], for id: SourceID) async throws {
        try await channelsStore(for: id).save(
            ChannelsFile(channels: channels, discoveredGuideURLs: discoveredGuideURLs))
    }

    public func saveGuide(channels: [GuideChannel], programmes: [Programme], for id: SourceID) async throws {
        try await guideStore(for: id).save(GuideFile(guideChannels: channels, programmes: programmes))
    }

    /// Removes the source's secrets and its whole cache directory. Safe to call repeatedly.
    public func delete(_ id: SourceID) async throws {
        try await secretStore.setSourceSecrets(nil, for: id)
        do {
            try FileManager.default.removeItem(at: cacheRoot(id))
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
    }

    private func guideURL(for id: SourceID) -> URL {
        cacheRoot(id).appending(path: "guide.json")
    }

    private func guideStore(for id: SourceID) -> JSONFileStore<GuideFile> {
        JSONFileStore(fileURL: guideURL(for: id))
    }

    private func channelsStore(for id: SourceID) -> EncryptedFileStore<ChannelsFile> {
        let provider = keyProvider
        return EncryptedFileStore(
            fileURL: cacheRoot(id).appending(path: "channels.bin"),
            keyProvider: { try await provider.key() })
    }
}
