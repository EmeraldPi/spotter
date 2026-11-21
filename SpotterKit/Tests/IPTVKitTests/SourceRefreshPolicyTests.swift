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

    // MARK: Custom intervals

    let custom = SourceRefreshIntervals(channelsHours: 2, guideHours: 1)

    @Test func customChannelsBoundary() {
        #expect(!SourceRefreshPolicy.needsChannels(status(channels: 2 * 3600 - 1), now: now, intervals: custom))
        #expect(SourceRefreshPolicy.needsChannels(status(channels: 2 * 3600), now: now, intervals: custom))
    }

    @Test func customGuideBoundary() {
        // Channels older than the guide, so only guide age matters.
        #expect(!SourceRefreshPolicy.needsGuide(status(channels: 5 * 3600, guide: 3600 - 1), now: now, intervals: custom))
        #expect(SourceRefreshPolicy.needsGuide(status(channels: 5 * 3600, guide: 3600), now: now, intervals: custom))
    }

    @Test func customNilDatesNeedRefresh() {
        #expect(SourceRefreshPolicy.needsChannels(.empty, now: now, intervals: custom))
        #expect(SourceRefreshPolicy.needsGuide(.empty, now: now, intervals: custom))
        #expect(SourceRefreshPolicy.needsGuide(status(channels: 60), now: now, intervals: custom))
    }

    @Test func newerChannelsRuleIgnoresLongGuideInterval() {
        let long = SourceRefreshIntervals(channelsHours: 24, guideHours: 24)
        #expect(SourceRefreshPolicy.needsGuide(status(channels: 60, guide: 3600), now: now, intervals: long))
    }

    @Test func futureRefreshDatesAreNotStale() {
        let future = SourceStatus(
            channelsRefreshedAt: now.addingTimeInterval(3600), guideRefreshedAt: now.addingTimeInterval(7200))
        #expect(!SourceRefreshPolicy.needsChannels(future, now: now, intervals: custom))
        #expect(!SourceRefreshPolicy.needsGuide(future, now: now, intervals: custom))
    }

    @Test func defaultPolicyUnchanged() {
        #expect(SourceRefreshPolicy.channelsMaxAge == .seconds(86_400))
        #expect(SourceRefreshPolicy.guideMaxAge == .seconds(14_400))
        #expect(SourceRefreshIntervals().channelsMaxAge == .seconds(86_400))
        #expect(SourceRefreshIntervals().guideMaxAge == .seconds(14_400))
        #expect(SourceRefreshPolicy.needsChannels(status(channels: 86_400), now: now)
            == SourceRefreshPolicy.needsChannels(status(channels: 86_400), now: now, intervals: SourceRefreshIntervals()))
    }
}
