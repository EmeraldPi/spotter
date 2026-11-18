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

    @Test func pollInterval() {
        #expect(RefreshPolicy.pollInterval(liveContentVisible: true) == .seconds(30))
        #expect(RefreshPolicy.pollInterval(liveContentVisible: false) == nil)
    }
}
