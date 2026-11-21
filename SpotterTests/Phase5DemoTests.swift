import Foundation
import Playback
import SpotterModels
import SpotterSearch
import Storage
import SwiftUI
import Testing
@testable import Spotter

private let demoIDs = Phase5PreviewData.availableSourceIDs(playbackDemoActive: false)
private let catalogID = ChannelID(sourceID: PreviewData.demoSourceA.id, key: "NBA League Pass 3: Grizzlies vs Cavaliers HD")
private let ppvID = ChannelID(sourceID: PreviewData.demoSourceB.id, key: "PPV 3: Memphis Grizzlies @ Cleveland Cavaliers")

/// A store with no real sleeping: the debounce is replaced, everything else is the real search engine.
@MainActor
private func realSearchStore() -> SearchStore { SearchStore(sleep: { _ in }) }

private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func bump() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

@MainActor
struct Phase5DemoTests {
    @Test func demoSearchUsesRealEngineAndInjectedChannels() async {
        let store = realSearchStore()
        let query = Phase5PreviewData.query(for: .search)
        #expect(query == "Cavaliers")
        let content = await Phase5PreviewData.content(for: .search)
        await store.update(
            query: query, games: PreviewData.games, gamesRevision: 1, contentRevision: 1,
            enabledSourceIDs: demoIDs, loadContent: { content })
        #expect(!store.results.teams.isEmpty)
        #expect(!store.results.games.isEmpty)
        let ids = Set(store.results.channels.map(\.id))
        #expect(ids.contains(catalogID))
        #expect(ids.contains(ppvID))
        #expect(!ids.isEmpty)
    }

    @Test func largeContentIsBuiltOffMainAndResultsStayCapped() async {
        var builtOnMain: [Bool] = []
        let flag = CallCounter()
        let large = await Phase5PreviewData.largeContent(perSource: 50_000) { onMain in
            if onMain { flag.bump() }
        }
        builtOnMain.append(flag.value > 0)
        #expect(builtOnMain == [false])
        let total = large.reduce(0) { $0 + $1.channels.count }
        #expect(total >= 100_000)
        // Every channel belongs to an enabled demo source and no URL is real.
        #expect(large.allSatisfy { demoIDs.contains($0.sourceID) })
        #expect(large.allSatisfy { $0.channels.allSatisfy { $0.streamURL.host() == "demo.invalid" } })

        let store = realSearchStore()
        await store.update(
            query: Phase5PreviewData.query(for: .searchLarge), games: PreviewData.games, gamesRevision: 1,
            contentRevision: 1, enabledSourceIDs: demoIDs, loadContent: { large })
        #expect(store.results.channels.count == 50)
        #expect(store.results.hasMoreChannels)
    }

    @Test func largeScenarioContentGoesThroughThePublicFactory() async {
        let content = await Phase5PreviewData.content(for: .searchLarge)
        #expect(content.reduce(0) { $0 + $1.channels.count } >= 100_000)
        #expect(content.allSatisfy { demoIDs.contains($0.sourceID) })
    }

    @Test func plainDemoContentSearchesChannelsWithoutPhase5Flag() async {
        #expect(InitialPhase5Argument.parse(["-SpotterDemoContent"]) == nil)
        // The root's loader falls back to `.search` content: the injected demo channels, not the empty library.
        let scenario = InitialPhase5Argument.parse(["-SpotterDemoContent"]) ?? .search
        let content = await Phase5PreviewData.content(for: scenario)
        let store = realSearchStore()
        await store.update(
            query: "ESPN", games: PreviewData.games, gamesRevision: 1, contentRevision: 0,
            enabledSourceIDs: demoIDs, loadContent: { content })
        #expect(!store.results.channels.isEmpty)
        #expect(store.results.channels.allSatisfy { demoIDs.contains($0.channel.sourceID) })
    }

