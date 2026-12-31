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

    @Test func aLongerWindowLastsOnlyForItsOwnInteraction() async {
        let (visibility, clock) = make()
        visibility.interact(for: .seconds(30))
        await clock.advance(by: 29)
        #expect(visibility.isVisible)
        visibility.interact()
        await clock.advance(by: 4)
        #expect(!visibility.isVisible)
    }

    @Test func reappearsAfterHiding() async {
        let (visibility, clock) = make()
        visibility.interact()
        await clock.advance(by: 4)
        #expect(!visibility.isVisible)
        visibility.interact()
        #expect(visibility.isVisible)
    }

    @Test func firstTapWhileHiddenOnlyReveals() {
        let (visibility, _) = make()
        var ran = 0
        #expect(!visibility.revealOrPerform { ran += 1 })
        #expect(ran == 0)
        #expect(visibility.isVisible)
    }

    @Test func tapWhileVisibleActsAndRestartsWindow() async {
        let (visibility, clock) = make()
        visibility.interact()
        await clock.advance(by: 3)
        var ran = 0
        #expect(visibility.revealOrPerform { ran += 1 })
        #expect(ran == 1)
        await clock.advance(by: 3)
        #expect(visibility.isVisible)
        await clock.advance(by: 1)
        #expect(!visibility.isVisible)
    }

    @Test func afterFadeTheNextTapRevealsWithoutActing() async {
        let (visibility, clock) = make()
        visibility.interact()
        await clock.advance(by: 4)
        var ran = 0
        visibility.revealOrPerform { ran += 1 }
        #expect(ran == 0)
        #expect(visibility.isVisible)
        visibility.revealOrPerform { ran += 1 }
        #expect(ran == 1)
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

@MainActor
struct ChromeToggleTests {
    private func make() -> (AutoHidingVisibility, ManualPlaybackClock) {
        let clock = ManualPlaybackClock()
        return (AutoHidingVisibility(delay: .seconds(4), timing: clock.timing), clock)
    }

    @Test func toggleHidesWhenVisibleAndShowsWhenHidden() async {
        let (v, clock) = make()
        v.toggle()
        #expect(v.isVisible)
        v.toggle()
        #expect(!v.isVisible)
        #expect(clock.pendingSleeps == 0)
        v.toggle()
        #expect(v.isVisible)
        await clock.advance(by: 4)
        #expect(!v.isVisible)
    }

    @Test func hideNowIsImmediateAndCancelsTimer() async {
        let (v, clock) = make()
        v.interact()
        v.hideNow()
        #expect(!v.isVisible)
        #expect(clock.pendingSleeps == 0)
        v.hideNow()
        #expect(!v.isVisible)
        v.interact()
        #expect(v.isVisible)
    }

    @Test func staleTimerCannotHideAfterReshow() async {
        let (v, clock) = make()
        v.interact()
        await clock.advance(by: 3)
        v.hideNow()
        v.interact()
        await clock.advance(by: 3)
        #expect(v.isVisible)
        await clock.advance(by: 1)
        #expect(!v.isVisible)
    }

    @Test func tabBarFollowsChrome() async {
        let (v, clock) = make()
        func bar() -> Bool {
            MultiviewChromePolicy.showsTabBar(hasTiles: true, chromeVisible: v.isVisible, voiceOverEnabled: false)
        }
        #expect(!bar())
        v.interact()
        #expect(bar())
        await clock.advance(by: 4)
        #expect(!bar())
        v.interact()
        v.hideNow()
        #expect(!bar())
        v.interact()
        #expect(bar())
    }

    @Test func tabBarNeverHiddenWithoutTilesOrUnderVoiceOver() {
        #expect(MultiviewChromePolicy.showsTabBar(hasTiles: false, chromeVisible: false, voiceOverEnabled: false))
        #expect(MultiviewChromePolicy.showsTabBar(hasTiles: true, chromeVisible: false, voiceOverEnabled: true))
    }

    @Test func audibleBorderNeedsTwoOrMoreTiles() {
        #expect(!MultiviewChromePolicy.showsAudibleBorder(tileCount: 1, isAudible: true))
        #expect(MultiviewChromePolicy.showsAudibleBorder(tileCount: 2, isAudible: true))
        #expect(MultiviewChromePolicy.showsAudibleBorder(tileCount: 4, isAudible: true))
        #expect(!MultiviewChromePolicy.showsAudibleBorder(tileCount: 3, isAudible: false))
    }

    @Test func performsWhileHiddenRunsActionOnFirstActivation() {
        let (visibility, _) = make()
        var ran = 0
        let result = visibility.revealOrPerform(performsWhileHidden: true) { ran += 1 }
        #expect(result)
        #expect(ran == 1)
        #expect(visibility.isVisible)
    }

    @Test func defaultRevealOrPerformStillRevealsFirst() {
        let (visibility, _) = make()
        var ran = 0
        #expect(!visibility.revealOrPerform { ran += 1 })
        #expect(ran == 0)
        #expect(visibility.revealOrPerform { ran += 1 })
        #expect(ran == 1)
    }
}
