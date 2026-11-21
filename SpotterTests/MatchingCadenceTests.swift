import Testing
@testable import Spotter

struct MatchingCadenceTests {
    /// The rematch cadence is fixed at 5 minutes and independent of the editable IPTV refresh ages.
    @Test func rematchCadenceIsFiveMinutes() {
        #expect(MatchingDriver.rematchInterval == .seconds(300))
    }
}
