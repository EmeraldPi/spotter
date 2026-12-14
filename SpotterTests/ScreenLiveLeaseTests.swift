import Foundation
import Testing
@testable import Spotter

/// Each game screen's own lease on the real store: background releases it, foreground restores it only while the
/// screen is still presented, and no screen can drop another's demand.
@MainActor
struct ScreenLiveLeaseTests {
    private func lease(_ h: ScheduleLeaseHarness) -> ScreenLiveLease {
        ScreenLiveLease(owner: UUID()) { h.store.setLiveContentVisible($0, owner: $1) }
    }

    @Test func backgroundReleasesAndForegroundRestoresPerOwner() async {
        let h = ScheduleLeaseHarness()
        let games = lease(h), detail = lease(h), league = lease(h)
        for l in [games, detail, league] { l.update(needsPolling: true, isPresented: true, isForeground: true) }
        await h.waitForParkedPollLoop()  // immediate first poll completes, then the loop parks
        #expect(h.clock.pendingSleeps == 1)

        // `.inactive` alone is still foreground: nothing changes.
        for l in [games, detail, league] { l.update(needsPolling: true, isPresented: true, isForeground: true) }

        games.update(needsPolling: true, isPresented: true, isForeground: false)
        detail.update(needsPolling: true, isPresented: true, isForeground: false)
        await h.waitForParkedPollLoop()
        #expect(h.clock.pendingSleeps == 1)  // the league screen's own lease still holds the loop
        league.update(needsPolling: true, isPresented: true, isForeground: false)
        await settle()
        #expect(h.clock.pendingSleeps == 0)  // all backgrounded: loop stopped

        games.update(needsPolling: true, isPresented: true, isForeground: true)
        await h.waitForParkedPollLoop()
        #expect(h.clock.pendingSleeps == 1)
        await h.clock.advance(by: 30)
        await settle(400)
        #expect(await h.loader.entered > 0)
        for l in [games, detail, league] { l.update(needsPolling: false, isPresented: false, isForeground: true) }
    }

    @Test func foregroundDoesNotRestoreAScreenThatIsNoLongerPresented() async {
        let h = ScheduleLeaseHarness()
        let page = lease(h)
        page.update(needsPolling: true, isPresented: true, isForeground: true)
        page.update(needsPolling: true, isPresented: true, isForeground: false)
        page.update(needsPolling: true, isPresented: false, isForeground: false)  // popped while backgrounded
        page.update(needsPolling: true, isPresented: false, isForeground: true)
        await settle()
        #expect(h.clock.pendingSleeps == 0)
    }

    @Test func nonLiveScreensNeverLeaseAndDuplicatesAreIgnored() async {
        let h = ScheduleLeaseHarness()
        let page = lease(h)
        page.update(needsPolling: false, isPresented: true, isForeground: true)
        await settle()
        #expect(h.clock.pendingSleeps == 0)
        page.update(needsPolling: true, isPresented: true, isForeground: true)
        await h.waitForParkedPollLoop()
        page.update(needsPolling: true, isPresented: true, isForeground: true)
        await h.waitForParkedPollLoop()
        #expect(h.clock.pendingSleeps == 1)
        page.update(needsPolling: false, isPresented: true, isForeground: true)
    }

}
