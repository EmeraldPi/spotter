import Foundation
import Matching
import Observation
import SpotterModels
import SpotterSearch
import Testing
@testable import Spotter

private let sourceA = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
private let sourceB = SourceID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!)
private let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
private let fixedNow = Date(timeIntervalSince1970: 1_795_262_400)

private func utc() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

private func competitor(_ id: String, _ name: String, score: String? = nil) -> Competitor {
    Competitor(
        key: TeamKey(leagueID: nba.id, teamID: id), displayName: name, shortName: name,
        abbreviation: String(name.prefix(3)).uppercased(), location: nil, colorHex: nil, alternateColorHex: nil,
        logoURL: nil, logoDarkURL: nil, score: score, isHome: false)
}

private func game(
    _ id: String = "g1", away: String = "Lakers", home: String = "Celtics", awayScore: String? = nil,
    state: GameState = .scheduled, detail: String = ""
) -> Game {
    Game(
        id: id, league: nba, startDate: fixedNow.addingTimeInterval(3600), name: "\(away) at \(home)",
        shortName: "\(away) @ \(home)", status: GameStatus(state: state, shortDetail: detail, detail: detail),
        away: competitor("a-\(away)", away, score: awayScore), home: competitor("h-\(home)", home), broadcasts: [])
}

private func channel(_ name: String, source: SourceID = sourceA) -> Channel {
    Channel(
        id: ChannelID(sourceID: source, key: name), sourceID: source, name: name, normalizedName: name,
        streamURL: URL(string: "http://example.invalid/\(name.replacingOccurrences(of: " ", with: "-"))")!)
}

private func content(_ names: [String]) -> SourceContent { content(sourceA, order: 0, names) }

private func content(_ source: SourceID, order: Int = 0, _ names: [String]) -> SourceContent {
    SourceContent(
        sourceID: source, sourceName: "Source", order: order, channels: names.map { channel($0, source: source) },
        guideChannelIDs: [], programmes: [])
}

private struct SearchFailure: Error {}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func bump() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

/// Injected services with independent gates and counters; the store never sleeps or searches for real.
@MainActor
private struct Rig {
    let sleepGate = SearchTestGate(open: false)
    let loadGate = SearchTestGate(open: true)
    let scheduleGate = SearchTestGate(open: true)
    let channelGate = SearchTestGate(open: true)
    let sleeps = SearchTestCounter()
    let loads = SearchTestCounter()
    let schedules = SearchTestCounter()
    let channelScans = SearchTestCounter()
    let store: SearchStore

    init(swallowCancellation: Bool = false, channelError: (any Error)? = nil) {
        let sleepGate = sleepGate, scheduleGate = scheduleGate, channelGate = channelGate
        let sleeps = sleeps, schedules = schedules, channelScans = channelScans
        store = SearchStore(
            now: { fixedNow }, calendar: utc(),
            sleep: { duration in
                await sleeps.bump("\(duration)")
                try await sleepGate.wait()
            },
            searchSchedule: { query, games, now, calendar in
                await schedules.bump(query)
                if swallowCancellation { try? await scheduleGate.wait() } else { try await scheduleGate.wait() }
                return try SearchEngine.searchSchedule(query, games: games, now: now, calendar: calendar)
            },
            searchChannels: { query, snapshot in
                await channelScans.bump(query)
                if swallowCancellation { try? await channelGate.wait() } else { try await channelGate.wait() }
                if let channelError { throw channelError }
                return try SearchEngine.searchChannels(query, snapshot: snapshot)
            })
    }

    func loader(_ sources: [SourceContent]) -> @MainActor @Sendable () async -> [SourceContent] {
        let loads = loads, loadGate = loadGate
        return {
            await loads.bump()
            try? await loadGate.wait()
            return sources
        }
    }

    @discardableResult
    func start(
        _ query: String, games: [Game] = [], gamesRevision: Int = 1, contentRevision: Int = 1,
        enabled: Set<SourceID> = [sourceA], sources: [SourceContent]
    ) -> Task<Void, Never> {
        let store = store, load = loader(sources)
        return Task { @MainActor in
            await store.update(
                query: query, games: games, gamesRevision: gamesRevision, contentRevision: contentRevision,
                enabledSourceIDs: enabled, loadContent: load)
        }
    }

