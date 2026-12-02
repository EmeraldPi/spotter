import Foundation
import Matching
import Observation
import SpotterModels
import Storage

@MainActor @Observable
final class MatchStore {
    private(set) var results: [String: GameMatches] = [:]
    private(set) var isMatching = false
    /// `contentRevision` of the last pass that wrote `results`; nil before any.
    private(set) var matchedContentRevision: Int?
    private(set) var overrides = MatchOverrides()
    private(set) var overridesRevision = 0
    private(set) var saveProblem: String?
    /// True once `load()` has finished (also when nothing could be read).
    private(set) var hasLoadedOverrides = false

    @ObservationIgnored private let store: JSONFileStore<MatchOverrides>
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// Test hook: callers currently awaiting the in-flight index build.
    @ObservationIgnored private(set) var buildWaiterCount = 0
    @ObservationIgnored private var index: MatchIndex?
    @ObservationIgnored private var build: (revision: Int, task: Task<MatchIndex, Never>)?

    init(
        store: JSONFileStore<MatchOverrides> = JSONFileStore(fileURL: StorageLocation.matchOverridesFile),
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.now = now
    }

    #if DEBUG
    /// Preview seeding: throwaway file, results already "current".
    convenience init(previewResults: [String: GameMatches]) {
        self.init(store: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "spotter-preview-overrides.json")))
        results = previewResults
        matchedContentRevision = 0
        hasLoadedOverrides = true
    }
    #endif

    func load() async {
        if var loaded = try? await store.load() {
            let before = loaded
            loaded.pruneExclusions(before: now().addingTimeInterval(-7 * 86400))
            overrides = loaded
            if loaded != before {
                overridesRevision += 1
                save()
            }
        }
        hasLoadedOverrides = true
    }

    func matches(for gameID: String) -> GameMatches? {
        results[gameID]
    }

    /// True until a pass for the current content has produced an entry for this game.
    /// Deliberately independent of `isMatching` so cards don't re-render on no-op rematches.
    func isPending(gameID: String, currentContentRevision: Int) -> Bool {
        guard results[gameID] != nil, let matched = matchedContentRevision else { return true }
        return matched < currentContentRevision
    }

    func update(
        games: [Game], contentRevision: Int,
        loadContent: @escaping @MainActor @Sendable () async -> [SourceContent]
    ) async {
        generation += 1
        let pass = generation
        isMatching = true
        let index = await resolveIndex(revision: contentRevision, loadContent: loadContent)
        guard pass == generation else { return }
        let matched = await MatchEngine.matchOffMain(games, index: index, overrides: overrides, now: now())
        guard pass == generation else { return }
        guard !Task.isCancelled else {
            isMatching = false
            return
        }
        if matched != results { results = matched }
        if matchedContentRevision != contentRevision { matchedContentRevision = contentRevision }
        isMatching = false
    }

    private func resolveIndex(
        revision: Int, loadContent: @escaping @MainActor @Sendable () async -> [SourceContent]
    ) async -> MatchIndex {
        if let index, index.revision == revision { return index }
        buildWaiterCount += 1
        defer { buildWaiterCount -= 1 }
        if let build, build.revision == revision { return await build.task.value }
        let task = Task { () -> MatchIndex in
            let content = await loadContent()
            let built = await MatchEngine.buildIndexOffMain(content, revision: revision)
            if self.build?.revision == revision {
                self.build = nil
                if self.index.map({ $0.revision <= revision }) ?? true { self.index = built }
            }
            return built
        }
        build = (revision, task)
        return await task.value
    }

    func pin(_ match: StreamMatch, to network: NetworkRef) {
        let previous = overrides
        overrides.pin(match.channel.id, sourceID: match.channel.sourceID, networkKey: network.key)
        changed(from: previous)
    }

    func unpin(_ network: NetworkRef, sourceID: SourceID) {
        let previous = overrides
        overrides.unpin(networkKey: network.key, sourceID: sourceID)
        changed(from: previous)
    }

    func markWrongGame(_ channelID: ChannelID, gameID: String) {
        let previous = overrides
        overrides.exclude(channelID, gameID: gameID, now: now())
        changed(from: previous)
    }

    /// Resolves once every save started so far has finished.
    func waitForSaves() async {
        await saveTask?.value
    }

    /// Fired once per accepted user edit that changed the overrides (never for `load()` or `applySynced`).
    @ObservationIgnored var onLocalChange: (@MainActor (MatchOverrides) -> Void)?

    /// Applies overrides merged by sync. Task 9 must wire the coordinator only AFTER `load()` finishes: an
    /// earlier apply would be overwritten by the loaded file. Guarded (equal publishes and saves nothing), bumps the revision so the
    /// matching driver rematches, saves, and never fires `onLocalChange`.
    func applySynced(_ synced: MatchOverrides) {
        guard synced != overrides else { return }
        overrides = synced
        overridesRevision += 1
        save()
    }

    private func changed(from previous: MatchOverrides) {
        overridesRevision += 1
        save()
        if overrides != previous { onLocalChange?(overrides) }
    }

    /// Serialized saves: each task waits for the previous one, then writes the *latest* overrides.
    private func save() {
        let store = store
        let previous = saveTask
        saveTask = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            let snapshot = self.overrides
            do {
                try await store.save(snapshot)
                self.saveProblem = nil
            } catch {
                self.saveProblem = "Couldn't save your stream choices."
            }
        }
    }
}
