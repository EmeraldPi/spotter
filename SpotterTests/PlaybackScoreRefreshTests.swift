import Foundation
import Playback
import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

/// Drives the lease helper from real coordinator/session snapshots and fixture schedule data. This covers the
/// extracted policy and data flow, not SwiftUI lifecycle delivery (that stays on the manual checklist).
@MainActor
@Suite struct PlaybackScoreRefreshTests {
    typealias F = PlaybackAppFixtures

    private let live = PreviewData.liveGame
    private let scheduled = PreviewData.scheduledGame

    private func request(_ key: String, game: Game?) -> PlaybackRequest {
        let channel = F.channel(key)
        let queue = PlaybackQueue(candidates: [PlaybackCandidate(channel: channel, sourceName: "Source")], selected: channel.id)!
        return PlaybackRequest(game: game, kind: .name, queue: queue)
    }

    private func rescored(_ game: Game, away: String?, home: String?) -> Game {
        func with(_ c: Competitor, _ score: String?) -> Competitor {
            Competitor(
                key: c.key, displayName: c.displayName, shortName: c.shortName, abbreviation: c.abbreviation,
                location: c.location, colorHex: c.colorHex, alternateColorHex: c.alternateColorHex,
                logoURL: c.logoURL, logoDarkURL: c.logoDarkURL, score: score, isHome: c.isHome)
        }
        return Game(
            id: game.id, league: game.league, startDate: game.startDate, name: game.name, shortName: game.shortName,
            status: game.status, away: with(game.away, away), home: with(game.home, home), broadcasts: game.broadcasts)
    }

    private final class Leases {
        var events: [Bool] = []
    }

    private func demand(_ leases: Leases) -> PlaybackScoreDemand {
        PlaybackScoreDemand(owner: UUID()) { visible, _ in leases.events.append(visible) }
    }

    @Test func visibleLiveTileLeasesOnlyOnTheMultiviewTab() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(request("m1", game: live))
        await settle()
        let leases = Leases()
        let helper = demand(leases)
        helper.update(env.coordinator.scoreContext)
        #expect(leases.events == [true])
        env.context(.games)
        helper.update(env.coordinator.scoreContext)
        #expect(leases.events == [true, false])
    }

    @Test func singlePlayerTakesPrecedenceAndBackgroundReleases() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(request("m1", game: scheduled))
        await env.coordinator.play(request("s1", game: live))
        await settle()
        let leases = Leases()
        let helper = demand(leases)
        helper.update(env.coordinator.scoreContext)
        #expect(leases.events == [true])  // the live single, not the non-live tile
        env.context(.multiview, .inactive)
        helper.update(env.coordinator.scoreContext)
        #expect(leases.events == [true])  // `.inactive` alone keeps the lease
        env.context(.multiview, .background)
        helper.update(env.coordinator.scoreContext)
        #expect(leases.events == [true, false])
    }

    @Test func scoreUpdatesReachTilesRetainAgedOutGamesAndNeverLoadEngines() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(request("m1", game: live))
        await settle()
        let loads = env.hub.engines.map(\.loadCount)
        let tile = env.coordinator.multiview.tiles[0]

        // Changed score data flows ScheduleStore → coordinator → tile metadata.
        let h = ScheduleLeaseHarness()
        let updated = rescored(live, away: "101", home: "99")
        #expect(updated != tile.game)
        env.coordinator.updateGames([updated] + h.store.games.filter { $0.id != live.id })
        #expect(tile.game == updated)
        #expect(MultiviewScoreOverlay.text(game: tile.game).contains("101"))

        // The game ages out of the schedule: the tile keeps its last-known game and label.
        let label = MultiviewScoreOverlay.text(game: tile.game)
        env.coordinator.updateGames([])
        #expect(tile.game == updated)
        #expect(MultiviewScoreOverlay.text(game: tile.game) == label)

        await settle()
        #expect(env.hub.engines.map(\.loadCount) == loads)  // metadata changes never touch engines
    }

    @Test func singleGameIsRefreshedFromTheScheduleButKeepsItsCopyWhenAgedOut() {
        let context = PlaybackScoreContext(
            singleGame: live, multiviewGames: [], rendersSingle: true, rendersMultiview: false, isForeground: true)
        #expect(context.refreshed(using: { _ in scheduled }).singleGame == scheduled)
        #expect(context.refreshed(using: { _ in nil }).singleGame == live)
    }
}
