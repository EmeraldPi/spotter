import Foundation
import IPTVKit
import Matching
import SpotterModels
import Storage
import Testing
@testable import Spotter
@testable import Storage

@MainActor
final class TestClock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(hours: Double) { now = now.addingTimeInterval(hours * 3600) }
}

final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}

@MainActor
struct SourcesStoreTests {
    @MainActor struct Env {
        let store: SourcesStore
        let library: SourceLibrary
        let secrets: InMemorySecretStore
        let loading: StubSourceLoading
        let clock: TestClock
        let root: URL

        var sourcesFile: URL { root.appending(path: "sources.json") }
        func cacheDirectory(_ id: SourceID) -> URL { root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) }

        func makeStore() -> SourcesStore {
            let clock = clock
            return SourcesStore(library: library, loading: loading, now: { clock.now })
        }
    }

    private func makeEnv(
        loading: StubSourceLoading = StubSourceLoading(), sourcesFileStore: (any SourcesFileStoring)? = nil
    ) -> Env {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let secrets = InMemorySecretStore()
        let cacheRoot: @Sendable (SourceID) -> URL = { id in
            root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory)
        }
        let library: SourceLibrary
        if let sourcesFileStore {
            library = SourceLibrary(
                secrets: secrets, sourcesFileStore: sourcesFileStore, quarantineURL: nil, cacheRoot: cacheRoot)
        } else {
            library = SourceLibrary(
                secrets: secrets, sourcesFile: root.appending(path: "sources.json"), cacheRoot: cacheRoot)
        }
        let clock = TestClock()
        let store = SourcesStore(library: library, loading: loading, now: { clock.now })
        return Env(store: store, library: library, secrets: secrets, loading: loading, clock: clock, root: root)
    }

    private let m3uDraft = SourceDraft(name: "Home", kind: .m3u, m3uURL: "http://example.com/list.m3u?token=secret-token")
    private let xtreamDraft = SourceDraft(
        name: "Xt", kind: .xtream, xtreamServer: "example.com:8080", xtreamUsername: "user", xtreamPassword: "pw")

    /// Adds a source and waits for its background guide load.
    private func addAndSettle(_ env: Env, _ draft: SourceDraft? = nil) async throws -> SourceID {
        let id = try await env.store.add(draft ?? m3uDraft)
        await env.store.waitForRefresh(id)
        return id
    }

    @Test func addM3UCreatesSourceAndStatus() async throws {
        let env = makeEnv()
        let id = try await env.store.add(m3uDraft)
        #expect(env.store.sources.map(\.id) == [id])
        #expect(env.store.sources.first?.name == "Home")
        let status = try #require(env.store.statuses[id])
        #expect(status.channelCount == 2)
        #expect(status.channelsRefreshedAt == env.clock.now)
        #expect(status.channelsProblem == nil)
        #expect(env.store.hasSources)
        await env.store.waitForRefresh(id)
    }

    @Test func hasEnabledSourcesIgnoresDisabledSources() async throws {
        let env = makeEnv()
        #expect(!env.store.hasEnabledSources)
        let id = try await addAndSettle(env)
        #expect(env.store.hasEnabledSources)
        await env.store.setEnabled(false, id: id)
        #expect(env.store.hasSources)
        #expect(!env.store.hasEnabledSources)
    }

    @Test func addRejectedThrowsAndSavesNothing() async throws {
        let env = makeEnv(loading: StubSourceLoading(channels: { _, _ in throw SourceProblem.unauthorized }))
        await #expect(throws: SourceProblem.unauthorized) { try await env.store.add(xtreamDraft) }
        #expect(env.store.sources.isEmpty)
        #expect(try await env.library.load().sources.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: env.root.path(percentEncoded: false)))
    }

    @Test func invalidAddressesThrowBeforeAnyNetworkCall() async throws {
        let env = makeEnv()
        var draft = m3uDraft
        draft.m3uURL = "not a url"
        await #expect(throws: SourceProblem.invalidAddress) { try await env.store.add(draft) }
        draft.m3uURL = "ftp://example.com/list.m3u"
        await #expect(throws: SourceProblem.invalidAddress) { try await env.store.add(draft) }
        draft = m3uDraft
        draft.guideOverride = "nonsense"
        await #expect(throws: SourceProblem.invalidAddress) { try await env.store.add(draft) }
        var xtream = xtreamDraft
        xtream.xtreamServer = "  "
        await #expect(throws: SourceProblem.invalidAddress) { try await env.store.add(xtream) }
        #expect(await env.loading.channelCalls == 0)
    }

    @Test func guideFailureKeepsChannelsAndSetsGuideProblem() async throws {
        let loading = StubSourceLoading(guide: { _, _ in throw SourceProblem.guideUnavailable })
        let env = makeEnv(loading: loading)
        let id = try await addAndSettle(env)
        let status = try #require(env.store.statuses[id])
        #expect(status.channelCount == 2)
        #expect(status.channelsProblem == nil)
        #expect(status.guideProblem == .guideUnavailable)
        #expect(status.guideRefreshedAt == nil)
        #expect(await env.store.channels().count == 2)
    }

    @Test func nonSourceProblemGuideErrorBecomesGuideUnavailable() async throws {
        struct Boom: Error {}
        let env = makeEnv(loading: StubSourceLoading(guide: { _, _ in throw Boom() }))
        let id = try await addAndSettle(env)
        #expect(env.store.statuses[id]?.guideProblem == .guideUnavailable)
    }

    @Test func laterTotalFailureKeepsPreviousCountsAndSetsChannelsProblem() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        let before = try #require(env.store.statuses[id])
        env.clock.advance(hours: 25)
        await env.loading.setChannels { _, _ in throw SourceProblem.unreachable }
        await env.loading.setGuide { _, _ in throw SourceProblem.guideUnavailable }
        await env.store.refresh(id, force: false)
        let after = try #require(env.store.statuses[id])
        #expect(after.channelCount == before.channelCount)
        #expect(after.programmeCount == before.programmeCount)
        #expect(after.channelsRefreshedAt == before.channelsRefreshedAt)
        #expect(after.channelsProblem == .unreachable)
        #expect(after.guideProblem == .guideUnavailable)
        #expect(await env.store.channels().count == 2)
        #expect(await env.store.programmes().count == 2)
    }

    @Test func matchContentFollowsPriorityAndSkipsDisabled() async throws {
        let env = makeEnv()
        let first = try await addAndSettle(env)
        let second = try await addAndSettle(env, SourceDraft(name: "Other", kind: .m3u, m3uURL: "http://example.com/other.m3u"))
        await env.store.setEnabled(false, id: second)
        let content = await env.store.matchContent()
        #expect(content.count == 1)
        #expect(content.first?.sourceID == first)
        #expect(content.first?.order == 0)
        #expect(content.first?.sourceName == "Home")
        #expect(content.first?.guideChannelIDs == ["espn.us"])
        #expect(content.first?.channels.count == 2)
        #expect(content.first?.programmes.count == 2)
    }

    @Test func renameInvalidatesMatchContent() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        #expect(await env.store.matchContent().first?.sourceName == "Home")
        var draft = try #require(await env.store.draft(for: id))
        draft.name = "Renamed"
        try await env.store.update(id, with: draft)
        await env.store.waitForRefresh(id)
        #expect(await env.store.matchContent().first?.sourceName == "Renamed")
    }

    @Test func failedSetEnabledSaveInvalidatesTentativeContent() async throws {
        let fileStore = GatedSourcesFileStore()
        let env = makeEnv(sourcesFileStore: fileStore)
        let id = try await addAndSettle(env)
        await fileStore.arm()
        let toggle = Task { await env.store.setEnabled(false, id: id) }
        while await fileStore.savesInFlight == 0 { await Task.yield() }
        #expect(await env.store.matchContent().isEmpty)   // sees (and caches) the tentative state
        let revision = env.store.contentRevision
        await fileStore.release()
        await toggle.value
        #expect(env.store.sources.first?.isEnabled == true)
        #expect(env.store.contentRevision > revision)
        #expect(await env.store.matchContent().map(\.sourceID) == [id])
    }

    @Test func failedMoveSaveInvalidatesTentativeContent() async throws {
        let fileStore = GatedSourcesFileStore()
        let env = makeEnv(sourcesFileStore: fileStore)
        let a = try await addAndSettle(env)
        let b = try await addAndSettle(env, SourceDraft(name: "B", kind: .m3u, m3uURL: "http://example.com/b.m3u"))
        await fileStore.arm()
        let move = Task { await env.store.move(fromOffsets: IndexSet(integer: 1), toOffset: 0) }
        while await fileStore.savesInFlight == 0 { await Task.yield() }
        #expect(await env.store.matchContent().map(\.sourceID) == [b, a])
        await fileStore.release()
        await move.value
        #expect(await env.store.matchContent().map(\.sourceID) == [a, b])
    }

    @Test func hasLoadedAfterStart() async {
        let env = makeEnv()
        #expect(!env.store.hasLoaded)
        await env.store.start()
        #expect(env.store.hasLoaded)
    }

    @Test func guideLoadLinksChannels() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        let status = try #require(env.store.statuses[id])
        #expect(status.linkedChannelCount > 0)
        #expect(status.programmeCount == 2)
        #expect(status.guideRefreshedAt != nil)
        let channels = await env.store.channels()
        #expect(channels.contains { $0.guideChannelID != nil })
        #expect(channels.first { $0.name == "ESPN HD" }?.guideChannelID == "espn.us")
    }

    @Test func channelRefreshLinksAgainstCachedGuide() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        env.clock.advance(hours: 25)
        // Guide step fails this time; the cached guide channels must still link the fresh channel list.
        await env.loading.setGuide { _, _ in throw SourceProblem.guideUnavailable }
        await env.store.refresh(id, force: false)
        let status = try #require(env.store.statuses[id])
        #expect(status.channelsRefreshedAt == env.clock.now)
        #expect(status.guideProblem == .guideUnavailable)
        #expect(status.linkedChannelCount == 1)
        #expect(await env.store.channels().first { $0.name == "ESPN HD" }?.guideChannelID == "espn.us")
    }

    @Test func guideOnlyRefreshUsesDiscoveredURLs() async throws {
        let discovered = URL(string: "http://header.example.com/guide.xml.gz")!
        let env = makeEnv(loading: StubSourceLoading(channels: { _, id in StubSourceLoading.channelLoad(id, guideURLs: [discovered]) }))
        let id = try await addAndSettle(env)
        env.clock.advance(hours: 5)
        await env.store.refresh(id, force: false)
        #expect(await env.loading.channelCalls == 1)
        #expect(await env.loading.guideCalls == 2)
        #expect(await env.loading.guideURLsHistory.last == [discovered])
    }

    @Test func guideOverrideComesFirst() async throws {
        let env = makeEnv()
        var draft = m3uDraft
        draft.guideOverride = "http://override.example.com/epg.xml"
        _ = try await addAndSettle(env, draft)
        let urls = try #require(await env.loading.guideURLsHistory.first)
        #expect(urls.first == URL(string: "http://override.example.com/epg.xml"))
        #expect(urls.contains(StubSourceLoading.guideURL))
    }

    @Test func changingGuideOverrideNeverFetchesTheOldOne() async throws {
        let discovered = URL(string: "http://header.example.com/guide.xml.gz")!
        let a = URL(string: "http://a.example.com/epg.xml")!, b = URL(string: "http://b.example.com/epg.xml")!
        let env = makeEnv(loading: StubSourceLoading(channels: { _, id in StubSourceLoading.channelLoad(id, guideURLs: [discovered]) }))
        var draft = m3uDraft
        draft.guideOverride = a.absoluteString
        let id = try await addAndSettle(env, draft)
        #expect(await env.loading.guideURLsHistory.last == [a, discovered])

        draft.guideOverride = b.absoluteString
        try await env.store.update(id, with: draft)
        await env.store.waitForRefresh(id)
        #expect(await env.loading.guideURLsHistory.last == [b, discovered])

        draft.guideOverride = ""
        try await env.store.update(id, with: draft)
        await env.store.waitForRefresh(id)
        #expect(await env.loading.guideURLsHistory.last == [discovered])

        // A later stale refresh, with only the cache to go on, still never sees A.
        env.clock.advance(hours: 5)
        await env.store.refresh(id, force: false)
        let history = await env.loading.guideURLsHistory
        #expect(history.dropFirst().allSatisfy { !$0.contains(a) })
        #expect(history.last == [discovered])
    }

    @Test func missingSecretsSetCredentialsMissing() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        try await env.library.setSecrets(nil, for: id)
        await env.store.refresh(id, force: true)
        #expect(env.store.statuses[id]?.channelsProblem == .credentialsMissing)
        #expect(await env.loading.channelCalls == 1)
        #expect(env.store.statuses[id]?.channelCount == 2)
    }

    @Test func deleteDuringRefreshLeavesNoFiles() async throws {
        let gate = Gate()
        let env = makeEnv(loading: StubSourceLoading(guide: { _, _ in
            await gate.pass()
            return StubSourceLoading.guideLoad()
        }))
        let id = try await env.store.add(m3uDraft)
        while await gate.entered == 0 { await Task.yield() }
        await env.store.delete(id)
        await gate.open()
        await env.store.waitForRefresh(id)

        #expect(env.store.sources.isEmpty)
        #expect(env.store.refreshing.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: env.cacheDirectory(id).path(percentEncoded: false)))
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(try await env.library.load().sources.isEmpty)
    }

    @Test func disablingCancelsRefreshAndHidesChannels() async throws {
        let gate = Gate()
        let env = makeEnv(loading: StubSourceLoading(guide: { _, _ in
            await gate.pass()
            return StubSourceLoading.guideLoad()
        }))
        let id = try await env.store.add(m3uDraft)
        while await gate.entered == 0 { await Task.yield() }
        await env.store.setEnabled(false, id: id)
        await gate.open()
        await env.store.waitForRefresh(id)
        #expect(env.store.refreshing.isEmpty)
        #expect(env.store.statuses[id]?.guideRefreshedAt == nil)
        #expect(try await env.library.cache(for: id)?.programmes.isEmpty == true)
        #expect(await env.store.channels().isEmpty)
    }

    @Test func moveChangesOrderAndRevision() async throws {
        let env = makeEnv()
        let first = try await addAndSettle(env)
        var second = m3uDraft
        second.name = "Second"
        let secondID = try await addAndSettle(env, second)
        let revision = env.store.contentRevision
        await env.store.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(env.store.sources.map(\.id) == [secondID, first])
        #expect(env.store.contentRevision > revision)
        let persisted = try await env.library.load().sources.map(\.id)
        #expect(persisted == [secondID, first])
        #expect(await env.store.channels().first?.sourceID == secondID)
    }

    @Test func contentRevisionIncrementsOnGuideLoad() async throws {
        let env = makeEnv()
        let id = try await env.store.add(m3uDraft)
        let afterAdd = env.store.contentRevision
        await env.store.waitForRefresh(id)
        #expect(env.store.contentRevision > afterAdd)
        let beforeForced = env.store.contentRevision
        await env.store.refresh(id, force: true)
        #expect(env.store.contentRevision > beforeForced)
    }

    @Test func refreshIsSkippedWhileInFlight() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        let gate = Gate()
        await env.loading.setChannels { _, sid in
            await gate.pass()
            return StubSourceLoading.channelLoad(sid)
        }
        let first = Task { await env.store.refresh(id, force: true) }
        while await gate.entered == 0 { await Task.yield() }
        #expect(env.store.refreshing == [id])
        let second = Task { await env.store.refresh(id, force: true) }
        await Task.yield()
        await gate.open()
        await first.value
        await second.value
        #expect(await env.loading.channelCalls == 2)   // add + exactly one refresh
        #expect(env.store.refreshing.isEmpty)
    }

    @Test func updateWithBlankPasswordKeepsSecret() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env, xtreamDraft)
        var edited = try #require(await env.store.draft(for: id))
        edited.name = "Renamed"
        #expect(edited.xtreamPassword.isEmpty)
        try await env.store.update(id, with: edited)
        await env.store.waitForRefresh(id)
        #expect(env.store.sources.first?.name == "Renamed")
        #expect(try await env.library.secrets(for: id)?.xtreamPassword == "pw")

        edited.xtreamPassword = "new"
        try await env.store.update(id, with: edited)
        await env.store.waitForRefresh(id)
        #expect(try await env.library.secrets(for: id)?.xtreamPassword == "new")
    }

    @Test func failedUpdateChangesNothing() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env, xtreamDraft)
        await env.loading.setChannels { _, _ in throw SourceProblem.unauthorized }
        var edited = try #require(await env.store.draft(for: id))
        edited.xtreamPassword = "wrong"
        edited.name = "Nope"
        await #expect(throws: SourceProblem.unauthorized) { try await env.store.update(id, with: edited) }
        #expect(env.store.sources.first?.name == "Xt")
        #expect(try await env.library.secrets(for: id)?.xtreamPassword == "pw")
    }

    @Test func draftReturnsEmptyPassword() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env, xtreamDraft)
        let draft = try #require(await env.store.draft(for: id))
        #expect(draft.xtreamPassword.isEmpty)
        #expect(draft.xtreamUsername == "user")
        #expect(draft.kind == .xtream)
        #expect(draft.xtreamServer == "http://example.com:8080")
    }

    @Test func deleteClearsEverything() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        await env.store.delete(id)
        #expect(env.store.sources.isEmpty)
        #expect(env.store.statuses[id] == nil)
        #expect(!env.store.hasSources)
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(try await env.library.cache(for: id) == nil)
        #expect(try await env.library.load().sources.isEmpty)
        #expect(await env.store.channels().isEmpty)
        #expect(await env.store.programmes().isEmpty)
    }

    @Test func refreshIfNeededSkipsDisabledAndFreshSources() async throws {
        let env = makeEnv()
        let enabled = try await addAndSettle(env)
        var other = m3uDraft
        other.name = "Other"
        let disabled = try await addAndSettle(env, other)
        await env.store.setEnabled(false, id: disabled)
        let calls = await env.loading.channelCalls

        await env.store.refreshIfNeeded()           // everything fresh
        #expect(await env.loading.channelCalls == calls)
        #expect(await env.loading.guideCalls == 2)

        env.clock.advance(hours: 25)
        await env.store.refreshIfNeeded()           // enabled one is stale, disabled stays untouched
        #expect(await env.loading.channelCalls == calls + 1)
        #expect(env.store.statuses[enabled]?.channelsRefreshedAt == env.clock.now)
        #expect(env.store.statuses[disabled]?.channelsRefreshedAt != env.clock.now)
    }

    @Test func startReloadsPersistedStateAndRefreshesStaleSources() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        env.clock.advance(hours: 5)   // guide stale, channels fresh
        let fresh = env.makeStore()
        await fresh.start()
        #expect(fresh.sources.map(\.id) == [id])
        #expect(fresh.statuses[id]?.channelCount == 2)
        #expect(fresh.statuses[id]?.guideRefreshedAt == env.clock.now)
        #expect(await env.loading.channelCalls == 1)
        #expect(await env.loading.guideCalls == 2)
    }

    @Test func secretsNeverReachSourcesJSON() async throws {
        let env = makeEnv()
        _ = try await addAndSettle(env)
        _ = try await addAndSettle(env, xtreamDraft)
        let text = try String(contentsOf: env.sourcesFile, encoding: .utf8)
        #expect(!text.contains("secret-token"))
        #expect(!text.contains("list.m3u"))
        #expect(!text.contains("\"pw\""))
    }

    // MARK: Review fix round 1

    private func encoded<T: Encodable>(_ cache: T?) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(cache)
    }

    private func setPermissions(_ mode: Int, _ url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path(percentEncoded: false))
    }

    @Test func sourceDisabledDuringAnotherRefreshIsNeverLoaded() async throws {
        let env = makeEnv()
        let a = try await addAndSettle(env)
        var draft = m3uDraft
        draft.name = "B"
        let b = try await addAndSettle(env, draft)
        env.clock.advance(hours: 25)
        let gate = Gate()
        await env.loading.setChannels { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        }
        let before = await env.loading.channelSourceIDs.count
        let sweep = Task { await env.store.refreshIfNeeded() }
        while await gate.entered == 0 { await Task.yield() }
        await env.store.setEnabled(false, id: b)
        await gate.open()
        await sweep.value
        let loaded = await env.loading.channelSourceIDs.dropFirst(before)
        #expect(Array(loaded) == [a])
    }

    @Test func disablingDuringGuideLoadLeavesCacheAndStatusUntouched() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        env.clock.advance(hours: 5)
        let gate = Gate()
        await env.loading.setGuide { _, _ in
            await gate.pass()
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            return GuideLoad(guide: XMLTVGuide(
                channels: [GuideChannel(id: "other", displayNames: ["Other"])],
                programmes: [Programme(guideChannelID: "other", start: now, stop: now.addingTimeInterval(60), title: "Changed")]))
        }
        let cacheBefore = try encoded(try await env.library.cache(for: id))
        let refresh = Task { await env.store.refresh(id, force: false) }
        while await gate.entered == 0 { await Task.yield() }
        let statusBefore = env.store.statuses[id]
        await env.store.setEnabled(false, id: id)
        await gate.open()
        await refresh.value
        #expect(try encoded(try await env.library.cache(for: id)) == cacheBefore)
        #expect(env.store.statuses[id] == statusBefore)
    }

    @Test func guideSaveFailureKeepsOldGuideAndChannels() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        let before = try encoded(try await env.library.cache(for: id))
        let statusBefore = try #require(env.store.statuses[id])
        await env.loading.setGuide { _, _ in
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            return GuideLoad(guide: XMLTVGuide(
                channels: [GuideChannel(id: "new", displayNames: ["New"])],
                programmes: [Programme(guideChannelID: "new", start: now, stop: now.addingTimeInterval(60), title: "New")]))
        }
        env.clock.advance(hours: 5)
        let directory = env.cacheDirectory(id)
        try setPermissions(0o555, directory)
        defer { try? setPermissions(0o755, directory) }
        await env.store.refresh(id, force: false)
        try setPermissions(0o755, directory)

        #expect(env.store.statuses[id]?.guideProblem == .storage)
        #expect(env.store.statuses[id]?.programmeCount == statusBefore.programmeCount)
        #expect(try encoded(try await env.library.cache(for: id)) == before)
    }

    @Test func deleteDuringUpdateValidationDoesNotCrashOrResurrect() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env, xtreamDraft)
        let gate = Gate()
        await env.loading.setChannels { _, sid in
            await gate.pass()
            return StubSourceLoading.channelLoad(sid)
        }
        var edited = try #require(await env.store.draft(for: id))
        edited.xtreamPassword = "changed"
        let update = Task { try await env.store.update(id, with: edited) }
        while await gate.entered == 0 { await Task.yield() }
        await env.store.delete(id)
        await gate.open()
        try await update.value
        await env.store.waitForRefresh(id)
        #expect(env.store.sources.isEmpty)
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(try await env.library.cache(for: id) == nil)
        #expect(try await env.library.load().sources.isEmpty)
    }

    @Test func failedSaveKeepsDeletedSourceAndReportsProblem() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        try setPermissions(0o555, env.root)
        defer { try? setPermissions(0o755, env.root) }
        await env.store.delete(id)
        try setPermissions(0o755, env.root)
        #expect(env.store.sources.map(\.id) == [id])
        #expect(env.store.statuses[id] != nil)
        #expect(env.store.libraryProblem == .storage)
        #expect(try await env.library.secrets(for: id) != nil)
        #expect(try await env.library.cache(for: id) != nil)
        #expect(try await env.library.load().sources.map(\.id) == [id])

        await env.store.delete(id)   // disk is writable again
        #expect(env.store.sources.isEmpty)
        #expect(env.store.libraryProblem == nil)
        #expect(try await env.library.secrets(for: id) == nil)
    }

    @Test func failedSaveRevertsSetEnabledAndMove() async throws {
        let env = makeEnv()
        let first = try await addAndSettle(env)
        var draft = m3uDraft
        draft.name = "Second"
        let second = try await addAndSettle(env, draft)
        let revision = env.store.contentRevision
        try setPermissions(0o555, env.root)
        defer { try? setPermissions(0o755, env.root) }

        await env.store.setEnabled(false, id: first)
        #expect(env.store.sources.first?.isEnabled == true)
        #expect(env.store.libraryProblem == .storage)
        await env.store.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(env.store.sources.map(\.id) == [first, second])
        #expect(env.store.contentRevision == revision + 2)   // each rolled-back save invalidates the content cache

        try setPermissions(0o755, env.root)
        await env.store.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(env.store.sources.map(\.id) == [second, first])
        #expect(env.store.libraryProblem == nil)
    }

    /// The first move's save fails after a second move already applied; the failure must not undo the newer order.
    @Test func failedSaveDoesNotClobberNewerMove() async throws {
        let fileStore = GatedSourcesFileStore()
        let env = makeEnv(sourcesFileStore: fileStore)
        let a = try await addAndSettle(env)
        var draft = m3uDraft
        draft.name = "B"
        let b = try await addAndSettle(env, draft)
        draft.name = "C"
        let c = try await addAndSettle(env, draft)
        #expect(env.store.sources.map(\.id) == [a, b, c])
        await fileStore.arm()   // the next save suspends, then throws

        let first = Task { await env.store.move(fromOffsets: IndexSet(integer: 2), toOffset: 0) }   // [c, a, b]
        while await fileStore.savesInFlight == 0 { await Task.yield() }
        // Saves are serialized, so the second move applies its order now and saves once the first has failed.
        let second = Task { await env.store.move(fromOffsets: IndexSet(integer: 2), toOffset: 0) }  // [b, c, a]
        while env.store.sources.map(\.id) == [c, a, b] { await Task.yield() }
        await fileStore.release()
        await first.value
        await second.value
        #expect(env.store.sources.map(\.id) == [b, c, a])
        #expect(try await env.library.load().sources.map(\.id) == [b, c, a])
        #expect(env.store.libraryProblem == nil)   // the newer save succeeded
    }

    @Test func unreadableSourcesFileIsQuarantinedAndNotOverwritten() async throws {
        let env = makeEnv()
        try FileManager.default.createDirectory(at: env.root, withIntermediateDirectories: true)
        let garbage = Data("{ definitely not json".utf8)
        try garbage.write(to: env.sourcesFile)
        let copy = env.root.appending(path: "sources.unreadable.json")

        await env.store.start()
        #expect(env.store.sources.isEmpty)
        #expect(env.store.libraryProblem == .storage)
        #expect(try Data(contentsOf: copy) == garbage)

        let id = try await addAndSettle(env)
        #expect(env.store.libraryProblem == nil)
        #expect(try Data(contentsOf: copy) == garbage)
        #expect(try await env.library.load().sources.map(\.id) == [id])
    }

    @Test func deleteDuringUpdateValidationThatFailsDoesNotResurrect() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env, xtreamDraft)
        let gate = Gate()
        await env.loading.setChannels { _, _ in
            await gate.pass()
            throw SourceProblem.unreachable
        }
        var edited = try #require(await env.store.draft(for: id))
        edited.xtreamPassword = "changed"
        let update = Task { try await env.store.update(id, with: edited) }
        while await gate.entered == 0 { await Task.yield() }
        await env.store.delete(id)
        await gate.open()
        await #expect(throws: SourceProblem.unreachable) { try await update.value }
        #expect(env.store.sources.isEmpty)
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(try await env.library.cache(for: id) == nil)
        #expect(try await env.library.load().sources.isEmpty)
    }

    /// Cancels while the guide write is in flight (parked behind another operation on the library's per-source
    /// chain). The guide write was already committed, but the channel write that follows must not happen.
    @Test func cancellationAfterGuideWriteSkipsChannelWrite() async throws {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let secrets = GatedSecretStore()
        let library = SourceLibrary(
            secrets: secrets, sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) })
        let clock = TestClock()
        let loading = StubSourceLoading()
        let store = SourcesStore(library: library, loading: loading, now: { clock.now })
        let id = try await store.add(m3uDraft)
        await store.waitForRefresh(id)
        let channelsBefore = try encoded(try await library.cache(for: id)?.channels)
        #expect(try await library.cache(for: id)?.channels.contains { $0.guideChannelID != nil } == true)

        clock.advance(hours: 5)   // only the guide is stale
        let gate = Gate()
        let sourceSecrets = try #require(try await library.secrets(for: id))
        await loading.setGuide { _, _ in
            // Park a blocker on this source's chain so the store's guide write queues behind it.
            await secrets.arm(gate)
            Task { try? await library.setSecrets(sourceSecrets, for: id) }
            while await gate.entered == 0 { await Task.yield() }
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            return GuideLoad(guide: XMLTVGuide(
                channels: [GuideChannel(id: "other", displayNames: ["Other"])],
                programmes: [Programme(guideChannelID: "other", start: now, stop: now.addingTimeInterval(60), title: "Changed")]))
        }
        let refresh = Task { await store.refresh(id, force: false) }
        // Blocker + the store's saveGuide are both on the chain: the store is past its pre-write checks.
        while await library.queuedOperationCount(for: id) < 2 { await Task.yield() }
        await store.setEnabled(false, id: id)
        await gate.open()
        await refresh.value

        let after = try await library.cache(for: id)
        #expect(after?.programmes.first?.title == "Changed")          // the in-flight guide write landed
        #expect(try encoded(after?.channels) == channelsBefore)       // but no channel write followed
    }

    @Test func unquarantinableSourcesFileMakesStoreReadOnly() async throws {
        let env = makeEnv()
        try FileManager.default.createDirectory(at: env.root, withIntermediateDirectories: true)
        let garbage = Data("{ definitely not json".utf8)
        try garbage.write(to: env.sourcesFile)
        try setPermissions(0o555, env.root)   // the rename needs a writable directory
        defer { try? setPermissions(0o755, env.root) }

        await env.store.start()
        #expect(env.store.libraryProblem == .storage)
        await #expect(throws: SourceProblem.storage) { try await env.store.add(m3uDraft) }
        #expect(await env.loading.channelCalls == 0)
        try setPermissions(0o755, env.root)
        #expect(try Data(contentsOf: env.sourcesFile) == garbage)
        #expect(!FileManager.default.fileExists(atPath: env.root.appending(path: "sources.unreadable.json").path(percentEncoded: false)))
        #expect(env.store.libraryProblem == .storage)
        await env.store.setEnabled(false, id: SourceID.new())   // no-ops keep the problem
        await env.store.move(fromOffsets: IndexSet(), toOffset: 0)
        #expect(env.store.libraryProblem == .storage)
        #expect(try Data(contentsOf: env.sourcesFile) == garbage)
    }

    // MARK: Cancellation during validation

    @Test func addCancelledDuringValidationSavesNothing() async throws {
        let gate = Gate()
        let loading = StubSourceLoading(channels: { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(loading: loading)
        let draft = m3uDraft
        let store = env.store
        let task = Task { try await store.add(draft) }
        while await gate.entered == 0 { await Task.yield() }
        task.cancel()
        await gate.open()
        await #expect(throws: CancellationError.self) { try await task.value }

        #expect(env.store.sources.isEmpty)
        #expect(env.store.statuses.isEmpty)
        let ids = await loading.channelSourceIDs
        #expect(ids.count == 1)
        for id in ids {
            #expect(try await env.library.secrets(for: id) == nil)
            #expect(!FileManager.default.fileExists(atPath: env.cacheDirectory(id).path(percentEncoded: false)))
        }
        #expect(!FileManager.default.fileExists(atPath: env.sourcesFile.path(percentEncoded: false)))
    }

    @Test func updateCancelledDuringValidationChangesNothing() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env, xtreamDraft)
        let before = try Data(contentsOf: env.sourcesFile)
        let secretsBefore = try await env.library.secrets(for: id)

        let gate = Gate()
        await env.loading.setChannels { _, id in
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        }
        var edited = xtreamDraft
        edited.name = "Renamed"
        edited.xtreamPassword = "other"
        let store = env.store
        let task = Task { [edited] in try await store.update(id, with: edited) }
        while await gate.entered == 0 { await Task.yield() }
        task.cancel()
        await gate.open()
        await #expect(throws: CancellationError.self) { try await task.value }

        #expect(env.store.sources.first?.name == "Xt")
        #expect(try await env.library.secrets(for: id) == secretsBefore)
        #expect(try Data(contentsOf: env.sourcesFile) == before)
    }

    // MARK: Atomic commit

    private func makeGatedEnv(loading: StubSourceLoading = StubSourceLoading()) -> (store: SourcesStore, library: SourceLibrary, secrets: GatedSecretStore, root: URL) {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let secrets = GatedSecretStore()
        let library = SourceLibrary(
            secrets: secrets, sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) })
        return (SourcesStore(library: library, loading: loading), library, secrets, root)
    }

    @Test func addCommitFailureRollsBackEverything() async throws {
        let env = makeEnv()
        // A non-empty directory where sources.json belongs makes the final save fail
        // after secrets and the channel cache were already written.
        try FileManager.default.createDirectory(at: env.sourcesFile, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: env.sourcesFile.appending(path: "keep"))

        await #expect(throws: SourceProblem.storage) { try await env.store.add(m3uDraft) }

        #expect(env.store.sources.isEmpty)
        #expect(env.store.statuses.isEmpty)
        let ids = await env.loading.channelSourceIDs
        #expect(ids.count == 1)
        for id in ids {
            #expect(try await env.library.secrets(for: id) == nil)
            #expect(!FileManager.default.fileExists(atPath: env.cacheDirectory(id).path(percentEncoded: false)))
        }
        #expect(FileManager.default.fileExists(atPath: env.sourcesFile.appending(path: "keep").path(percentEncoded: false)))
    }

    @Test func addRollbackCleansCacheWhenSecretDeletionFails() async throws {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = SourceLibrary(
            secrets: DeleteFailingSecretStore(), sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) })
        let loading = StubSourceLoading()
        let store = SourcesStore(library: library, loading: loading)
        let sourcesFile = root.appending(path: "sources.json")
        try FileManager.default.createDirectory(at: sourcesFile, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: sourcesFile.appending(path: "keep"))

        await #expect(throws: SourceProblem.storage) { try await store.add(m3uDraft) }

        #expect(store.sources.isEmpty)
        #expect(store.libraryProblem == .storage)
        let ids = await loading.channelSourceIDs
        #expect(ids.count == 1)
        for id in ids {
            let dir = root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory)
            #expect(!FileManager.default.fileExists(atPath: dir.path(percentEncoded: false)))
        }
    }

    private struct DeleteFailingSecretStore: SecretStore {
        struct Failure: Error {}
        let base = InMemorySecretStore()
        func data(for account: String) async throws -> Data? { try await base.data(for: account) }
        func setData(_ data: Data?, for account: String) async throws {
            if data == nil { throw Failure() }
            try await base.setData(data, for: account)
        }
        func storeIfAbsent(_ data: Data, for account: String) async throws -> Data {
            try await base.storeIfAbsent(data, for: account)
        }
    }

    @Test func cancelAfterValidationStillCompletesCommit() async throws {
        let env = makeGatedEnv()
        let gate = Gate()
        await env.secrets.arm(gate)
        let store = env.store
        let draft = m3uDraft
        let task = Task { try await store.add(draft) }
        while await gate.entered == 0 { await Task.yield() }   // validation done, commit under way
        task.cancel()
        await gate.open()
        let result = await task.result
        let id = try result.get()   // the commit is not cancellable

        #expect(env.store.sources.map(\.id) == [id])
        #expect(try await env.library.secrets(for: id) != nil)
        #expect(try await env.library.cache(for: id) != nil)
        #expect(try await env.library.load().sources.map(\.id) == [id])
    }

    @Test func updateCommitFailureRestoresOldState() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env, xtreamDraft)
        let oldSecrets = try await env.library.secrets(for: id)
        let oldChannels = try await env.library.cache(for: id)?.channels.map(\.name)
        #expect(oldChannels == ["ESPN HD", "Mystery"])

        // Break the final save: sources.json becomes a non-empty directory.
        try FileManager.default.removeItem(at: env.sourcesFile)
        try FileManager.default.createDirectory(at: env.sourcesFile, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: env.sourcesFile.appending(path: "keep"))
        await env.loading.setChannels { _, id in
            let load = StubSourceLoading.channelLoad(id)
            return ChannelLoad(channels: [load.channels[0]], guideURLs: load.guideURLs, account: nil)
        }

        var edited = xtreamDraft
        edited.name = "Renamed"
        edited.xtreamPassword = "other"
        await #expect(throws: SourceProblem.storage) { try await env.store.update(id, with: edited) }

        #expect(env.store.sources.first?.name == "Xt")
        #expect(try await env.library.secrets(for: id) == oldSecrets)
        #expect(try await env.library.cache(for: id)?.channels.map(\.name) == oldChannels)
        #expect(env.store.statuses[id]?.channelCount == 2)
    }

    // MARK: Verified snapshot and rollback failures

    private func makeSpyEnv(loading: StubSourceLoading = StubSourceLoading()) -> (
        store: SourcesStore, library: SourceLibrary, secrets: SpyingSecretStore, loading: StubSourceLoading, root: URL
    ) {
        let root = URL.temporaryDirectory.appending(path: "SpotterTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let secrets = SpyingSecretStore()
        let library = SourceLibrary(
            secrets: secrets, sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) })
        return (SourcesStore(library: library, loading: loading), library, secrets, loading, root)
    }

    @Test func updateAbortsWhenOldSnapshotUnreadable() async throws {
        let env = makeSpyEnv()
        let id = try await env.store.add(xtreamDraft)
        await env.store.waitForRefresh(id)
        let directory = env.root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory)
        // Corrupt channel cache that can't be deleted: reading it throws.
        try Data("garbage".utf8).write(to: directory.appending(path: "channels.bin"))
        try setPermissions(0o555, directory)
        defer { try? setPermissions(0o755, directory) }
        let writesBefore = await env.secrets.sourceWrites

        var edited = xtreamDraft
        edited.name = "Renamed"
        edited.xtreamPassword = "other"
        await #expect(throws: SourceProblem.storage) { try await env.store.update(id, with: edited) }

        #expect(await env.secrets.sourceWrites == writesBefore)
        #expect(env.store.sources.first?.name == "Xt")
        try setPermissions(0o755, directory)
        #expect(try await env.library.secrets(for: id)?.xtreamPassword == "pw")
    }

    @Test func rollbackFailureSetsLibraryProblem() async throws {
        // Saving the channel cache fails (a file sits where its directory belongs), and so does deleting the secrets.
        let rootBox = Box<URL?>(nil)
        let loading = StubSourceLoading(channels: { _, id in
            if let root = rootBox.value {
                try Data("x".utf8).write(to: root.appending(path: id.rawValue.uuidString))
            }
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeSpyEnv(loading: loading)
        rootBox.value = env.root
        try FileManager.default.createDirectory(at: env.root, withIntermediateDirectories: true)
        await env.secrets.failDeletes()

        await #expect(throws: SourceProblem.storage) { try await env.store.add(m3uDraft) }

        #expect(env.store.sources.isEmpty)
        #expect(env.store.libraryProblem == .storage)
    }

    // MARK: Final review fixes

    @Test func failedCleanupKeepsDeletionPendingAndSurfacesProblem() async throws {
        let env = makeSpyEnv()
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        await env.secrets.failDeletes()

        await env.store.delete(id)

        #expect(env.store.sources.isEmpty)
        #expect(env.store.libraryProblem == .storage)
        let persisted = try await env.library.load()
        #expect(persisted.sources.isEmpty)
        #expect(persisted.pendingDeletions == [id])
    }

    @Test func startRetriesPendingDeletionsAndClearsThem() async throws {
        let env = makeSpyEnv()
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        await env.secrets.failDeletes()
        await env.store.delete(id)
        #expect(try await env.library.secrets(for: id) != nil)   // cleanup really failed

        await env.secrets.allowDeletes()
        let fresh = SourcesStore(library: env.library, loading: env.loading)
        await fresh.start()

        #expect(fresh.libraryProblem == nil)
        #expect(try await env.library.secrets(for: id) == nil)
        #expect(!FileManager.default.fileExists(atPath: env.root.appending(path: id.rawValue.uuidString).path(percentEncoded: false)))
        #expect(try await env.library.load().pendingDeletions.isEmpty)
    }

    @Test func startKeepsPendingDeletionWhileCleanupStillFails() async throws {
        let env = makeSpyEnv()
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        await env.secrets.failDeletes()
        await env.store.delete(id)

        let fresh = SourcesStore(library: env.library, loading: env.loading)
        await fresh.start()

        #expect(fresh.libraryProblem == .storage)
        #expect(try await env.library.load().pendingDeletions == [id])
    }

    @Test func secretReadErrorIsStorageNotCredentialsMissing() async throws {
        let env = makeSpyEnv()
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        await env.secrets.failReads()

        await env.store.refresh(id, force: true)

        #expect(env.store.statuses[id]?.channelsProblem == .storage)
        #expect(env.store.statuses[id]?.guideProblem == .storage)
    }

    @Test func missingSecretsInGuideStepAreCredentialsMissing() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        try await env.library.setSecrets(nil, for: id)
        env.clock.advance(hours: 5)   // channels still fresh, guide stale

        await env.store.refresh(id, force: false)

        #expect(env.store.statuses[id]?.guideProblem == .credentialsMissing)
        #expect(env.store.statuses[id]?.channelsProblem == nil)
    }

    // MARK: Load progress

    private nonisolated static let t0 = ContinuousClock.now
    private nonisolated static let connecting = LoadProgress.connecting(.m3u, startedAt: t0)
    private nonisolated static func downloading(_ channels: Int, startedAt: ContinuousClock.Instant = t0) -> LoadProgress {
        LoadProgress(
            phase: .downloading, kind: .m3u, channels: channels, bytesReceived: Int64(channels) * 10,
            bytesExpected: nil, startedAt: startedAt)
    }

    /// Yields until `condition` holds (bounded, so a bug fails instead of hanging).
    private func settle(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<5_000 {
            if condition() { return }
            await Task.yield()
        }
    }

    @Test func checkProgressFlowsDuringAdd() async throws {
        let steps = StepGate()
        let loading = StubSourceLoading(channelsWithProgress: { _, id, progress in
            for update in [Self.connecting, Self.downloading(10), Self.downloading(20), Self.downloading(30)] {
                progress?(update)
                await steps.wait()
            }
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeGatedEnv(loading: loading)
        let secretGate = Gate()
        await env.secrets.arm(secretGate)
        let store = env.store
        let draft = m3uDraft
        let task = Task { try await store.add(draft) }

        var seen: [LoadProgress?] = []
        for (index, expected) in [Self.connecting, Self.downloading(10), Self.downloading(20), Self.downloading(30)].enumerated() {
            while await steps.waiting <= index { await Task.yield() }
            await settle { store.checkProgress == expected }
            seen.append(store.checkProgress)
            await steps.release()
        }
        while await secretGate.entered == 0 { await Task.yield() }
        #expect(store.checkProgress?.phase == .saving)
        #expect(store.checkProgress?.channels == 2)
        await secretGate.open()
        _ = try await task.value

        #expect(seen == [Self.connecting, Self.downloading(10), Self.downloading(20), Self.downloading(30)])
        #expect(store.checkProgress == nil)
    }

    /// Adds a source with the plain stub, then makes channel loads park after one progress update.
    private func parkedRefreshEnv() async throws -> (env: Env, id: SourceID, gate: Gate) {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        let gate = Gate()
        await env.loading.setChannelsWithProgress { _, id, progress in
            progress?(Self.downloading(5))
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        }
        return (env, id, gate)
    }

    @Test func refreshProgressClearsOnDisable() async throws {
        let (env, id, gate) = try await parkedRefreshEnv()
        let store = env.store
        let refresh = Task { await store.refresh(id, force: true) }
        await settle { store.refreshProgress[id]?.phase == .downloading }
        #expect(store.refreshProgress[id] == Self.downloading(5))

        await store.setEnabled(false, id: id)
        #expect(store.refreshProgress[id] == nil)
        await gate.open()
        await refresh.value
        await store.waitForRefresh(id)
        #expect(store.refreshProgress[id] == nil)
    }

    @Test func refreshProgressClearsOnDelete() async throws {
        let (env, id, gate) = try await parkedRefreshEnv()
        let store = env.store
        let refresh = Task { await store.refresh(id, force: true) }
        await settle { store.refreshProgress[id]?.phase == .downloading }
        #expect(store.refreshProgress[id] != nil)

        await store.delete(id)
        #expect(store.refreshProgress[id] == nil)
        await gate.open()
        await refresh.value
        await store.waitForRefresh(id)
        #expect(store.refreshProgress[id] == nil)
    }

    @Test func refreshProgressClearsWhenTheRefreshEnds() async throws {
        let (env, id, gate) = try await parkedRefreshEnv()
        let store = env.store
        let refresh = Task { await store.refresh(id, force: true) }
        await settle { store.refreshProgress[id] != nil }
        await gate.open()
        await refresh.value
        #expect(store.refreshProgress.isEmpty)
    }

    @Test func cancelledCheckClearsProgress() async throws {
        let gate = Gate()
        let loading = StubSourceLoading(channelsWithProgress: { _, id, progress in
            progress?(Self.connecting)
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(loading: loading)
        let store = env.store
        let draft = m3uDraft
        let task = Task { try await store.add(draft) }
        await settle { store.checkProgress != nil }
        #expect(store.checkProgress == Self.connecting)

        store.cancelCheck()
        task.cancel()
        #expect(store.checkProgress == nil)
        await gate.open()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(store.checkProgress == nil)
        #expect(store.sources.isEmpty)
    }

    @Test func staleCallbackAfterCancelIsDropped() async throws {
        let gate = Gate()
        let callback = Box<(@Sendable (LoadProgress) -> Void)?>(nil)
        let loading = StubSourceLoading(channelsWithProgress: { _, id, progress in
            callback.value = progress
            progress?(Self.connecting)
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(loading: loading)
        let store = env.store
        let draft = m3uDraft
        let task = Task { try await store.add(draft) }
        await settle { store.checkProgress != nil }

        store.cancelCheck()
        task.cancel()
        callback.value?(Self.downloading(99))
        for _ in 0..<200 { await Task.yield() }
        #expect(store.checkProgress == nil)

        await gate.open()
        _ = await task.result
        #expect(store.checkProgress == nil)
    }

    @Test func cancelledCheckCannotClearANewerCheck() async throws {
        let gateA = Gate()
        let gateB = Gate()
        let calls = Box(0)
        let loading = StubSourceLoading(channelsWithProgress: { _, id, progress in
            calls.value += 1
            if calls.value == 1 {
                progress?(Self.connecting)
                await gateA.pass()
            } else {
                progress?(Self.downloading(7))
                await gateB.pass()
            }
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeEnv(loading: loading)
        let store = env.store
        let draftA = m3uDraft
        let draftB = SourceDraft(name: "Other", kind: .m3u, m3uURL: "http://example.com/other.m3u")
        let taskA = Task { try await store.add(draftA) }
        while await gateA.entered == 0 { await Task.yield() }
        await settle { store.checkProgress == Self.connecting }

        store.cancelCheck()
        taskA.cancel()
        let taskB = Task { try await store.add(draftB) }
        while await gateB.entered == 0 { await Task.yield() }
        await settle { store.checkProgress == Self.downloading(7) }

        await gateA.open()
        _ = await taskA.result
        for _ in 0..<200 { await Task.yield() }
        #expect(store.checkProgress == Self.downloading(7))

        await gateB.open()
        _ = try await taskB.value
        #expect(store.checkProgress == nil)
    }

    @Test func guideOnlyRefreshHasNoChannelProgress() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        let gate = Gate()
        await env.loading.setGuide { _, _ in
            await gate.pass()
            return StubSourceLoading.guideLoad()
        }
        env.clock.advance(hours: 5)   // channels fresh, guide stale
        let store = env.store
        let refresh = Task { await store.refresh(id, force: false) }
        while await gate.entered == 0 { await Task.yield() }

        #expect(store.refreshing.contains(id))
        #expect(store.refreshProgress[id] == nil)
        await gate.open()
        await refresh.value
        #expect(store.refreshProgress.isEmpty)
        #expect(await env.loading.channelCalls == 1)
    }

    @Test func previousChannelCountComesFromStatus() async throws {
        let env = makeEnv()
        let id = try await addAndSettle(env)
        #expect(env.store.previousChannelCount(for: id) == 2)
        #expect(env.store.previousChannelCount(for: .new()) == nil)

        let empty = Source(id: .new(), name: "Empty", kind: .m3u, addedAt: .now)
        env.store.seedForPreview(sources: [empty], statuses: [empty.id: .empty], refreshing: [])
        #expect(env.store.previousChannelCount(for: empty.id) == nil)
    }

    // MARK: Progress tokens are invalidated before awaits

    /// Bounded wait on an async condition, so a regression fails instead of hanging.
    private func spin(_ condition: () async -> Bool) async {
        for _ in 0..<20_000 {
            if await condition() { return }
            await Task.yield()
        }
    }

    @Test func cancelledUpdateCannotTouchANewerCheck() async throws {
        let gateB = Gate()
        let calls = Box(0)
        let loading = StubSourceLoading(channelsWithProgress: { _, id, progress in
            calls.value += 1
            if calls.value > 1 {
                progress?(Self.downloading(7))
                await gateB.pass()
            }
            return StubSourceLoading.channelLoad(id)
        })
        let env = makeGatedEnv(loading: loading)
        let id = try await env.store.add(m3uDraft)
        await env.store.waitForRefresh(id)
        let readGate = Gate()
        await env.secrets.armReads(readGate)
        let store = env.store
        var changed = m3uDraft
        changed.m3uURL = "http://example.com/changed.m3u"
        let changedDraft = changed
        let taskA = Task { try await store.update(id, with: changedDraft) }
        await spin { await readGate.entered > 0 }   // A is suspended reading secrets

        store.cancelCheck()
        taskA.cancel()
        let draftB = SourceDraft(name: "Other", kind: .m3u, m3uURL: "http://example.com/other.m3u")
        let taskB = Task { try await store.add(draftB) }
        await spin { await gateB.entered > 0 }
        await settle { store.checkProgress == Self.downloading(7) }

        await readGate.open()
        await #expect(throws: CancellationError.self) { try await taskA.value }
        for _ in 0..<200 { await Task.yield() }
        #expect(store.checkProgress == Self.downloading(7))
        #expect(calls.value == 2)   // A never started a load

        await gateB.open()
        _ = try await taskB.value
        #expect(store.checkProgress == nil)
    }

    /// A source whose refresh is parked mid-download, with `sources.json` saves held open once armed.
    private func heldPersistenceEnv() async throws -> (
        env: Env, id: SourceID, file: GatedSourcesFileStore, gate: Gate, callback: Box<(@Sendable (LoadProgress) -> Void)?>
    ) {
        let file = GatedSourcesFileStore()
        let env = makeEnv(sourcesFileStore: file)
        let id = try await addAndSettle(env)
        let gate = Gate()
        let callback = Box<(@Sendable (LoadProgress) -> Void)?>(nil)
        await env.loading.setChannelsWithProgress { _, id, progress in
            callback.value = progress
            progress?(Self.downloading(5))
            await gate.pass()
            return StubSourceLoading.channelLoad(id)
        }
        let store = env.store
        let refresh = Task { await store.refresh(id, force: true) }
        await settle { store.refreshProgress[id] != nil }
        _ = refresh
        await file.arm()
        return (env, id, file, gate, callback)
    }

    @Test func disableInvalidatesProgressBeforePersistenceFinishes() async throws {
        let (env, id, file, gate, callback) = try await heldPersistenceEnv()
        let store = env.store
        let disable = Task { await store.setEnabled(false, id: id) }
        await spin { await file.savesInFlight > 0 }

        #expect(store.refreshProgress[id] == nil)
        callback.value?(Self.downloading(9))
        for _ in 0..<200 { await Task.yield() }
        #expect(store.refreshProgress[id] == nil)

        // The save fails: the change rolls back and the refresh starts over.
        await file.release()
        await disable.value
        #expect(store.sources.first?.isEnabled == true)
        await spin { await env.loading.channelCalls >= 3 }
        #expect(store.refreshing.contains(id))
        await gate.open()
        await store.waitForRefresh(id)
    }

    @Test func deleteInvalidatesProgressBeforePersistenceFinishes() async throws {
        let (env, id, file, gate, callback) = try await heldPersistenceEnv()
        let store = env.store
        let delete = Task { await store.delete(id) }
        await spin { await file.savesInFlight > 0 }

        #expect(store.refreshProgress[id] == nil)
        callback.value?(Self.downloading(9))
        for _ in 0..<200 { await Task.yield() }
        #expect(store.refreshProgress[id] == nil)

        await file.release()
        await delete.value
        #expect(store.sources.map(\.id) == [id])
        await spin { await env.loading.channelCalls >= 3 }
        #expect(store.refreshing.contains(id))
        await gate.open()
        await store.waitForRefresh(id)
    }

    // MARK: Per-load progress tokens

    private func capturingLoading(fail: Bool) -> (StubSourceLoading, Box<(@Sendable (LoadProgress) -> Void)?>) {
        let callback = Box<(@Sendable (LoadProgress) -> Void)?>(nil)
        let loading = StubSourceLoading(channelsWithProgress: { _, id, progress in
            callback.value = progress
            if fail { throw SourceProblem.unreachable }
            return StubSourceLoading.channelLoad(id)
        })
        return (loading, callback)
    }

    @Test func lateCheckCallbackAfterAddIsDropped() async throws {
        let (loading, callback) = capturingLoading(fail: false)
        let env = makeEnv(loading: loading)
        _ = try await env.store.add(m3uDraft)
        callback.value?(Self.downloading(9))
        for _ in 0..<200 { await Task.yield() }
        #expect(env.store.checkProgress == nil)
    }

    @Test func lateCheckCallbackAfterFailedAddIsDropped() async throws {
        let (loading, callback) = capturingLoading(fail: true)
        let env = makeEnv(loading: loading)
        await #expect(throws: SourceProblem.unreachable) { try await env.store.add(m3uDraft) }
        callback.value?(Self.downloading(9))
        for _ in 0..<200 { await Task.yield() }
        #expect(env.store.checkProgress == nil)
    }

    @Test func lateRefreshCallbackDuringGuideStepIsDropped() async throws {
        for fail in [false, true] {
            let env = makeEnv()
            let id = try await addAndSettle(env)
            let callback = Box<(@Sendable (LoadProgress) -> Void)?>(nil)
            let guideGate = Gate()
            await env.loading.setChannelsWithProgress { _, id, progress in
                callback.value = progress
                if fail { throw SourceProblem.unreachable }
                return StubSourceLoading.channelLoad(id)
            }
            await env.loading.setGuide { _, _ in
                await guideGate.pass()
                return StubSourceLoading.guideLoad()
            }
            let store = env.store
            let refresh = Task { await store.refresh(id, force: true) }
            await spin { await guideGate.entered > 0 }   // channels step is over, guide step in flight
            callback.value?(Self.downloading(9))
            for _ in 0..<200 { await Task.yield() }
            #expect(store.refreshProgress[id] == nil)
            await guideGate.open()
            await refresh.value
            #expect(store.refreshProgress[id] == nil)
        }
    }
}