    /// Runs one update to completion with the debounce open.
    func settle(
        _ query: String, games: [Game] = [], gamesRevision: Int = 1, contentRevision: Int = 1,
        enabled: Set<SourceID> = [sourceA], sources: [SourceContent]
    ) async {
        await sleepGate.open()
        await start(
            query, games: games, gamesRevision: gamesRevision, contentRevision: contentRevision, enabled: enabled,
            sources: sources
        ).value
    }
}

private func names(_ results: SearchResults) -> [String] { results.channels.map(\.channel.name) }

@MainActor
struct SearchStoreTests {
    @Test func noContentReadBefore250ms() async {
        let rig = Rig()
        let task = rig.start("lakers", sources: [content(["Lakers HD"])])
        await rig.sleepGate.untilEntered(1)
        #expect(await rig.loads.value == 0)
        #expect(await rig.sleeps.items == ["\(Duration.milliseconds(250))"])
        #expect(rig.store.isSearching)
        await rig.sleepGate.open()
        await task.value
        #expect(await rig.loads.value == 1)
        #expect(names(rig.store.results) == ["Lakers HD"])
        #expect(rig.store.isSearching == false)
        #expect(rig.store.problem == nil)
    }

    @Test func threeRapidUpdatesPublishOnlyLatestAndLoadOnce() async {
        let rig = Rig()
        let sources = [content(["Lakers HD", "Celtics HD", "Heat HD"])]
        let first = rig.start("lakers", sources: sources)
        await rig.sleepGate.untilEntered(1)
        let second = rig.start("celtics", sources: sources)
        await rig.sleepGate.untilEntered(2)
        let third = rig.start("heat", sources: sources)
        await rig.sleepGate.untilEntered(3)
        await rig.sleepGate.open()
        await first.value
        await second.value
        await third.value
        #expect(await rig.loads.value == 1)
        #expect(await rig.channelScans.items == ["heat"])
        #expect(names(rig.store.results) == ["Heat HD"])
    }

    @Test func blankClearsImmediatelyWithoutLoading() async {
        let rig = Rig()
        let sources = [content(["Lakers HD"])]
        await rig.settle("lakers", sources: sources)
        #expect(names(rig.store.results) == ["Lakers HD"])

        await rig.sleepGate.close()
        await rig.start("   ", sources: sources).value
        #expect(rig.store.results == .empty)
        #expect(rig.store.isSearching == false)
        #expect(await rig.loads.value == 1)
        #expect(await rig.sleeps.value == 1)
    }

    @Test func blankInvalidatesPendingWork() async {
        let rig = Rig()
        let sources = [content(["Lakers HD"])]
        let pending = rig.start("lakers", sources: sources)
        await rig.sleepGate.untilEntered(1)
        await rig.start("", sources: sources).value
        #expect(rig.store.results == .empty)
        #expect(rig.store.isSearching == false)
        await rig.sleepGate.open()
        await pending.value
        #expect(rig.store.results == .empty)
        #expect(rig.store.isSearching == false)
        #expect(await rig.loads.value == 0)
    }

    @Test func changedQueryClearsOldResultsBeforeDebounce() async {
        let rig = Rig()
        let sources = [content(["Lakers HD", "Celtics HD"])]
        await rig.settle("lakers", sources: sources)
        #expect(rig.store.results.channels.count == 1)

        await rig.sleepGate.close()
        let task = rig.start("celtics", sources: sources)
        await rig.sleepGate.untilEntered(2)
        #expect(rig.store.results == .empty)
        #expect(rig.store.isSearching)
        await rig.sleepGate.open()
        await task.value
        #expect(names(rig.store.results) == ["Celtics HD"])
    }

