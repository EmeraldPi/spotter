import Foundation
import IPTVKit
import Observation
import SpotterModels
import Storage
import Testing
@testable import Spotter

@MainActor
private final class Counter {
    var count = 0
    func bump() { count += 1 }
}

@MainActor
final class LocalChanges {
    struct Entry: Equatable {
        var ids: [SourceID]
        var deleted: Set<SourceID>
    }
    var entries: [Entry] = []
    /// The full source list of every local-change snapshot, in order (names included), parallel to `entries`.
    var snapshots: [[Source]] = []
    var count: Int { entries.count }
    func reset() { entries.removeAll(); snapshots.removeAll() }
}

/// An in-memory `sources.json` that counts saves.
actor CountingFileStore: SourcesFileStoring {
    private var data: Data?
    private(set) var saves = 0
    func loadData() async throws -> Data? { data }
    func saveData(_ data: Data) async throws {
        saves += 1
        self.data = data
    }
}

/// Saves whose bytes mention `marker` throw while `failing`; everything else is stored.
actor MarkerFailingFileStore: SourcesFileStoring {
    struct Failure: Error {}
    private var data: Data?
    private var failing = true
    private let marker: Data
    init(marker: String) { self.marker = Data(marker.utf8) }
    func setFailing(_ value: Bool) { failing = value }
    func loadData() async throws -> Data? { data }
    func saveData(_ data: Data) async throws {
        if failing, data.range(of: marker) != nil { throw Failure() }
        self.data = data
    }
}

/// A `sources.json` that is always unreadable and can never be moved aside.
actor GarbageFileStore: SourcesFileStoring {
    private(set) var saves = 0
    func loadData() async throws -> Data? { Data("{ not json".utf8) }
    func saveData(_ data: Data) async throws { saves += 1 }
}

@MainActor
struct SourcesSyncHookTests {
    @MainActor struct Env {
        let store: SourcesStore
        let library: SourceLibrary
        let secrets: SpyingSecretStore
        let loading: StubSourceLoading
        let gate: FakeCredentialGate?
        let root: URL
        let changes: LocalChanges

        func cacheDirectory(_ id: SourceID) -> URL { root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) }

