import Testing
@testable import IPTVKit

@Suite struct ProgressThrottleTests {
    @Test func firstEmitsThenSuppressesThenAllows() {
        var throttle = ProgressThrottle()
        let start = ContinuousClock.now
        let first = throttle.shouldEmit(at: start)
        let early = throttle.shouldEmit(at: start + .milliseconds(50))
        let later = throttle.shouldEmit(at: start + .milliseconds(100))
        #expect(first)
        #expect(!early)
        #expect(later)
    }

    @Test func forceAlwaysEmits() {
        var throttle = ProgressThrottle()
        let start = ContinuousClock.now
        let first = throttle.shouldEmit(at: start)
        let forced = throttle.shouldEmit(at: start + .milliseconds(1), force: true)
        let after = throttle.shouldEmit(at: start + .milliseconds(50))
        #expect(first)
        #expect(forced)
        #expect(!after)
    }
}
