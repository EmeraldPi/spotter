import Foundation
import SpotterModels

/// Persists the sources list, per-source secrets, and each source's channel and guide caches.
///
/// Channel URLs (and discovered guide URLs) can embed credentials, so they live only in the encrypted
/// `channels.bin`; guide icon URLs can too, so the guide lives in the encrypted `guide.bin`. `sources.json` holds no secrets.
public actor SourceLibrary {
    private struct SourcesFile: Codable, Sendable {
        struct StatusEntry: Codable, Sendable {
            var id: SourceID
            var status: SourceStatus
        }
        var sources: [Source]
        var statuses: [StatusEntry]
        /// Sources removed from the list whose secrets/cache cleanup hasn't been confirmed yet.
        var pendingDeletions: [SourceID]

        init(sources: [Source], statuses: [StatusEntry], pendingDeletions: [SourceID]) {
            self.sources = sources
            self.statuses = statuses
            self.pendingDeletions = pendingDeletions
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            sources = try container.decode([Source].self, forKey: .sources)
            statuses = try container.decode([StatusEntry].self, forKey: .statuses)
            pendingDeletions = try container.decodeIfPresent([SourceID].self, forKey: .pendingDeletions) ?? []
        }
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
    /// Where the sources file lives on disk, for `quarantineSourcesFile()`; `nil` when the store isn't a plain file.
    private let quarantineURL: URL?
    private let sourcesFileStore: any SourcesFileStoring
    private let cacheRoot: @Sendable (SourceID) -> URL
    private let keyProvider: CacheKeyProvider
    /// Per-source serial chain: each operation waits for the previous one for the same source.
    private var tails: [SourceID: Task<Void, Never>] = [:]
    /// Operations started or waiting per source; entries (and finished chains) are removed at zero.
    private var pending: [SourceID: Int] = [:]
    /// Deleted source ids (UUIDs are never reused); later writes for them are no-ops.
    private var deleted: Set<SourceID> = []

    public init(
        secrets: any SecretStore,
        sourcesFile: URL = StorageLocation.sourcesFile,
        cacheRoot: @escaping @Sendable (SourceID) -> URL = StorageLocation.sourceCacheDirectory
    ) {
        self.init(
            secrets: secrets, sourcesFileStore: FileSourcesStore(fileURL: sourcesFile), quarantineURL: sourcesFile,
            cacheRoot: cacheRoot)
    }

    /// `quarantineURL` is the on-disk file `quarantineSourcesFile()` may move aside; with `nil` that call throws.
    public init(
        secrets: any SecretStore,
        sourcesFileStore: any SourcesFileStoring,
        quarantineURL: URL?,
        cacheRoot: @escaping @Sendable (SourceID) -> URL
    ) {
        self.secretStore = secrets
        self.sourcesFileStore = sourcesFileStore
        self.quarantineURL = quarantineURL
        self.cacheRoot = cacheRoot
        self.keyProvider = CacheKeyProvider(store: secrets)
    }

    /// `origin` is `.missing` only when there is no file at all; an unreadable file throws.
    public func load() async throws -> (
        sources: [Source], statuses: [SourceID: SourceStatus], pendingDeletions: [SourceID],
        origin: SourcesLoadOrigin
    ) {
        guard let data = try await sourcesFileStore.loadData() else { return ([], [:], [], .missing) }
        let file = try SourcesFileCoding.makeDecoder().decode(SourcesFile.self, from: data)
        var statuses: [SourceID: SourceStatus] = [:]
        for entry in file.statuses { statuses[entry.id] = entry.status }
        return (file.sources, statuses, file.pendingDeletions, .file)
    }

    /// Moves an unreadable `sources.json` aside to `sources.unreadable.json` (replacing an older copy)
    /// so a later save can't destroy it. No-op when the file doesn't exist.
    public func quarantineSourcesFile() throws {
        guard let sourcesFile = quarantineURL else { throw SourceProblem.storage }
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: sourcesFile.path(percentEncoded: false)) else { return }
        let copy = sourcesFile.deletingLastPathComponent().appending(path: "sources.unreadable.json")
        if fileManager.fileExists(atPath: copy.path(percentEncoded: false)) { try fileManager.removeItem(at: copy) }
        try fileManager.moveItem(at: sourcesFile, to: copy)
    }

    public func save(
        sources: [Source], statuses: [SourceID: SourceStatus], pendingDeletions: [SourceID] = []
    ) async throws {
        let entries = sources.compactMap { source in
            statuses[source.id].map { SourcesFile.StatusEntry(id: source.id, status: $0) }
        }
        let file = SourcesFile(sources: sources, statuses: entries, pendingDeletions: pendingDeletions)
        try await sourcesFileStore.saveData(try SourcesFileCoding.makeEncoder().encode(file))
    }

    public func secrets(for id: SourceID) async throws -> SourceSecrets? {
        try await secretStore.sourceSecrets(id)
    }

    public func setSecrets(_ secrets: SourceSecrets?, for id: SourceID) async throws {
        try await serialized(id) { lib in
            guard !lib.deleted.contains(id) else { return }
            try await lib.secretStore.setSourceSecrets(secrets, for: id)
        }
    }

    /// An unreadable or undecodable cache file (key lost, corruption) is deleted and treated as missing.
    /// Returns `nil` only when both files are missing.
    public func cache(for id: SourceID) async throws -> SourceCache? {
        try await serialized(id) { lib in try await lib.readCache(for: id) }
    }

    private func readCache(for id: SourceID) async throws -> SourceCache? {
        var channelsFile: ChannelsFile?
        let encrypted = channelsStore(for: id)
        do {
            channelsFile = try await encrypted.load()
        } catch EncryptedFileStoreError.unreadable {
            try await encrypted.delete()
        }

        // Older builds wrote a plaintext `guide.json`; drop it rather than read icon URLs back from it.
        let legacy = cacheRoot(id).appending(path: "guide.json")
        do {
            try FileManager.default.removeItem(at: legacy)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            // Nothing to remove.
        }

        var guideFile: GuideFile?
        let encryptedGuide = guideStore(for: id)
        do {
            guideFile = try await encryptedGuide.load()
        } catch EncryptedFileStoreError.unreadable {
            try await encryptedGuide.delete()
        }

        guard channelsFile != nil || guideFile != nil else { return nil }
        return SourceCache(
            channels: channelsFile?.channels ?? [],
            discoveredGuideURLs: channelsFile?.discoveredGuideURLs ?? [],
            guideChannels: guideFile?.guideChannels ?? [],
            programmes: guideFile?.programmes ?? [])
    }

    public func saveChannels(_ channels: [Channel], discoveredGuideURLs: [URL], for id: SourceID) async throws {
        try await serialized(id) { lib in
            guard !lib.deleted.contains(id) else { return }
            try await lib.channelsStore(for: id).save(
                ChannelsFile(channels: channels, discoveredGuideURLs: discoveredGuideURLs))
        }
    }

    /// Removes only the channel cache (used to undo a first write). Missing is fine.
    public func deleteChannels(for id: SourceID) async throws {
        try await serialized(id) { lib in
            guard !lib.deleted.contains(id) else { return }
            try await lib.channelsStore(for: id).delete()
        }
    }

    public func saveGuide(channels: [GuideChannel], programmes: [Programme], for id: SourceID) async throws {
        try await serialized(id) { lib in
            guard !lib.deleted.contains(id) else { return }
            try await lib.guideStore(for: id).save(GuideFile(guideChannels: channels, programmes: programmes))
        }
    }

    /// Removes the source's secrets and its whole cache directory. Safe to call repeatedly.
    /// Every step is attempted even if an earlier one fails; the first error is thrown at the end.
    public func delete(_ id: SourceID) async throws {
        try await serialized(id) { lib in
            lib.deleted.insert(id)
            var firstError: (any Error)?
            do { try await lib.secretStore.setSourceSecrets(nil, for: id) } catch { firstError = error }
            do {
                try FileManager.default.removeItem(at: lib.cacheRoot(id))
            } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
                // Already gone.
            } catch {
                firstError = firstError ?? error
            }
            if let firstError { throw firstError }
        }
    }

    /// Test hook: operations started or waiting on this source's chain.
    func queuedOperationCount(for id: SourceID) -> Int { pending[id, default: 0] }

    /// Runs `work` after every earlier operation for `id` has finished; errors propagate to the caller.
    private func serialized<T: Sendable>(
        _ id: SourceID, _ work: @escaping @Sendable (isolated SourceLibrary) async throws -> T
    ) async throws -> T {
        pending[id, default: 0] += 1
        let previous = tails[id]
        let task = Task { () -> Result<T, any Error> in
            await previous?.value
            do { return .success(try await work(self)) } catch { return .failure(error) }
        }
        tails[id] = Task { _ = await task.value }
        let result = await task.value
        let remaining = pending[id, default: 1] - 1
        if remaining <= 0 {
            pending[id] = nil
            tails[id] = nil
        } else {
            pending[id] = remaining
        }
        return try result.get()
    }

    private func guideStore(for id: SourceID) -> EncryptedFileStore<GuideFile> {
        let provider = keyProvider
        return EncryptedFileStore(
            fileURL: cacheRoot(id).appending(path: "guide.bin"),
            keyProvider: { try await provider.key() })
    }

    private func channelsStore(for id: SourceID) -> EncryptedFileStore<ChannelsFile> {
        let provider = keyProvider
        return EncryptedFileStore(
            fileURL: cacheRoot(id).appending(path: "channels.bin"),
            keyProvider: { try await provider.key() })
    }
}
