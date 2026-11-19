import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct SourceRefreshPolicyTests {
    let now = Date(timeIntervalSince1970: 2_000_000_000)

    func status(channels: TimeInterval? = nil, guide: TimeInterval? = nil) -> SourceStatus {
        SourceStatus(
            channelsRefreshedAt: channels.map { now.addingTimeInterval(-$0) },
            guideRefreshedAt: guide.map { now.addingTimeInterval(-$0) }
        )
    }

    @Test func nilDatesNeedRefresh() {
        #expect(SourceRefreshPolicy.needsChannels(.empty, now: now))
        #expect(SourceRefreshPolicy.needsGuide(.empty, now: now))
    }

    @Test func channelsBoundary() {
        #expect(!SourceRefreshPolicy.needsChannels(status(channels: 23 * 3600), now: now))
        #expect(SourceRefreshPolicy.needsChannels(status(channels: 24 * 3600), now: now))
    }

    @Test func guideBoundary() {
        #expect(!SourceRefreshPolicy.needsGuide(status(channels: 5 * 3600 + 60, guide: 3 * 3600 + 59 * 60), now: now))
        #expect(SourceRefreshPolicy.needsGuide(status(channels: 5 * 3600 + 60, guide: 4 * 3600), now: now))
    }

    @Test func channelsNewerThanGuideNeedGuide() {
        #expect(SourceRefreshPolicy.needsGuide(status(channels: 60, guide: 3600), now: now))
    }
}