    @Test func scenarioPreferencesSeedSharedRootStore() {
        let favorites = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .favorites))
        #expect(favorites.preferences.favoriteTeams.count >= 3)

        let hidden = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .hidden))
        #expect(hidden.preferences.hiddenLeagueIDs.count >= 2)
        // At least one hidden ID is absent from the schedule: it must still be listed by raw ID.
        let known = Set(PreviewData.games.map(\.league.id))
        #expect(!hidden.preferences.hiddenLeagueIDs.isSubset(of: known))

        let order = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .order))
        #expect(order.preferences.leagueOrder.count >= 2)

        let light = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .appearanceLight))
        #expect(light.preferences.appearance == .light)
        #expect(light.preferences.appearance.colorScheme == .light)
        let dark = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .appearanceDark))
        #expect(dark.preferences.appearance == .dark)
        #expect(dark.preferences.appearance.colorScheme == .dark)

        // Ordinary scenarios follow the system appearance.
        let ordinary = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .search))
        #expect(ordinary.preferences.appearance == .system)
        #expect(ordinary.preferences.appearance.colorScheme == nil)
    }

    @Test func demoNavigationSeedsQueryAndSettingsPath() {
        let live = PreviewData.liveGame
        #expect(Phase5PreviewData.query(for: .prefill) == "\(live.away.shortName) \(live.home.shortName)")
        #expect(Phase5PreviewData.query(for: .searchEmpty) == "zzzzzz")
        #expect(!Phase5PreviewData.query(for: .searchLarge).isEmpty)
        for scenario in [Phase5DemoScenario.settings, .favorites, .about, .appearanceDark] {
            #expect(Phase5PreviewData.query(for: scenario).isEmpty)
        }

        let navigation = SearchNavigationState()
        navigation.open(Phase5PreviewData.query(for: .prefill))
        #expect(navigation.query == "\(live.away.shortName) \(live.home.shortName)")
        #expect(navigation.path.isEmpty)

        #expect(Phase5PreviewData.settingsPath(for: nil).isEmpty)
        #expect(Phase5PreviewData.settingsPath(for: .settings).isEmpty)
        #expect(Phase5PreviewData.settingsPath(for: .appearanceLight).isEmpty)
        #expect(Phase5PreviewData.settingsPath(for: .search).isEmpty)
        #expect(Phase5PreviewData.settingsPath(for: .favorites) == [.favorites])
        #expect(Phase5PreviewData.settingsPath(for: .hidden) == [.hiddenLeagues])
        #expect(Phase5PreviewData.settingsPath(for: .order) == [.leagueOrder])
        #expect(Phase5PreviewData.settingsPath(for: .about) == [.about])
        #expect(
            Phase5PreviewData.settingsPath(for: .license)
                == [.about, .disclosure(id: "aetherengine"), .license(resource: .aetherEngine)])
    }

    @Test func demoAvailabilityRejectsDisabledSources() async throws {
        let content = await Phase5PreviewData.content(for: .search)
        let channel = try #require(content[0].channels.first)
        let candidate = PlaybackCandidate(channel: channel, sourceName: content[0].sourceName)
        let queue = try #require(PlaybackQueue(candidates: [candidate], selected: channel.id))
        let request = PlaybackRequest(game: nil, kind: .name, queue: queue)

        // Allowed: the preview configuration (`requiresValidation: false`) plus an explicit restriction.
        let allowed = PlaybackCoordinator.preview()
        allowed.restrictSources(to: demoIDs)
        await allowed.play(request)
        await settle()
        #expect(allowed.singlePlayer?.status == .playing)
        if let single = allowed.singlePlayer { allowed.closeSingle(id: single.id) }

        // Disabled source: refused, no player, no load.
        let restricted = PlaybackCoordinator.preview()
        restricted.restrictSources(to: [PreviewData.demoSourceB.id])
        await restricted.play(request)
        await settle()
        #expect(restricted.problem == .sourceUnavailable)
        #expect(restricted.singlePlayer == nil)
    }

    @Test func existingPlaybackDemosRemainAdmitted() async {
        let withPlayback = Phase5PreviewData.availableSourceIDs(playbackDemoActive: true)
        #expect(withPlayback.contains(PlaybackPreviewData.source))
        #expect(demoIDs.isSuperset(of: [PreviewData.demoSourceA.id, PreviewData.demoSourceB.id]))
        #expect(!demoIDs.contains(PlaybackPreviewData.source))
        #expect(withPlayback.count == demoIDs.count + 1)

        let coordinator = PlaybackCoordinator.preview(scenario: .single)
        coordinator.restrictSources(to: withPlayback)
        await coordinator.play(PlaybackPreviewData.request(.single))
        await settle()
        #expect(coordinator.singlePlayer?.status == .playing)
        if let single = coordinator.singlePlayer { coordinator.closeSingle(id: single.id) }
    }

    @Test func demoPreferencesAreIsolated() async throws {
        let realFile = StorageLocation.preferencesFile
        let realBefore = try? Data(contentsOf: realFile)

        let first = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .appearanceLight))
        let second = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .appearanceLight))
        first.setAppearance(.dark)
        await first.waitForSaves()
        #expect(first.preferences.appearance == .dark)
        // Another fixture store neither shares memory nor a file with the first.
        #expect(second.preferences.appearance == .light)
        await second.load()
        #expect(second.preferences.appearance == .light)

        #expect((try? Data(contentsOf: realFile)) == realBefore)
    }

    @Test func demoNeverUsesProductionSourceOrPlayback() async throws {
        let content = await Phase5PreviewData.content(for: .search)
        let sources = PreviewData.demoSourcesStore()
        // Search takes the injected loader; the preview source store is never asked for content.
        let store = realSearchStore()
        await store.update(
            query: "ESPN", games: PreviewData.games, gamesRevision: 1, contentRevision: 0,
            enabledSourceIDs: demoIDs, loadContent: { content })
        let hit = try #require(store.results.channels.first)
        #expect(!sources.hasLoaded)
        #expect(sources.contentRevision == 0)

        // Channel request through the fake engine and no-op runtime: `.invalid` hosts only reach `.playing` if faked.
        let coordinator = PlaybackCoordinator.preview()
        coordinator.restrictSources(to: demoIDs)
        await coordinator.play(SearchPlaybackEntry.request(for: hit))
        await settle()
        #expect(coordinator.singlePlayer?.status == .playing)
        if let single = coordinator.singlePlayer { coordinator.closeSingle(id: single.id) }

        // Settings fixtures build from pure values.
        _ = PreviewData.preferencesStore(Phase5PreviewData.preferences(for: .license))
        #expect(Phase5PreviewData.settingsPath(for: .license).count == 3)
    }
}
