import Foundation
import SpotterModels
import Testing
@testable import Spotter

/// Per-owner live-poll leases on the real `ScheduleStore`, a gated synthetic loader and a manual clock.
@MainActor
struct ScheduleLeaseTests {
    private let a = UUID()
    private let b = UUID()

    private func tick(_ h: ScheduleLeaseHarness, seconds: Int = 30) async {
        await h.clock.advance(by: seconds)
        await settle(400)
    }

    @Test func twoVisibleOwnersShareOnePollingLoop() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        h.store.setLiveContentVisible(true, owner: b)
        await settle()
        #expect(h.clock.pendingSleeps == 1)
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

    @Test func repeatingAnOwnersTrueDoesNotResetTheDeadline() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: b)
        await tick(h, seconds: 20)
        #expect(await h.loader.entered == 0)
        h.store.setLiveContentVisible(true, owner: b)
        h.store.setLiveContentVisible(true, owner: a)
        await tick(h, seconds: 10)
        #expect(await h.loader.entered > 0)
        h.store.setLiveContentVisible(false, owner: a)
        h.store.setLiveContentVisible(false, owner: b)
    }

    @Test func removingTheLastOwnerCancelsPolling() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        await settle()
        h.store.setLiveContentVisible(false, owner: a)
        await settle()
        #expect(h.clock.pendingSleeps == 0)
        await tick(h, seconds: 120)
        #expect(await h.loader.entered == 0)
        h.store.setLiveContentVisible(false, owner: a)  // removing again is harmless
    }

    @Test func aNonOwnerCannotRemoveSomeoneElsesDemand() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        h.store.setLiveContentVisible(false, owner: b)
        await settle()
        #expect(h.clock.pendingSleeps == 1)
        h.store.setLiveContentVisible(false, owner: a)
    }

    @Test func aLateTickDoesNotPublishOverANewerFullRefresh() async {
        let h = ScheduleLeaseHarness()
        h.store.setLiveContentVisible(true, owner: a)
        await h.loader.hold()
        await tick(h)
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
        h.store.setLiveContentVisible(true, owner: a)
        await h.loader.hold()
        await tick(h)
        let before = h.store.games
        h.store.setLiveContentVisible(false, owner: a)  // last owner leaves mid-fetch
        await h.loader.stopHolding()
        await h.loader.releaseHeld()
        await settle(400)
        #expect(h.store.games == before)
    }
}
