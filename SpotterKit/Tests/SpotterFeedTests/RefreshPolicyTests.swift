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

    @Test func pollInterval() {
        #expect(RefreshPolicy.pollInterval(liveContentVisible: true) == .seconds(30))
        #expect(RefreshPolicy.pollInterval(liveContentVisible: false) == nil)
    }
}
