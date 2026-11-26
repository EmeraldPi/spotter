import SpotterModels
import Testing
@testable import SpotterTV

/// The TV hour stepper clamps to each range and never leaves it.
@Suite struct TVHourStepperTests {
    @Test func staysInsideEachRange() {
        let ch = SourceRefreshIntervals.channelsHoursRange
        let g = SourceRefreshIntervals.guideHoursRange
        #expect(TVHourStepper.stepped(24, by: 1, in: ch) == 25)
        #expect(TVHourStepper.stepped(168, by: 1, in: ch) == 168)
        #expect(TVHourStepper.stepped(1, by: -1, in: ch) == 1)
        #expect(TVHourStepper.stepped(4, by: 1, in: g) == 5)
        #expect(TVHourStepper.stepped(24, by: 1, in: g) == 24)
        #expect(TVHourStepper.stepped(1, by: -1, in: g) == 1)
    }
}