    @Test func sameQueryRefreshKeepsPopulatedResults() async {
        let rig = Rig()
        let sources = [content(["Lakers HD"])]
        await rig.settle("lakers", sources: sources)

        await rig.sleepGate.close()
        let task = rig.start("lakers", contentRevision: 2, sources: sources)
        await rig.sleepGate.untilEntered(2)
        #expect(names(rig.store.results) == ["Lakers HD"])
        #expect(rig.store.isSearching)
        await rig.sleepGate.open()
        await task.value
        #expect(names(rig.store.results) == ["Lakers HD"])
        #expect(rig.store.isSearching == false)
    }

    @Test func staleLoadCannotOverwriteNewQuery() async {
        let rig = Rig()
        let sources = [content(["Lakers HD", "Celtics HD"])]
        await rig.sleepGate.open()
        await rig.loadGate.close()
        let stale = rig.start("lakers", sources: sources)
        await rig.loadGate.untilEntered(1)
        await rig.loadGate.open()
        let latest = rig.start("celtics", sources: sources)
        await stale.value
        await latest.value
        #expect(names(rig.store.results) == ["Celtics HD"])
        #expect(rig.store.isSearching == false)
    }

    @Test func staleWorkerCompletionCannotOverwriteNewQuery() async {
        let rig = Rig(swallowCancellation: true)
        let sources = [content(["Lakers HD", "Celtics HD"])]
        await rig.sleepGate.open()
        await rig.channelGate.close()
        let stale = rig.start("lakers", sources: sources)
        await rig.channelGate.untilEntered(1)
        let latest = rig.start("celtics", sources: sources)
        await rig.channelGate.untilEntered(2)
        await rig.channelGate.open()
        await stale.value
        await latest.value
        #expect(names(rig.store.results) == ["Celtics HD"])
        #expect(rig.store.isSearching == false)
    }

    @Test func cancelDuringDebounceLeavesNoSpinner() async {
        let rig = Rig()
        let task = rig.start("lakers", sources: [content(["Lakers HD"])])
        await rig.sleepGate.untilEntered(1)
        #expect(rig.store.isSearching)
        rig.store.cancel()
        #expect(rig.store.isSearching == false)
        await task.value
        #expect(rig.store.isSearching == false)
        #expect(rig.store.problem == nil)
        #expect(await rig.loads.value == 0)
    }

    @Test func sameQueryNewGamesRerunsScheduleButReusesChannelCache() async {
        let rig = Rig()
        let sources = [content(["Lakers HD"])]
        await rig.settle("lakers", games: [game()], sources: sources)
        await rig.start("lakers", games: [game(awayScore: "10")], gamesRevision: 2, sources: sources).value
        #expect(await rig.schedules.value == 2)
        #expect(await rig.channelScans.value == 1)
        #expect(await rig.loads.value == 1)
        #expect(await rig.sleeps.value == 1)
    }

    @Test func sameQueryNewSourceRevisionReloads() async {
        let rig = Rig()
        await rig.settle("lakers", sources: [content(["Lakers HD"])])
        await rig.settle("lakers", contentRevision: 2, sources: [content(["Lakers HD", "Lakers SD"])])
        #expect(await rig.loads.value == 2)
        #expect(await rig.channelScans.value == 2)
        #expect(names(rig.store.results) == ["Lakers HD", "Lakers SD"])
    }

    @Test func unchangedRevisionAndEnabledSetReusesSourceSnapshot() async {
        let rig = Rig()
        let sources = [content(["Lakers HD", "Celtics HD"])]
        await rig.settle("lakers", sources: sources)
        await rig.settle("celtics", sources: sources)
        #expect(await rig.loads.value == 1)
        #expect(await rig.channelScans.value == 2)
        #expect(names(rig.store.results) == ["Celtics HD"])
    }

    @Test func enabledSetChangeInvalidatesSourceSnapshot() async {
        let rig = Rig()
        let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
        await rig.settle("lakers", enabled: [sourceA], sources: sources)
        await rig.settle("lakers", enabled: [sourceA, sourceB], sources: sources)
        #expect(await rig.loads.value == 2)
        #expect(names(rig.store.results) == ["Lakers A", "Lakers B"])
    }

