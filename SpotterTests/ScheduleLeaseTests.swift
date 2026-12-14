import ESPNClient
import Foundation
import SpotterModels
import SpotterNetworking
import SwiftUI
import Testing
@testable import Spotter

/// Advances the manual clock 12 s inside the first request of each poll, simulating a 12 s fetch.
private actor SlowOnceLoader: HTTPDataLoading {
    private let clock: ManualPlaybackClock
    private let payload: Data
    private var advancing = false
    private(set) var entered = 0

    init(clock: ManualPlaybackClock, payload: Data) { self.clock = clock; self.payload = payload }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        entered += 1
        if !advancing {
            advancing = true
            await clock.advance(by: 12)
            advancing = false
        }
        return (payload, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    func bytes(for request: URLRequest) async throws -> (HTTPByteStream, HTTPURLResponse) {
        throw URLError(.unsupportedURL)
    }
}

/// Per-owner live-poll leases on the real `ScheduleStore`, a gated synthetic loader and a manual clock.
@MainActor
struct ScheduleLeaseTests {
    private let a = UUID()
    private let b = UUID()

    private func tick(_ h: ScheduleLeaseHarness, seconds: Int = 30) async {
        await h.clock.advance(by: seconds)
        await settle(400)
    }

    /// T3: the first eligible lease polls immediately when due — no 30 s wait before the first tick.
    @Test func firstLeasePollsImmediatelyWithoutWaitingForTheInterval() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        await settle(400)
        #expect(await h.loader.entered > 0)
        h.store.setLiveContentVisible(false, owner: a)
    }

    @Test func twoVisibleOwnersShareOnePollingLoop() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        h.store.setLiveContentVisible(true, owner: b)
        await settle(400)  // immediate first poll completes, then the shared loop parks until its deadline
        await h.waitForParkedPollLoop()  // immediate first poll completes, then the shared loop parks
        h.store.setLiveContentVisible(false, owner: a)
        h.store.setLiveContentVisible(false, owner: b)
    }

    @Test func removingOneOwnerLeavesTheOtherOwnersNextTick() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        h.store.setLiveContentVisible(true, owner: b)
        h.store.setLiveContentVisible(false, owner: a)
        await tick(h)
        #expect(await h.loader.entered > 0)
        #expect(h.liveState != .live)  // the tick really fetched and merged
        h.store.setLiveContentVisible(false, owner: b)
    }

    /// T3: repeats/second owners neither re-poll immediately nor move the first poll's 30 s start deadline.
    @Test func repeatingAnOwnersTrueDoesNotResetTheDeadline() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: b)
        await settle(400)
        let firstPollRequests = await h.loader.entered
        #expect(firstPollRequests > 0)  // immediate first poll
        await tick(h, seconds: 20)
        #expect(await h.loader.entered == firstPollRequests)
        h.store.setLiveContentVisible(true, owner: b)
        h.store.setLiveContentVisible(true, owner: a)
        await settle(200)
        #expect(await h.loader.entered == firstPollRequests)
        await tick(h, seconds: 10)
        #expect(await h.loader.entered > firstPollRequests)
        h.store.setLiveContentVisible(false, owner: a)
        h.store.setLiveContentVisible(false, owner: b)
    }

    /// T3: a lease arriving inside 30 s of a covering attempt waits for that attempt's deadline, not a new poll.
    @Test func leaseWithinThirtySecondsOfCoveringAttemptWaitsForDeadline() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        await settle(400)
        let firstPollRequests = await h.loader.entered
        #expect(firstPollRequests > 0)
        h.store.setLiveContentVisible(false, owner: a)
        await settle(200)
        h.store.setLiveContentVisible(true, owner: a)
        await settle(200)
        #expect(await h.loader.entered == firstPollRequests)  // coalesced with the recent covering attempt
        await tick(h)
        #expect(await h.loader.entered > firstPollRequests)
        h.store.setLiveContentVisible(false, owner: a)
    }

    @Test func removingTheLastOwnerCancelsPolling() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        await settle(400)
        let requests = await h.loader.entered
        #expect(requests > 0)  // the immediate first poll
        h.store.setLiveContentVisible(false, owner: a)
        await settle()
        #expect(h.clock.pendingSleeps == 0)
        await tick(h, seconds: 120)
        #expect(await h.loader.entered == requests)
        h.store.setLiveContentVisible(false, owner: a)  // removing again is harmless
    }

    @Test func aNonOwnerCannotRemoveSomeoneElsesDemand() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        h.store.setLiveContentVisible(false, owner: b)
        await settle(400)  // immediate first poll completes, then the loop parks until its deadline
        await h.waitForParkedPollLoop()  // immediate first poll completes, then the loop parks
        h.store.setLiveContentVisible(false, owner: a)
    }

    @Test func aLateTickDoesNotPublishOverANewerFullRefresh() async {
        let h = ScheduleLeaseHarness()
        await h.loader.hold()
        h.store.setLiveContentVisible(true, owner: a)
        await settle(400)
        #expect(await h.loader.entered > 0)  // the tick's fetch is in flight, held

        await h.loader.setPayload(ScheduleLeaseHarness.fixture("header-soccer-discovery"))
        await h.loader.stopHolding()
        await h.store.refresh()
        let afterRefresh = h.store.games

        await h.loader.releaseHeld()
        await settle(400)
        #expect(h.store.games == afterRefresh)
        h.store.setLiveContentVisible(false, owner: a)
    }

    /// T3: a 12 s fetch means the next poll still starts at the 30 s start deadline, not 42 s and not sooner.
    @Test func twelveSecondFetchNextPollStartsAtThirtySeconds() async {
        let clock = ManualPlaybackClock()
        let loader = SlowOnceLoader(clock: clock, payload: ScheduleLeaseHarness.fixture("header-nba"))
        let store = ScheduleStore(
            previewGames: PreviewData.games, client: ESPNScheduleClient(loader: loader),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        store.setLiveContentVisible(true, owner: a)
        await settle(600)
        let firstPollRequests = await loader.entered
        #expect(firstPollRequests > 0)
        #expect(clock.now == .seconds(12))
        await clock.advance(by: 17)
        await settle(200)
        #expect(await loader.entered == firstPollRequests)
        await clock.advance(by: 1)
        await settle(400)
        #expect(await loader.entered > firstPollRequests)
        store.setLiveContentVisible(false, owner: a)
    }

    /// A recorded-fixture payload with every event live and dated an hour ago, so poll targets stay
    /// two leagues (NBA + EPL) across repeated polls regardless of the wall clock.
    private func liveNowPayload() throws -> Data {
        let parsed = try JSONSerialization.jsonObject(with: ScheduleLeaseHarness.fixture("header-nba"))
        let parsedRoot = parsed as? [String: Any]
        var root = try #require(parsedRoot)
        let formatter = ISO8601DateFormatter()
        let date = formatter.string(from: Date().addingTimeInterval(-3600))
        var sports = (root["sports"] as? [[String: Any]]) ?? []
        for sportIndex in sports.indices {
            var sport = sports[sportIndex]
            var leagues = (sport["leagues"] as? [[String: Any]]) ?? []
            for leagueIndex in leagues.indices {
                var league = leagues[leagueIndex]
                var events = (league["events"] as? [[String: Any]]) ?? []
                for eventIndex in events.indices {
                    var event = events[eventIndex]
                    event["date"] = date
                    event["status"] = "in"
                    var fullStatus = (event["fullStatus"] as? [String: Any]) ?? [:]
                    var type = (fullStatus["type"] as? [String: Any]) ?? [:]
                    type["state"] = "in"
                    type["completed"] = false
                    fullStatus["type"] = type
                    event["fullStatus"] = fullStatus
                    events[eventIndex] = event
                }
                league["events"] = events
                leagues[leagueIndex] = league
            }
            sport["leagues"] = leagues
            sports[sportIndex] = sport
        }
        root["sports"] = sports
        return try JSONSerialization.data(withJSONObject: root)
    }

    private func seededLiveGame(id: String, league: League) -> Game {
        func competitor(_ team: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: team), displayName: team, shortName: team,
                abbreviation: team, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil,
                logoDarkURL: nil, score: "0", isHome: home)
        }
        return Game(
            id: id, league: league, startDate: Date().addingTimeInterval(-3600), name: id, shortName: id,
            status: GameStatus(state: .live, shortDetail: "Q1", detail: "1st Quarter"),
            away: competitor("away", home: false), home: competitor("home", home: true), broadcasts: [])
    }

    /// T3: a fetch longer than the interval neither overlaps nor bursts; the next start is one regular poll.
    @Test func fetchLongerThanIntervalDoesNotOverlapOrBurst() async throws {
        let clock = ManualPlaybackClock()
        let loader = GatedScheduleLoader(payload: try liveNowPayload())
        let nba = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        let epl = League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "EPL", abbreviation: "EPL")
        let store = ScheduleStore(
            previewGames: [seededLiveGame(id: "401910007", league: nba), seededLiveGame(id: "long-b", league: epl)],
            client: ESPNScheduleClient(loader: loader),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
        await loader.hold()
        store.setLiveContentVisible(true, owner: a)
        await settle(400)
        let firstPollRequests = await loader.entered
        #expect(firstPollRequests > 0)
        await clock.advance(by: 120)
        await settle(200)
        #expect(await loader.entered == firstPollRequests)  // still the one held poll
        await loader.stopHolding()
        await loader.releaseHeld()
        await settle(800)
        #expect(await loader.entered == firstPollRequests * 2)  // one follow-up poll at completion, no burst
        await clock.advance(by: 29)
        await settle(200)
        #expect(await loader.entered == firstPollRequests * 2)
        await clock.advance(by: 1)
        await settle(400)
        #expect(await loader.entered > firstPollRequests * 2)
        store.setLiveContentVisible(false, owner: a)
    }

    /// T3: foregrounding inside 300 s does not duplicate a recent poll (and triggers no full refresh).
    @Test func foregroundKickDoesNotDuplicateRecentPoll() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        await settle(400)
        await h.clock.advance(by: 35)
        await settle(400)
        let requests = await h.loader.entered
        #expect(requests > 0)
        await h.store.handleScenePhase(.active)
        await settle(200)
        #expect(await h.loader.entered == requests)
        h.store.setLiveContentVisible(false, owner: a)
    }

    @Test func aTickWithoutANewerFullRefreshDoesPublish() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        let before = h.store.games
        await tick(h)
        #expect(h.store.games != before)
        h.store.setLiveContentVisible(false, owner: a)
    }

    @Test func aCancelledTickDoesNotPublish() async {
        let h = ScheduleLeaseHarness()
        await h.loader.hold()
        h.store.setLiveContentVisible(true, owner: a)
        await settle(400)
        let before = h.store.games
        h.store.setLiveContentVisible(false, owner: a)  // last owner leaves mid-fetch
        await h.loader.stopHolding()
        await h.loader.releaseHeld()
        await settle(400)
        #expect(h.store.games == before)
    }
}
