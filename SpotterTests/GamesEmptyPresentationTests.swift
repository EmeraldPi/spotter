import ESPNClient
import Foundation
import SpotterFeed
import SpotterModels
import SpotterNetworking
import Storage
import Testing
@testable import Spotter

struct GamesEmptyPresentationTests {
    @Test func neverFetchedAndFailingIsUnavailableNotEmpty() {
        let result = GamesEmptyPresentation.resolve(
            hasFetched: false, isRefreshing: false, problem: "Couldn't reach ESPN.", filter: FeedFilter())
        #expect(result == .unavailable("Couldn't reach ESPN."))
    }

    @Test func neverFetchedWhileRefreshingOrBeforeStartIsLoading() {
        #expect(GamesEmptyPresentation.resolve(hasFetched: false, isRefreshing: true, problem: "x", filter: .init()) == .loading)
        #expect(GamesEmptyPresentation.resolve(hasFetched: false, isRefreshing: false, problem: nil, filter: .init()) == .loading)
    }

    @Test func fetchedWithFiltersIsFiltered() {
        #expect(GamesEmptyPresentation.resolve(hasFetched: true, isRefreshing: false, problem: nil, filter: FeedFilter(liveOnly: true)) == .filtered)
        #expect(GamesEmptyPresentation.resolve(hasFetched: true, isRefreshing: false, problem: nil, filter: FeedFilter(sport: .soccer)) == .filtered)
    }

    @Test func fetchedWithPartialProblemIsPlainEmpty() {
        #expect(GamesEmptyPresentation.resolve(
            hasFetched: true, isRefreshing: false, problem: "Some leagues couldn't load.", filter: .init()) == .empty)
    }

    @Test func hidesInlineProblemFootnote() {
        #expect(GamesEmptyPresentation.loading.hidesInlineProblemFootnote)
        #expect(GamesEmptyPresentation.unavailable("x").hidesInlineProblemFootnote)
        #expect(!GamesEmptyPresentation.filtered.hidesInlineProblemFootnote)
        #expect(!GamesEmptyPresentation.empty.hidesInlineProblemFootnote)
        let retrying = GamesEmptyPresentation.resolve(
            hasFetched: false, isRefreshing: true, problem: "Couldn't reach ESPN.", filter: .init())
        #expect(retrying == .loading)
        #expect(retrying.hidesInlineProblemFootnote)
    }

    @MainActor
    @Test func offlineFirstLaunchResolvesToUnavailable() async {
        let store = ScheduleStore(
            client: ESPNScheduleClient(loader: OfflineScheduleLoader(), sleep: { _ in }),
            cache: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "p6t1-\(UUID()).json")),
            sleep: { _ in })
        await store.start()
        let result = GamesEmptyPresentation.resolve(
            hasFetched: store.lastFullFetch != nil, isRefreshing: store.isRefreshing,
            problem: store.refreshProblem, filter: FeedFilter())
        #expect(result == .unavailable("Couldn't reach ESPN."))
    }
}