    @Test func oldRevisionBuildCannotReplaceNewCache() async {
        let rig = Rig()
        let oldGate = SearchTestGate(open: false)
        let oldLoads = SearchTestCounter()
        let store = rig.store
        let oldContent = [content(["Lakers OLD"])]
        await rig.sleepGate.open()
        let stale = Task { @MainActor in
            await store.update(
                query: "lakers", games: [], gamesRevision: 1, contentRevision: 1, enabledSourceIDs: [sourceA],
                loadContent: {
                    await oldLoads.bump()
                    try? await oldGate.wait()
                    return oldContent
                })
        }
        await oldGate.untilEntered(1)
        await rig.start("lakers", contentRevision: 2, sources: [content(["Lakers NEW"])]).value
        await oldGate.open()
        await stale.value
        #expect(names(store.results) == ["Lakers NEW"])

        // The revision-2 cache survives: the same key does not reload.
        await rig.start("lakers", gamesRevision: 2, contentRevision: 2, sources: [content(["Lakers NEW"])]).value
        #expect(names(store.results) == ["Lakers NEW"])
        #expect(await rig.loads.value == 1)
        #expect(await oldLoads.value == 1)
    }

    @Test func scoreUpdateWithUnchangedQueryAndContentRevisionUpdatesGamesWithoutRescanningChannels() async {
        let rig = Rig()
        var names = (0..<100_000).map { "Channel \($0)" }
        names.append(contentsOf: ["Lakers Pass 1", "Lakers Pass 2"])
        let sources = [content(names)]
        let initial = game(awayScore: "5", state: .live, detail: "Q1")
        await rig.settle("lakers", games: [initial], sources: sources)
        let before = rig.store.results
        #expect(before.channels.map(\.channel.name) == ["Lakers Pass 1", "Lakers Pass 2"])
        #expect(before.games.first?.away.score == "5")

        let searching = Flag()
        let store = rig.store
        withObservationTracking { _ = store.isSearching } onChange: { searching.bump() }

        let updated = game(awayScore: "12", state: .live, detail: "Q2")
        await rig.start("lakers", games: [updated], gamesRevision: 2, sources: sources).value

        let after = rig.store.results
        #expect(after.games.first?.away.score == "12")
        #expect(after.teams.contains { $0.nextGame?.away.score == "12" })
        #expect(after.channels == before.channels)
        #expect(after.hasMoreChannels == before.hasMoreChannels)
        #expect(await rig.channelScans.value == 1)
        #expect(await rig.loads.value == 1)
        #expect(await rig.sleeps.value == 1)
        #expect(await rig.schedules.value == 2)
        #expect(searching.value == 0)
    }

    @Test func gamesUpdateDuringSameKeyChannelWorkReusesWorker() async {
        let rig = Rig()
        let sources = [content(["Lakers HD"])]
        await rig.sleepGate.open()
        await rig.channelGate.close()
        let first = rig.start("lakers", games: [game(awayScore: "1")], sources: sources)
        await rig.channelGate.untilEntered(1)
        let second = rig.start("lakers", games: [game(awayScore: "2")], gamesRevision: 2, sources: sources)
        await rig.scheduleGateEntries(2)
        await rig.channelGate.open()
        await first.value
        await second.value
        #expect(await rig.channelScans.value == 1)
        #expect(await rig.loads.value == 1)
        #expect(rig.store.results.games.first?.away.score == "2")
        #expect(names(rig.store.results) == ["Lakers HD"])
        #expect(rig.store.isSearching == false)
    }

