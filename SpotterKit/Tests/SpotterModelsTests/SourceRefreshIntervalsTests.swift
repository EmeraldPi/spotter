import Foundation
import Testing
@testable import SpotterModels

private func decodeIntervals(_ json: String) throws -> SourceRefreshIntervals {
    try JSONDecoder().decode(SourceRefreshIntervals.self, from: Data(json.utf8))
}

@Test func intervalDefaultsAndConstants() {
    let intervals = SourceRefreshIntervals()
    #expect(intervals.channelsHours == 24)
    #expect(intervals.guideHours == 4)
    #expect(SourceRefreshIntervals.defaultChannelsHours == 24)
    #expect(SourceRefreshIntervals.defaultGuideHours == 4)
    #expect(SourceRefreshIntervals.channelsHoursRange == 1...168)
    #expect(SourceRefreshIntervals.guideHoursRange == 1...24)
    #expect(intervals.channelsMaxAge == .seconds(24 * 3600))
    #expect(intervals.guideMaxAge == .seconds(4 * 3600))
}

@Test(arguments: [0, 169, -1])
func invalidChannelHoursDefaultPreservingGuide(channels: Int) throws {
    #expect(SourceRefreshIntervals(channelsHours: channels, guideHours: 6)
        == SourceRefreshIntervals(channelsHours: 24, guideHours: 6))
    let decoded = try decodeIntervals(#"{"channelsHours":\#(channels),"guideHours":6}"#)
    #expect(decoded.channelsHours == 24)
    #expect(decoded.guideHours == 6)
}

@Test(arguments: [0, 25, -1])
func invalidGuideHoursDefaultPreservingChannels(guide: Int) throws {
    let built = SourceRefreshIntervals(channelsHours: 12, guideHours: guide)
    #expect(built.channelsHours == 12)
    #expect(built.guideHours == 4)
    let decoded = try decodeIntervals(#"{"channelsHours":12,"guideHours":\#(guide)}"#)
    #expect(decoded.channelsHours == 12)
    #expect(decoded.guideHours == 4)
}

@Test func partialAndWrongTypedObjectsDefaultPerField() throws {
    #expect(try decodeIntervals("{}") == SourceRefreshIntervals())
    #expect(try decodeIntervals(#"{"channelsHours":12}"#) == SourceRefreshIntervals(channelsHours: 12, guideHours: 4))
    #expect(try decodeIntervals(#"{"guideHours":6}"#) == SourceRefreshIntervals(channelsHours: 24, guideHours: 6))
    #expect(try decodeIntervals(#"{"channelsHours":"x","guideHours":6}"#) == SourceRefreshIntervals(channelsHours: 24, guideHours: 6))
    #expect(try decodeIntervals(#"{"channelsHours":null,"guideHours":2.5}"#) == SourceRefreshIntervals())
}

@Test func boundaryIntervalsAreValid() {
    let low = SourceRefreshIntervals(channelsHours: 1, guideHours: 1)
    #expect(low.channelsHours == 1 && low.guideHours == 1)
    let high = SourceRefreshIntervals(channelsHours: 168, guideHours: 24)
    #expect(high.channelsHours == 168 && high.guideHours == 24)
    #expect(high.channelsMaxAge == .seconds(168 * 3600))
}