        /// A second store over the same files, as after a relaunch.
        func relaunched() -> SourcesStore {
            SourcesStore(library: library, loading: loading)
        }
    }

    private let m3uDraft = SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/list.m3u?token=secret-token")
    private let xtreamDraft = SourceDraft(
        name: "Xt", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "pw")

    private func makeEnv(
        useGate: Bool = true, gateWrites: Bool = true, loading: StubSourceLoading = StubSourceLoading(),
        fileStore: (any SourcesFileStoring)? = nil
    ) -> Env {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let secrets = SpyingSecretStore()
        let cacheRoot: @Sendable (SourceID) -> URL = { id in
            root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory)
        }
        let library: SourceLibrary
        if let fileStore {
            library = SourceLibrary(secrets: secrets, sourcesFileStore: fileStore, quarantineURL: nil, cacheRoot: cacheRoot)
        } else {
            library = SourceLibrary(secrets: secrets, sourcesFile: root.appending(path: "sources.json"), cacheRoot: cacheRoot)
        }
        let store = SourcesStore(library: library, loading: loading)
        let gate = useGate ? FakeCredentialGate(writingTo: gateWrites ? secrets : nil) : nil
        if let gate { store.credentialGate = gate }
        let changes = LocalChanges()
        store.onLocalChange = { sources, deleted in
            changes.entries.append(.init(ids: sources.map(\.id), deleted: deleted))
            changes.snapshots.append(sources)
        }
        return Env(store: store, library: library, secrets: secrets, loading: loading, gate: gate, root: root, changes: changes)
    }

    private func source(
        _ id: SourceID = .new(), name: String = "Synced", kind: SourceKind = .m3u, server: String? = nil,
        username: String? = nil, enabled: Bool = true, guideOverride: Bool = false
    ) -> Source {
        Source(
            id: id, name: name, kind: kind, xtreamServer: server.flatMap(URL.init(string:)), xtreamUsername: username,
            hasGuideOverride: guideOverride, isEnabled: enabled, addedAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    /// Seeds `sources.json` and secrets, then starts the store (as an earlier launch would have left them).
    private func seed(_ env: Env, _ sources: [Source], secrets: [SourceID: SourceSecrets] = [:]) async throws {
        var statuses: [SourceID: SourceStatus] = [:]
        for source in sources { statuses[source.id] = .empty }
        try await env.library.save(sources: sources, statuses: statuses, pendingDeletions: [])
        for (id, value) in secrets { try await env.library.setSecrets(value, for: id) }
        await env.store.start()
        for source in sources { await env.store.waitForRefresh(source.id) }
        env.changes.reset()
    }

    private let m3uSecrets = SourceSecrets(m3uURL: URL(string: "http://example.com/list.m3u?token=secret-token")!)

    private func waitUntilLoading(_ gate: Gate) async {
        while await gate.entered == 0 { await Task.yield() }
    }

    // MARK: onLocalChange

    @Test func eachAcceptedUserCommitFiresOnLocalChangeOnce() async throws {
        let env = makeEnv(useGate: false)
        let a = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(a)
        #expect(env.changes.entries == [.init(ids: [a], deleted: [])])

        var edit = try #require(await env.store.draft(for: a))
        edit.name = "Renamed"
        try await env.store.update(a, with: edit)
        #expect(env.changes.count == 2)

        edit.m3uURL = "http://example.com/other.m3u?token=zzz"
        try await env.store.update(a, with: edit)
        await env.store.waitForRefresh(a)
        #expect(env.changes.count == 3)

        let b = try await env.store.add(SourceDraft(name: "B", kind: .m3u, m3uURL: "http://example.com/b.m3u"))
        await env.store.waitForRefresh(b)
        #expect(env.changes.count == 4)

        await env.store.setEnabled(false, id: a)
        #expect(env.changes.count == 5)
        await env.store.setEnabled(false, id: a)       // already disabled: nothing accepted
        #expect(env.changes.count == 5)

        await env.store.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(env.changes.count == 6)
        #expect(env.changes.entries.last?.ids == [b, a])

        await env.store.delete(a)
        #expect(env.changes.count == 7)
        #expect(env.changes.entries.last == .init(ids: [b], deleted: [a]))
    }

    @Test func rejectedOrRolledBackCommitsFireNothing() async throws {
        // Validation rejected.
        let rejecting = makeEnv(
            useGate: false, loading: StubSourceLoading(channels: { _, _ in throw SourceProblem.unauthorized }))
        await #expect(throws: SourceProblem.unauthorized) { try await rejecting.store.add(xtreamDraft) }
        #expect(rejecting.changes.count == 0)

        // The save fails after the in-memory acceptance: add rolls back.
        let file = GatedSourcesFileStore()
        let env = makeEnv(useGate: false, fileStore: file)
        await file.arm()
        let add = Task { try await env.store.add(m3uDraft) }
        while await file.savesInFlight == 0 { await Task.yield() }
        await file.release()
        await #expect(throws: SourceProblem.storage) { try await add.value }
        #expect(env.store.sources.isEmpty)
        #expect(env.changes.count == 0)

        // A failed setEnabled save rolls back too.
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        env.changes.reset()
        await file.arm()
        let toggle = Task { await env.store.setEnabled(false, id: id) }
        while await file.savesInFlight == 0 { await Task.yield() }
        await file.release()
        await toggle.value
        #expect(env.store.sources.first?.isEnabled == true)
        #expect(env.changes.count == 0)
    }

    // MARK: Load origin

    @Test func loadOriginIsMissingWithoutAFileAndFileOnceSaved() async throws {
        let env = makeEnv(useGate: false)
        #expect(env.store.loadOrigin == nil)
        await env.store.start()
        #expect(env.store.loadOrigin == .missing)

        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        let fresh = env.relaunched()
        await fresh.start()
        #expect(fresh.loadOrigin == .file)
    }

    @Test func unreadableFileLeavesNoLoadOrigin() async {
        let env = makeEnv(useGate: false, fileStore: GarbageFileStore())
        await env.store.start()
        #expect(env.store.loadOrigin == nil)
        #expect(env.store.libraryProblem == .storage)
    }

    // MARK: Credential gate

    @Test func backgroundRefreshesAskTheGateAndADeniedGateMakesNoRequest() async throws {
        let env = makeEnv()
        let gate = try #require(env.gate)
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        let channelCalls = await env.loading.channelCalls
        let guideCalls = await env.loading.guideCalls
        #expect(channelCalls == 1)
        #expect(await gate.requestAsks.contains(id))

        await gate.deny(id)
        await env.store.refresh(id, force: true)
        #expect(await env.loading.channelCalls == channelCalls)
        #expect(await env.loading.guideCalls == guideCalls)
        #expect(env.store.statuses[id]?.channelsProblem == .credentialsMissing)

        await gate.allow(id)
        await env.store.refresh(id, force: true)
        #expect(await env.loading.channelCalls == channelCalls + 1)
        #expect(env.store.statuses[id]?.channelsProblem == nil)
    }

    @Test func explicitValidationBypassesTheGate() async throws {
        let env = makeEnv()
        let gate = try #require(env.gate)
        await gate.denyEverything(true)
        let id = try await env.store.add(m3uDraft)     // validation uses the typed credentials: no gate
        await env.store.waitForRefresh(id)
        #expect(await env.loading.channelCalls == 1)    // the validation load only
        #expect(await env.loading.guideCalls == 0)      // the background guide refresh was gated
        #expect(env.store.statuses[id]?.guideProblem == .credentialsMissing)
        #expect(env.store.sources.map(\.id) == [id])
    }

    @Test func addUpdateAndRollbackGoThroughTheFencedPath() async throws {
        let env = makeEnv()
        let gate = try #require(env.gate)
        let id = try await env.store.add(xtreamDraft)
        await env.store.waitForRefresh(id)
        #expect(await gate.edits == [.init(id: id, stampInvisible: false)])
        #expect(await gate.commits == [id])
        #expect(Array(await gate.log.prefix(2)) == ["edit", "commit"])

        // A rename is not a connection edit: no setConfig, no secret write.
        var draft = try #require(await env.store.draft(for: id))
        draft.name = "Renamed"
        try await env.store.update(id, with: draft)
        #expect(await gate.edits.count == 1)
        #expect(await gate.commits.count == 1)

        // A password-only edit cannot show in the synced stamps.
        draft.xtreamPassword = "new-password"
        try await env.store.update(id, with: draft)
        await env.store.waitForRefresh(id)
        #expect(await gate.edits.last == .init(id: id, stampInvisible: true))
        #expect(await gate.commits.count == 2)

        // A host change moves the server stamp.
        draft.xtreamServer = "other.example.com:8080"
        try await env.store.update(id, with: draft)
        await env.store.waitForRefresh(id)
        #expect(await gate.edits.last == .init(id: id, stampInvisible: false))
        // Every secret write the store made went through the gate's commit: no direct Keychain write.
        #expect(await env.secrets.sourceWrites == (await gate.commits).count)
    }

    @Test func failedFencedCommitRollsTheAddBackAndFiresNothing() async throws {
        let env = makeEnv()
        let gate = try #require(env.gate)
        await gate.setCommitResult(false)
        await #expect(throws: SourceProblem.storage) { try await env.store.add(m3uDraft) }
        #expect(env.store.sources.isEmpty)
        #expect(env.changes.count == 0)
        #expect(await gate.removals.isEmpty)               // a rolled-back add never existed publicly
    }

    // MARK: applySynced: keep-local rules

    @Test func emptyNameMissingUsernameAndOriginOnlyServerNeverOverwriteRicherLocalValues() async throws {
        let counting = CountingFileStore()
        let env = makeEnv(fileStore: counting)
        let id = SourceID.new()
        let local = source(id, name: "My Panel", kind: .xtream, server: "http://example.com:8080/panel", username: "alice@example.com")
        try await seed(env, [local], secrets: [id: SourceSecrets(xtreamPassword: "pw")])
        let savesBefore = await counting.saves
        let loadsBefore = await env.loading.channelCalls
        let tracker = Counter()
        withObservationTracking {
            _ = env.store.sources
            _ = env.store.statuses
            _ = env.store.contentRevision
        } onChange: { MainActor.assumeIsolated { tracker.bump() } }

        // What a peer's KVS record projects: empty name, origin-only server, no email username.
        let projected = source(id, name: "", kind: .xtream, server: "http://example.com:8080", username: nil)
        let applied = await env.store.applySynced(
            [projected], effects: SourcesApplyEffects(renamed: [id]))

        #expect(applied)
        #expect(env.store.sources == [local])
        #expect(tracker.count == 0)                        // nothing published
        #expect(await counting.saves == savesBefore)       // nothing saved
        #expect(await env.loading.channelCalls == loadsBefore)   // no connection changed locally: no forced load
        #expect(env.changes.count == 0)
    }

    @Test func projectedDiffsApplyFieldByField() async throws {
        let env = makeEnv()
        let id = SourceID.new()
        let local = source(id, name: "Old", kind: .xtream, server: "http://example.com:8080/panel", username: "alice")
        try await seed(env, [local], secrets: [id: SourceSecrets(xtreamPassword: "pw")])

        let loadsBefore = await env.loading.channelCalls
        // Same origin, new name, same username: only the name applies.
        let renamed = source(id, name: "New", kind: .xtream, server: "http://example.com:8080", username: "alice")
        await env.store.applySynced([renamed], effects: SourcesApplyEffects(renamed: [id]))
        #expect(env.store.sources.first?.name == "New")
        #expect(env.store.sources.first?.xtreamServer?.absoluteString == "http://example.com:8080/panel")
        #expect(await env.loading.channelCalls == loadsBefore)

        // A different origin and a different username apply, and force one load (enabled, gate allows).
        let moved = source(id, name: "New", kind: .xtream, server: "http://other.example.com:9090", username: "bob")
        await env.store.applySynced([moved], effects: SourcesApplyEffects())
        await env.store.waitForRefresh(id)
        #expect(env.store.sources.first?.xtreamServer?.absoluteString == "http://other.example.com:9090")
        #expect(env.store.sources.first?.xtreamUsername == "bob")
        #expect(await env.loading.channelCalls == loadsBefore + 1)
        #expect(env.changes.count == 0)                    // a synced apply never echoes
        let persisted = try await env.library.load().sources
        #expect(persisted == env.store.sources)
    }

    @Test func equalApplyPublishesAndSavesNothing() async throws {
        let counting = CountingFileStore()
        let env = makeEnv(fileStore: counting)
        let a = source(name: "A"), b = source(name: "B")
        try await seed(env, [a, b])
        let savesBefore = await counting.saves
        let tracker = Counter()
        withObservationTracking {
            _ = env.store.sources
            _ = env.store.statuses
            _ = env.store.contentRevision
            _ = env.store.libraryProblem
        } onChange: { MainActor.assumeIsolated { tracker.bump() } }

        let applied = await env.store.applySynced([a, b], effects: SourcesApplyEffects())
        #expect(applied)
        #expect(tracker.count == 0)
        #expect(await counting.saves == savesBefore)
    }

    @Test func syncedRenamePersistsAndBumpsRevisionOnlyWhileEnabled() async throws {
        let env = makeEnv()
        var a = source(name: "A")
        try await seed(env, [a])
        let revision = env.store.contentRevision

        a.name = "A2"
        await env.store.applySynced([a], effects: SourcesApplyEffects(renamed: [a.id]))
        #expect(env.store.sources.first?.name == "A2")
        #expect(env.store.contentRevision == revision + 1)
        #expect(try await env.library.load().sources.first?.name == "A2")

        await env.store.setEnabled(false, id: a.id)
        let disabledRevision = env.store.contentRevision
        a.name = "A3"
        a.isEnabled = false
        await env.store.applySynced([a], effects: SourcesApplyEffects(renamed: [a.id]))
        #expect(env.store.sources.first?.name == "A3")
        #expect(env.store.contentRevision == disabledRevision)   // a disabled source is not match content
    }

    @Test func syncedReorderAppliesOnceWithOneRevisionBump() async throws {
        let env = makeEnv()
        let a = source(name: "A"), b = source(name: "B"), c = source(name: "C")
        try await seed(env, [a, b, c])
        let revision = env.store.contentRevision
        await env.store.applySynced([c, a, b], effects: SourcesApplyEffects(reordered: true))
        #expect(env.store.sources.map(\.id) == [c.id, a.id, b.id])
        #expect(env.store.contentRevision == revision + 1)
        #expect(try await env.library.load().sources.map(\.id) == [c.id, a.id, b.id])
        #expect(env.changes.count == 0)
    }

    @Test func syncedDisableCancelsTheInFlightRefresh() async throws {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(loading: loading)
        var a = source(name: "A")
        try await seed(env, [a])
        try await env.library.setSecrets(m3uSecrets, for: a.id)
        let refresh = Task { await env.store.refresh(a.id, force: true) }
        await waitUntilLoading(gate)
        #expect(env.store.refreshing.contains(a.id))

        a.isEnabled = false
        await env.store.applySynced([a], effects: SourcesApplyEffects(enabledChanged: [a.id]))
        #expect(env.store.sources.first?.isEnabled == false)
        #expect(!env.store.refreshing.contains(a.id))
        await gate.open()
        await refresh.value
        #expect(env.store.statuses[a.id]?.channelsRefreshedAt == nil)   // the cancelled load committed nothing
    }

    // MARK: applySynced: add / delete

    @Test func syncedAddGetsEmptyStatusAndLoadsOnceOnlyAfterTheSecretIsPresent() async throws {
        let env = makeEnv(useGate: false)
        try await seed(env, [])
        let added = source(name: "Peer's playlist")
        await env.store.applySynced([added], effects: SourcesApplyEffects(added: [added.id]))
        await env.store.waitForRefresh(added.id)

        #expect(env.store.sources == [added])
        #expect(await env.loading.channelCalls == 0)       // no secret yet: no request
        #expect(env.store.statuses[added.id]?.channelsProblem == .credentialsMissing)
        #expect(try await env.library.load().sources == [added])

        try await env.library.setSecrets(m3uSecrets, for: added.id)
        await env.store.refresh(added.id, force: true)
        #expect(await env.loading.channelCalls == 1)
        #expect(env.changes.count == 0)
    }

    @Test func syncedAddWithTheSecretAlreadyPresentLoadsExactlyOnce() async throws {
        let env = makeEnv(useGate: false)
        try await seed(env, [])
        let added = source(name: "Peer's playlist")
        try await env.library.setSecrets(m3uSecrets, for: added.id)
        await env.store.applySynced([added], effects: SourcesApplyEffects(added: [added.id]))
        await env.store.waitForRefresh(added.id)
        #expect(await env.loading.channelCalls == 1)
        #expect(env.store.statuses[added.id]?.channelCount == 2)
    }

    @Test func syncedAddIsNotLoadedWhileTheGateDeniesOrTheSourceIsDisabled() async throws {
        let env = makeEnv()
        let gate = try #require(env.gate)
        try await seed(env, [])
        let denied = source(name: "Denied")
        let off = source(name: "Off", enabled: false)
        await gate.deny(denied.id)
        try await env.library.setSecrets(m3uSecrets, for: denied.id)
        try await env.library.setSecrets(m3uSecrets, for: off.id)
        await env.store.applySynced(
            [denied, off], effects: SourcesApplyEffects(added: [denied.id, off.id]))
        await env.store.waitForRefresh(denied.id)
        await env.store.waitForRefresh(off.id)
        #expect(await env.loading.channelCalls == 0)
        #expect(env.store.statuses[denied.id] == .empty)
        #expect(env.store.sources.map(\.id) == [denied.id, off.id])
    }

    @Test func aSourceNotMarkedAddedIsNeverResurrected() async throws {
        let env = makeEnv(useGate: false)
        try await seed(env, [])
        let stray = source(name: "Deleted here already")
        await env.store.applySynced([stray], effects: SourcesApplyEffects())
        #expect(env.store.sources.isEmpty)
    }

    @Test func syncedDeleteRemovesSecretsAndCacheAndSurvivesRelaunch() async throws {
        let env = makeEnv()
        let gate = try #require(env.gate)
        await env.store.start()
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        let keep = try await env.store.add(SourceDraft(name: "Keep", kind: .m3u, m3uURL: "http://example.com/keep.m3u"))
        await env.store.waitForRefresh(keep)
        env.changes.reset()
        let revision = env.store.contentRevision
        let cacheDirectory = env.cacheDirectory(id)
        #expect(FileManager.default.fileExists(atPath: cacheDirectory.path(percentEncoded: false)))

        let survivor = try #require(env.store.sources.first { $0.id == keep })
        await env.store.applySynced([survivor], effects: SourcesApplyEffects(deleted: [id]))

        #expect(env.store.sources.map(\.id) == [keep])
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(!FileManager.default.fileExists(atPath: cacheDirectory.path(percentEncoded: false)))
        #expect(env.store.contentRevision == revision + 1)
        #expect(env.changes.count == 0)
        #expect(await gate.removals.map(\.id) == [id])
        #expect(await gate.removals.first?.byLocalUser == false)
        let persisted = try await env.library.load()
        #expect(persisted.sources.map(\.id) == [keep])
        #expect(persisted.pendingDeletions.isEmpty)

        let fresh = env.relaunched()
        await fresh.start()
        #expect(fresh.sources.map(\.id) == [keep])
    }

    @Test func syncedDeleteWhoseCleanupFailsStaysPendingAndRetriesAtLaunch() async throws {
        let env = makeEnv(useGate: false)
        await env.store.start()
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        await env.secrets.failDeletes()

        await env.store.applySynced([], effects: SourcesApplyEffects(deleted: [id]))
        #expect(env.store.sources.isEmpty)
        #expect(env.store.libraryProblem == .storage)
        #expect(try await env.library.load().pendingDeletions == [id])     // the boundary a kill would leave

        await env.secrets.allowDeletes()
        let fresh = env.relaunched()
        await fresh.start()
        #expect(fresh.libraryProblem == nil)
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(try await env.library.load().pendingDeletions.isEmpty)
    }

    @Test func aSyncedAddThatWasSavedSurvivesRelaunchAndLoadsOnceItsSecretArrives() async throws {
        let env = makeEnv(useGate: false)
        try await seed(env, [])
        let added = source(name: "Peer's playlist")
        await env.store.applySynced([added], effects: SourcesApplyEffects(added: [added.id]))
        await env.store.waitForRefresh(added.id)

        let fresh = env.relaunched()
        await fresh.start()
        #expect(fresh.sources == [added])
        #expect(fresh.loadOrigin == .file)
        #expect(await env.loading.channelCalls == 0)

        try await env.library.setSecrets(m3uSecrets, for: added.id)
        await fresh.refreshIfNeeded()
        #expect(await env.loading.channelCalls == 1)
    }

    // MARK: applySynced: ordering against user edits, failures, read-only

    @Test func applySyncedDuringAnInFlightAddAppliesAfterTheCommitKeepingBoth() async throws {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(useGate: false, loading: loading)
        try await seed(env, [])
        let add = Task { try await env.store.add(m3uDraft) }
        await waitUntilLoading(gate)

        let peer = source(name: "Peer")
        let applied = await env.store.applySynced([peer], effects: SourcesApplyEffects(added: [peer.id]))
        #expect(applied)
        #expect(env.store.sources.isEmpty)                 // queued: the check is still in flight

        await gate.open()
        let id = try await add.value
        #expect(Set(env.store.sources.map(\.id)) == [id, peer.id])
        let persisted = try await env.library.load().sources.map(\.id)
        #expect(Set(persisted) == [id, peer.id])
        #expect(env.changes.count == 1)                    // only the user's add
        await env.store.waitForRefresh(id)
        await env.store.waitForRefresh(peer.id)
    }

    @Test func latestQueuedSnapshotWinsAndEffectsAccumulate() async throws {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(useGate: false, loading: loading)
        try await seed(env, [])
        let add = Task { try await env.store.add(m3uDraft) }
        await waitUntilLoading(gate)

        var one = source(name: "First")
        let two = source(name: "Second")
        await env.store.applySynced([one], effects: SourcesApplyEffects(added: [one.id]))
        one.name = "First, renamed"
        await env.store.applySynced([one, two], effects: SourcesApplyEffects(added: [two.id], renamed: [one.id]))
        await gate.open()
        let id = try await add.value
        #expect(Set(env.store.sources.map(\.id)) == [id, one.id, two.id])
        #expect(env.store.sources.first { $0.id == one.id }?.name == "First, renamed")
        await env.store.waitForRefresh(id)
    }

    @Test func aFailedSaveRollsTheSyncedApplyBackAndInvalidatesContent() async throws {
        let file = GatedSourcesFileStore()
        let env = makeEnv(useGate: false, fileStore: file)
        var a = source(name: "A")
        try await seed(env, [a])
        await file.arm()
        let revision = env.store.contentRevision

        a.name = "Renamed"
        let apply = Task { await env.store.applySynced([a], effects: SourcesApplyEffects(renamed: [a.id])) }
        while await file.savesInFlight == 0 { await Task.yield() }
        await file.release()
        let applied = await apply.value

        #expect(!applied)
        #expect(env.store.sources.first?.name == "A")
        #expect(env.store.contentRevision > revision)
    }

    @Test func underReadOnlyNothingApplies() async throws {
        let garbage = GarbageFileStore()
        let env = makeEnv(useGate: false, fileStore: garbage)
        await env.store.start()                            // unreadable and cannot be quarantined: read-only
        let peer = source(name: "Peer")
        let applied = await env.store.applySynced([peer], effects: SourcesApplyEffects(added: [peer.id]))
        #expect(!applied)
        #expect(env.store.sources.isEmpty)
        #expect(await garbage.saves == 0)
    }

    @Test func nothingAppliesBeforeTheStoreHasLoaded() async {
        let env = makeEnv(useGate: false)
        let peer = source(name: "Peer")
        let applied = await env.store.applySynced([peer], effects: SourcesApplyEffects(added: [peer.id]))
        #expect(!applied)
        #expect(env.store.sources.isEmpty)
    }

    // MARK: Failed applies are re-queued

    /// An add parked in validation, a peer snapshot queued behind it, and a store that refuses to save it.
    private func failedDrainEnv() async throws -> (env: Env, file: MarkerFailingFileStore, id: SourceID, peer: Source) {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let file = MarkerFailingFileStore(marker: "Peer")
        let env = makeEnv(useGate: false, loading: loading, fileStore: file)
        await env.store.start()
        let add = Task { try await env.store.add(m3uDraft) }
        await waitUntilLoading(gate)
        let peer = source(name: "Peer")
        #expect(await env.store.applySynced([peer], effects: SourcesApplyEffects(added: [peer.id])))
        await gate.open()
        let id = try await add.value
        // The drain after the add tried to save the peer's snapshot and failed: rolled back, not dropped.
        #expect(env.store.sources.map(\.id) == [id])
        await env.store.waitForRefresh(id)
        return (env, file, id, peer)
    }

    @Test func aQueuedApplyWhoseSaveFailsIsRetainedAndRetriedAtTheNextDrain() async throws {
        let (env, file, id, peer) = try await failedDrainEnv()
        await file.setFailing(false)
        await env.store.setEnabled(false, id: id)          // any user commit ends in a drain
        #expect(Set(env.store.sources.map(\.id)) == [id, peer.id])
        #expect(Set(try await env.library.load().sources.map(\.id)) == [id, peer.id])
    }

    @Test func aNewerArrivalReplacesTheRetainedSnapshotAndInheritsItsEffects() async throws {
        let (env, file, id, peer) = try await failedDrainEnv()
        await file.setFailing(false)
        var renamed = peer
        renamed.name = "Peer2"
        let other = source(name: "Other")
        let applied = await env.store.applySynced(
            [renamed, other], effects: SourcesApplyEffects(added: [other.id]))
        #expect(applied)
        #expect(Set(env.store.sources.map(\.id)) == [id, peer.id, other.id])
        #expect(env.store.sources.first { $0.id == peer.id }?.name == "Peer2")   // newest snapshot, old effects
        #expect(env.changes.entries.count == 1)                                  // only the user's add
    }

    // MARK: Queued apply is rebased at drain time

    @Test func aQueuedApplyNeverClobbersAnEditMadeAfterDeliveryButKeepsTheRemoteChanges() async throws {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(useGate: false, loading: loading)
        let a = source(name: "A")
        let b = source(name: "B")
        try await seed(env, [a, b])
        try await env.library.setSecrets(m3uSecrets, for: a.id)     // after start: no parked load yet
        let add = Task { try await env.store.add(m3uDraft) }
        await waitUntilLoading(gate)

        // Delivered (and queued behind the add): remote renamed A, disabled B, reordered, and added a peer.
        var remoteA = a
        remoteA.name = "Remote A"
        var remoteB = b
        remoteB.isEnabled = false
        let peer = source(name: "Peer")
        #expect(await env.store.applySynced(
            [remoteB, remoteA, peer],
            effects: SourcesApplyEffects(
                added: [peer.id], renamed: [a.id], enabledChanged: [b.id], reordered: true)))

        // A newer user edit lands after delivery, before the drain: the user renames A.
        var edit = try #require(await env.store.draft(for: a.id))
        edit.name = "Local A"
        try await env.store.update(a.id, with: edit)

        await gate.open()
        let id = try await add.value

        let live = env.store.sources
        #expect(live.first { $0.id == a.id }?.name == "Local A")          // the newer local edit survives
        #expect(live.first { $0.id == b.id }?.isEnabled == false)         // remote changes still land
        #expect(live.contains { $0.id == peer.id })
        #expect(live.contains { $0.id == id })
        #expect(try await env.library.load().sources.first { $0.id == a.id }?.name == "Local A")
        // Nothing published a clobbered list: every local-change snapshot still shows the user's name for A
        // (by NAME per snapshot, not just by id), and the update's snapshot carries it.
        #expect(env.changes.snapshots.count == 2)                          // the add and the update only
        for snapshot in env.changes.snapshots { #expect(snapshot.first { $0.id == a.id }?.name != "Remote A") }
        #expect(env.changes.snapshots.last?.first { $0.id == a.id }?.name == "Local A")
        #expect(env.changes.entries.count == 2)
        // The remote reorder (B before A) still landed: the user never moved a source.
        let order = live.map(\.id)
        #expect(try #require(order.firstIndex(of: b.id)) < #require(order.firstIndex(of: a.id)))
        await env.store.waitForRefresh(id)
        await env.store.waitForRefresh(peer.id)
    }

    @Test func theOldestDeliveryBaselineSurvivesALaterQueuedSnapshot() async throws {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(useGate: false, loading: loading)
        let a = source(name: "A")
        try await seed(env, [a])
        try await env.library.setSecrets(m3uSecrets, for: a.id)
        let add = Task { try await env.store.add(m3uDraft) }
        await waitUntilLoading(gate)

        // First delivery renames A; the user then renames A; a SECOND delivery (renames A again, adds a peer)
        // queues behind the first. The baseline stays that of the oldest unapplied snapshot, so the user's edit
        // is still seen as newer than the delivery and survives; the second snapshot's other changes land.
        var first = a
        first.name = "Remote A1"
        #expect(await env.store.applySynced([first], effects: SourcesApplyEffects(renamed: [a.id])))
        var edit = try #require(await env.store.draft(for: a.id))
        edit.name = "Local A"
        try await env.store.update(a.id, with: edit)
        var second = a
        second.name = "Remote A2"
        let peer = source(name: "Peer")
        #expect(await env.store.applySynced(
            [second, peer], effects: SourcesApplyEffects(added: [peer.id], renamed: [a.id])))

        await gate.open()
        let id = try await add.value

        let live = env.store.sources
        #expect(live.first { $0.id == a.id }?.name == "Local A")
        #expect(live.contains { $0.id == peer.id })
        #expect(live.contains { $0.id == id })
        for snapshot in env.changes.snapshots {
            let name = snapshot.first { $0.id == a.id }?.name
            #expect(name == "A" || name == "Local A")                       // never a remote name
        }
        await env.store.waitForRefresh(id)
        await env.store.waitForRefresh(peer.id)
    }
}
