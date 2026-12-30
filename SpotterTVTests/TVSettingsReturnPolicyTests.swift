import Testing
@testable import SpotterTV

@Suite struct TVSettingsReturnPolicyTests {
    private let start = ContinuousClock.now

    @Test func shortTripKeepsTheOpenScreen() {
        var policy = TVSettingsReturnPolicy()
        policy.settingsOpenChanged(true, now: start)
        policy.settingsOpenChanged(false, now: start)
        policy.settingsOpenChanged(true, now: start + .seconds(119))
        #expect(policy.resetCount == 0)
    }

    @Test func twoMinutesAwayResetsOnce() {
        var policy = TVSettingsReturnPolicy()
        policy.settingsOpenChanged(false, now: start)
        #expect(policy.resetCount == 0, "nothing resets while away")
        policy.settingsOpenChanged(true, now: start + .seconds(120))
        #expect(policy.resetCount == 1)
        policy.settingsOpenChanged(true, now: start + .seconds(500))
        #expect(policy.resetCount == 1)
    }

    @Test func timeSpentInSettingsNeverCounts() {
        var policy = TVSettingsReturnPolicy()
        policy.settingsOpenChanged(true, now: start)
        policy.settingsOpenChanged(false, now: start + .seconds(3600))
        policy.settingsOpenChanged(true, now: start + .seconds(3630))
        #expect(policy.resetCount == 0)
    }

    @Test func repeatedAwayReportsKeepTheFirstDeparture() {
        var policy = TVSettingsReturnPolicy()
        policy.settingsOpenChanged(false, now: start)
        policy.settingsOpenChanged(false, now: start + .seconds(100))
        policy.settingsOpenChanged(true, now: start + .seconds(130))
        #expect(policy.resetCount == 1)
    }
}
