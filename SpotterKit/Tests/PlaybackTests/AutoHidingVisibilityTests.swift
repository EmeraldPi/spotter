import Testing
@testable import Playback

@MainActor
struct AutoHidingVisibilityTests {
    private func make() -> (AutoHidingVisibility, ManualPlaybackClock) {
        let clock = ManualPlaybackClock()
        return (AutoHidingVisibility(delay: .seconds(4), timing: clock.timing), clock)
    }

    @Test func startsHiddenAndShowsOnInteraction() {
        let (visibility, _) = make()
        #expect(!visibility.isVisible)
        visibility.interact()
        #expect(visibility.isVisible)
    }

    @Test func hidesAfterQuietWindow() async {
        let (visibility, clock) = make()
        visibility.interact()
        await clock.advance(by: 3)
        #expect(visibility.isVisible)
        await clock.advance(by: 1)
        #expect(!visibility.isVisible)
    }

    @Test func interactionRestartsWindow() async {
        let (visibility, clock) = make()
        visibility.interact()
        await clock.advance(by: 3)
        visibility.interact()
        await clock.advance(by: 3)
        #expect(visibility.isVisible)
        await clock.advance(by: 1)
        #expect(!visibility.isVisible)
        #expect(clock.pendingSleeps == 0)
    }

    @Test func reappearsAfterHiding() async {
        let (visibility, clock) = make()
        visibility.interact()
        await clock.advance(by: 4)
        #expect(!visibility.isVisible)
        visibility.interact()
        #expect(visibility.isVisible)
    }

    @Test func cancelStopsPendingHide() async {
        let (visibility, clock) = make()
        visibility.interact()
        visibility.cancel()
        await clock.advance(by: 10)
        #expect(visibility.isVisible)
        #expect(clock.pendingSleeps == 0)
    }
}
