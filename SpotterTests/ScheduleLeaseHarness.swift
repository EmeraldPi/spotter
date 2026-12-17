import ESPNClient
import Foundation
import SpotterModels
@testable import Spotter

/// A real `ScheduleStore` (real fetch/merge) over a gated synthetic loader and a manual clock.
@MainActor
struct ScheduleLeaseHarness {
    let store: ScheduleStore
    let loader: GatedScheduleLoader
    let clock = ManualPlaybackClock()
    let liveGame = PreviewData.liveGame

    static func fixture(_ name: String) -> Data {
        let url = Bundle.main.url(forResource: name, withExtension: "json")!
        return try! Data(contentsOf: url)
    }

    /// header-nba with event 401910007 (Memphis 29 @ Cleveland 5 — the seeded `liveGame`) mutated
    /// to a valid live update with changed scores, in the mutatedHeaderFixture style. The raw
    /// fixture event is pre-game, which the team-ID merge rightly rejects as a scheduled echo of
    /// the live seed; this payload lets a poll tick observably merge (88–82 → 90–84, Q4).
    static func liveUpdatePayload() throws -> Data {
        let parsed = try JSONSerialization.jsonObject(with: fixture("header-nba"))
        var root = (parsed as? [String: Any]) ?? [:]
        var sports = (root["sports"] as? [[String: Any]]) ?? []
        for sportIndex in sports.indices {
            var sport = sports[sportIndex]
            var leagues = (sport["leagues"] as? [[String: Any]]) ?? []
            for leagueIndex in leagues.indices {
                var league = leagues[leagueIndex]
                var events = (league["events"] as? [[String: Any]]) ?? []
                for eventIndex in events.indices where events[eventIndex]["id"] as? String == "401910007" {
                    var event = events[eventIndex]
                    event["status"] = "in"
                    var fullStatus = (event["fullStatus"] as? [String: Any]) ?? [:]
                    var type = (fullStatus["type"] as? [String: Any]) ?? [:]
                    type["state"] = "in"
                    type["completed"] = false
                    type["shortDetail"] = "Q4"
                    type["detail"] = "Q4"
                    fullStatus["type"] = type
                    event["fullStatus"] = fullStatus
                    var competitors = (event["competitors"] as? [[String: Any]]) ?? []
                    for competitorIndex in competitors.indices {
                        let side = competitors[competitorIndex]["homeAway"] as? String
                        if side == "away" { competitors[competitorIndex]["score"] = "90" }
                        if side == "home" { competitors[competitorIndex]["score"] = "84" }
                    }
                    event["competitors"] = competitors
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

    init(payload: Data = ScheduleLeaseHarness.fixture("header-nba")) {
        let loader = GatedScheduleLoader(payload: payload)
        let clock = clock
        self.loader = loader
        store = ScheduleStore(
            previewGames: PreviewData.games, client: ESPNScheduleClient(loader: loader),
            sleep: { try await clock.sleep($0) }, elapsed: { clock.now })
    }

    var liveState: GameState? { store.game(id: liveGame.id)?.status.state }

    /// Waits until an immediate first poll has finished and the loop is parked on its next deadline
    /// (`pendingSleeps == 1`) without a wall-clock delay.
    func waitForParkedPollLoop() async {
        await clock.waitForSleep()
    }
}
