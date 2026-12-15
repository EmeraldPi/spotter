import Foundation
import SpotterModels
import Testing
@testable import Spotter

/// The pure lease policy, against a recording fake lease target.
@MainActor
struct PlaybackScoreDemandTests {
    private let owner = UUID()
    private let live = PreviewData.liveGame
    private let scheduled = PreviewData.scheduledGame

    private final class Recorder {
        var calls: [(visible: Bool, owner: UUID)] = []
    }

    private func make(_ recorder: Recorder) -> PlaybackScoreDemand {
        PlaybackScoreDemand(owner: owner) { visible, owner in recorder.calls.append((visible, owner)) }
    }

    private func update(
        _ demand: PlaybackScoreDemand, single: Game? = nil, tiles: [Game] = [], rendersSingle: Bool = false,
        rendersMultiview: Bool = false, foreground: Bool = true
    ) {
        demand.update(
            singleGame: single, multiviewGames: tiles, rendersSingle: rendersSingle,
            rendersMultiview: rendersMultiview, isForeground: foreground)
    }

    @Test func liveSingleLeasesAndNonLiveSingleDoesNot() {
        let r = Recorder()
        let demand = make(r)
        update(demand, single: scheduled, rendersSingle: true)
        #expect(r.calls.isEmpty)
        update(demand, single: live, rendersSingle: true)
        #expect(r.calls.count == 1 && r.calls[0].visible && r.calls[0].owner == owner)
        update(demand, single: nil, rendersSingle: true)  // a player with no game
        #expect(r.calls.count == 2 && !r.calls[1].visible)
    }

    @Test func visibleLiveTilesLeaseButOnlyWhenMultiviewIsRendered() {
        let r = Recorder()
        let demand = make(r)
        update(demand, tiles: [live], rendersMultiview: false)
        #expect(r.calls.isEmpty)
        update(demand, tiles: [scheduled], rendersMultiview: true)
        #expect(r.calls.isEmpty)
        update(demand, tiles: [scheduled, live], rendersMultiview: true)
        #expect(r.calls.map(\.visible) == [true])
    }

    @Test func hiddenAssignmentsAloneNeverCount() {
        // The caller passes only visible tiles; hidden live assignments are simply absent from the snapshot.
        let r = Recorder()
        let demand = make(r)
        update(demand, tiles: [scheduled], rendersMultiview: true)
        #expect(r.calls.isEmpty)
    }

    @Test func singlePresentationTakesPrecedenceOverMultiview() {
        let r = Recorder()
        let demand = make(r)
        update(demand, single: scheduled, tiles: [live], rendersSingle: true, rendersMultiview: true)
        #expect(r.calls.isEmpty)
        update(demand, single: live, tiles: [scheduled], rendersSingle: true, rendersMultiview: true)
        #expect(r.calls.map(\.visible) == [true])
    }

    @Test func tabAndBackgroundReleaseAndInactiveKeepsTheLease() {
        let r = Recorder()
        let demand = make(r)
        update(demand, tiles: [live], rendersMultiview: true)
        update(demand, tiles: [live], rendersMultiview: true)  // `.inactive` is still foreground: unchanged
        #expect(r.calls.map(\.visible) == [true])
        update(demand, tiles: [live], rendersMultiview: false)  // switched to another tab
        #expect(r.calls.map(\.visible) == [true, false])
        update(demand, tiles: [live], rendersMultiview: true)
        update(demand, tiles: [live], rendersMultiview: true, foreground: false)  // backgrounded
        #expect(r.calls.map(\.visible) == [true, false, true, false])
    }

    @Test func duplicateUpdatesNeverRepeatALease() {
        let r = Recorder()
        let demand = make(r)
        for _ in 0..<5 { update(demand, single: live, rendersSingle: true) }
        #expect(r.calls.count == 1)
    }

    @Test func releaseIsIdempotentAndAllowsALaterLease() {
        let r = Recorder()
        let demand = make(r)
        demand.release()
        #expect(r.calls.isEmpty)
        update(demand, single: live, rendersSingle: true)
        demand.release()
        demand.release()
        #expect(r.calls.map(\.visible) == [true, false])
        update(demand, single: live, rendersSingle: true)
        #expect(r.calls.map(\.visible) == [true, false, true])
    }

    @Test func expiredLiveGameNeverLeasesAtTheCutoff() {
        let age = TimeInterval(LiveGameValidity.maximumAge(for: live.league.sport).components.seconds)
        let before = Recorder()
        let early = PlaybackScoreDemand(owner: owner, now: { [live] in live.startDate.addingTimeInterval(age - 1) }) {
            before.calls.append(($0, $1))
        }
        update(early, single: live, rendersSingle: true)
        #expect(before.calls.count == 1 && before.calls[0].visible && before.calls[0].owner == owner)

        let after = Recorder()
        let late = PlaybackScoreDemand(owner: owner, now: { [live] in live.startDate.addingTimeInterval(age) }) {
            after.calls.append(($0, $1))
        }
        update(late, single: live, rendersSingle: true)
        #expect(after.calls.isEmpty)
    }

    // MARK: Two owners on the real store

    @Test func gamePageReleasingAfterThePlayerAppearsCannotStopThePlayersLease() async {
        let h = ScheduleLeaseHarness()
        let player = PlaybackScoreDemand(owner: UUID()) { h.store.setLiveContentVisible($0, owner: $1) }
        h.store.setLiveContentVisible(true, owner: owner)  // the game page's own lease
        player.update(singleGame: h.liveGame, multiviewGames: [], rendersSingle: true, rendersMultiview: false, isForeground: true)
        h.store.setLiveContentVisible(false, owner: owner)  // the page disappears under the player
        await h.waitForParkedPollLoop()  // immediate first poll completes, then the loop parks
        #expect(h.clock.pendingSleeps == 1)
        await h.clock.advance(by: 30)
        await settle(400)
        #expect(await h.loader.entered > 0)
        player.release()
        await settle()
        #expect(h.clock.pendingSleeps == 0)
    }
}