    @Test func disablingSourceBeforeRevisionBumpExcludesItsChannels() async {
        let rig = Rig()
        let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
        await rig.settle("lakers", enabled: [sourceA, sourceB], sources: sources)
        #expect(names(rig.store.results) == ["Lakers A", "Lakers B"])

        // Same revision (persistence still in flight); the loader still returns the stale source.
        await rig.sleepGate.close()
        let task = rig.start("lakers", enabled: [sourceA], sources: sources)
        await rig.sleepGate.untilEntered(2)
        #expect(names(rig.store.results) == ["Lakers A"])
        await rig.sleepGate.open()
        await task.value
        #expect(names(rig.store.results) == ["Lakers A"])

        // Neither the cache nor a later same-key update brings it back.
        await rig.start("lakers", gamesRevision: 2, enabled: [sourceA], sources: sources).value
        #expect(names(rig.store.results) == ["Lakers A"])

        // Re-enabling is a new key.
        await rig.start("lakers", contentRevision: 2, enabled: [sourceA, sourceB], sources: sources).value
        #expect(names(rig.store.results) == ["Lakers A", "Lakers B"])
    }

    @Test func channelErrorExposesOnlyGenericProblem() async {
        let rig = Rig(channelError: URLError(.badURL, userInfo: [NSLocalizedDescriptionKey: "http://u:secret@host/x"]))
        await rig.settle("lakers", games: [game()], sources: [content(["Lakers HD"])])
        #expect(rig.store.problem == "Couldn't search your channels.")
        #expect(rig.store.results.channels.isEmpty)
        #expect(rig.store.isSearching == false)
    }

    @Test func workerCancellationExposesNoProblem() async {
        let rig = Rig(channelError: CancellationError())
        await rig.settle("lakers", sources: [content(["Lakers HD"])])
        #expect(rig.store.problem == nil)
        #expect(rig.store.isSearching == false)
    }

    /// A main-actor sentinel advances while the injected worker is gated. This shows the store does not block the
    /// main actor on a pending worker; it does not measure production 100k latency.
    @Test func mainActorStaysResponsiveWhileWorkerIsGated() async {
        let rig = Rig()
        await rig.sleepGate.open()
        await rig.channelGate.close()
        let task = rig.start("lakers", sources: [content(["Lakers HD"])])
        await rig.channelGate.untilEntered(1)
        var sentinel = 0
        for _ in 0..<5 { sentinel += 1; await Task.yield() }
        #expect(sentinel == 5)
        #expect(rig.store.isSearching)
        await rig.channelGate.open()
        await task.value
        #expect(names(rig.store.results) == ["Lakers HD"])
    }

    @Test func disablingSourceDuringInFlightScanNeverPublishesItsRows() async {
        let rig = Rig()
        let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
        await rig.sleepGate.open()
        await rig.channelGate.close()
        let first = rig.start("lakers", enabled: [sourceA, sourceB], sources: sources)
        await rig.channelGate.untilEntered(1)
        let second = rig.start("lakers", enabled: [sourceA], sources: sources)
        await rig.channelGate.untilEntered(2)
        #expect(!names(rig.store.results).contains("Lakers B"))
        await rig.channelGate.open()
        await first.value
        await second.value
        #expect(names(rig.store.results) == ["Lakers A"])
        #expect(await rig.channelScans.value == 2)
        #expect(rig.store.isSearching == false)
    }

    @Test func disabledInFlightScanThatIgnoresCancellationIsFenced() async {
        let rig = Rig(swallowCancellation: true)
        let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
        await rig.sleepGate.open()
        await rig.channelGate.close()
        let first = rig.start("lakers", enabled: [sourceA, sourceB], sources: sources)
        await rig.channelGate.untilEntered(1)
        let second = rig.start("lakers", enabled: [sourceA], sources: sources)
        await rig.channelGate.untilEntered(2)
        await rig.channelGate.open()
        await first.value
        #expect(!names(rig.store.results).contains("Lakers B"))
        await second.value
        #expect(names(rig.store.results) == ["Lakers A"])
        #expect(rig.store.isSearching == false)
    }

    @Test func disableWhileDetailPushedFiltersBeforeDebounceOnReturn() async {
        let rig = Rig()
        let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
        await rig.settle("lakers", enabled: [sourceA, sourceB], sources: sources)
        rig.store.cancel()
        await rig.sleepGate.close()
        let back = rig.start("lakers", enabled: [sourceA], sources: sources)
        await rig.sleepGate.untilEntered(2)
        #expect(names(rig.store.results) == ["Lakers A"])
        await rig.sleepGate.open()
        await back.value
        #expect(names(rig.store.results) == ["Lakers A"])
        #expect(await rig.loads.value == 2)
    }

