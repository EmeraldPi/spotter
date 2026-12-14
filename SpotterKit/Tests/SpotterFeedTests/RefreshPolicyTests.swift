import Foundation
import Testing
@testable import SpotterFeed

struct RefreshPolicyTests {
    @Test func foregroundRefresh() {
        let n = Date(timeIntervalSince1970: 10_000)
        #expect(RefreshPolicy.shouldRefreshOnForeground(lastFetch: nil, now: n))
        #expect(!RefreshPolicy.shouldRefreshOnForeground(lastFetch: n.addingTimeInterval(-299), now: n))
        #expect(RefreshPolicy.shouldRefreshOnForeground(lastFetch: n.addingTimeInterval(-300), now: n))
    }

    /// Fixed schedule policy: not user-configurable (IPTV refresh ages are a separate setting).
    @Test func fixedScheduleCadenceIsIndependentOfSourceIntervals() {
        let n = Date(timeIntervalSince1970: 10_000)
        #expect(!RefreshPolicy.shouldRefreshOnForeground(lastFetch: n.addingTimeInterval(-299.9), now: n))
        #expect(RefreshPolicy.shouldRefreshOnForeground(lastFetch: n.addingTimeInterval(-300), now: n))
        #expect(RefreshPolicy.pollInterval(liveContentVisible: true) == .seconds(30))
        #expect(RefreshPolicy.pollInterval(liveContentVisible: false) == nil)
    }

    /// T3: monotonic start deadlines — due immediately when never started, not due inside the interval,
    /// due at exactly the interval, and overdue stays due (one poll, no catch-up burst is the caller's rule).
    @Test func pollDueUsesMonotonicStartDeadlines() {
        #expect(RefreshPolicy.isPollDue(lastStartedAt: nil, now: .zero))
        #expect(!RefreshPolicy.isPollDue(lastStartedAt: .seconds(100), now: .seconds(129)))
        #expect(RefreshPolicy.isPollDue(lastStartedAt: .seconds(100), now: .seconds(130)))
        #expect(RefreshPolicy.isPollDue(lastStartedAt: .seconds(100), now: .seconds(500)))
        #expect(RefreshPolicy.pollSleepDuration(lastStartedAt: nil, now: .seconds(9)) == .zero)
        #expect(RefreshPolicy.pollSleepDuration(lastStartedAt: .seconds(100), now: .seconds(112)) == .seconds(18))
        #expect(RefreshPolicy.pollSleepDuration(lastStartedAt: .seconds(100), now: .seconds(130)) == .zero)
        #expect(RefreshPolicy.pollSleepDuration(lastStartedAt: .seconds(100), now: .seconds(500)) == .zero)
    }

    @Test func pollInterval() {
        #expect(RefreshPolicy.pollInterval(liveContentVisible: true) == .seconds(30))
        #expect(RefreshPolicy.pollInterval(liveContentVisible: false) == nil)
    }
}
