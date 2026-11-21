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

        // Fixture ScheduleStore → coordinator → tile metadata.
        let h = ScheduleLeaseHarness()
        env.coordinator.updateGames(h.store.games)
        #expect(tile.game == h.store.game(id: live.id))

        // The game ages out of the schedule: the tile keeps its last-known game and label.
        let label = MultiviewScoreOverlay.text(game: tile.game)
        env.coordinator.updateGames([])
        #expect(tile.game == h.store.game(id: live.id))
        #expect(MultiviewScoreOverlay.text(game: tile.game) == label)
        #expect(!label.contains("0 – 0"))  // retained, never an invented zero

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