    @Test func sameQueryReopenAfterPushedDetailReusesCachedChannels() async {
        let rig = Rig()
        let sources = [content(["Lakers HD"])]
        await rig.settle("lakers", sources: sources)
        let sleeps = await rig.sleeps.items.count
        let loads = await rig.loads.value
        let scans = await rig.channelScans.value
        rig.store.cancel()
        await rig.start("lakers", sources: sources).value
        #expect(await rig.sleeps.items.count == sleeps)
        #expect(await rig.loads.value == loads)
        #expect(await rig.channelScans.value == scans)
        #expect(names(rig.store.results) == ["Lakers HD"])
        #expect(rig.store.isSearching == false)
    }

    @Test func sameQueryReopenAfterCancelledDebounceCompletes() async {
        let rig = Rig()
        let sources = [content(["Lakers HD"])]
        rig.start("lakers", sources: sources)
        await rig.sleepGate.untilEntered(1)
        rig.store.cancel()
        #expect(rig.store.isSearching == false)
        await rig.sleepGate.open()
        await rig.start("lakers", sources: sources).value
        #expect(names(rig.store.results) == ["Lakers HD"])
        #expect(rig.store.isSearching == false)
    }

    // MARK: 100k typing (Phase 6 Tranche 2 Task 8)

    @Test func typingOverHundredThousandChannelsPublishesAtMostTheCaps() async {
        let rig = Rig()
        let sources = [content((0..<100_000).map { "Arena Sports \($0)" })]
        let recorder = CapRecorder(store: rig.store)
        recorder.arm()
        let queries = ["a", "ar", "are", "aren", "arena", "arena sports 7"]
        for (index, query) in queries.enumerated() {
            await rig.settle(query, sources: sources)
            await Task.yield()
            let results = rig.store.results
            #expect(results.channels.count <= SearchEngine.channelLimit)
            #expect(results.teams.count <= SearchEngine.teamLimit)
            #expect(results.games.count <= SearchEngine.gameLimit)
            #expect(SearchResultsList.restricting(results, to: [sourceA]).channels.count == results.channels.count)
            if index < 5 { #expect(results.hasMoreChannels) }
        }
        #expect(await rig.loads.value == 1)
        #expect(await rig.channelScans.value == 6)
        #expect(recorder.publishes > 0)
        #expect(recorder.violations == 0)
    }

    @Test func rapidTypingOverHundredThousandChannelsScansOnce() async {
        let rig = Rig()
        let sources = [content((0..<100_000).map { "Arena Sports \($0)" })]
        let queries = ["a", "ar", "are", "aren", "arena", "arena sports 7"]
        var last: Task<Void, Never>?
        for query in queries { last = rig.start(query, sources: sources) }
        await rig.sleepGate.untilEntered(6)
        await rig.sleepGate.open()
        await last?.value
        #expect(await rig.channelScans.value == 1)
        #expect(await rig.loads.value == 1)
        #expect(names(rig.store.results).first == "Arena Sports 7")
        #expect(rig.store.results.channels.count <= SearchEngine.channelLimit)
        #expect(rig.store.isSearching == false)
    }
}

/// Re-arming observer of `SearchStore.results`; reads the published value after each change and counts cap breaches.
@MainActor
private final class CapRecorder {
    let store: SearchStore
    private(set) var publishes = 0
    private(set) var violations = 0

    init(store: SearchStore) { self.store = store }

    func arm() {
        withObservationTracking { _ = store.results } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let results = self.store.results
                self.publishes += 1
                if results.channels.count > SearchEngine.channelLimit
                    || results.teams.count > SearchEngine.teamLimit
                    || results.games.count > SearchEngine.gameLimit
                {
                    self.violations += 1
                }
                self.arm()
            }
        }
    }
}

extension Rig {
    fileprivate func scheduleGateEntries(_ count: Int) async {
        while await schedules.value < count { await Task.yield() }
    }
}
