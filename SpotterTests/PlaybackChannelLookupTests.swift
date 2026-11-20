import Matching
import SpotterModels
import Testing
@testable import Spotter

@Suite struct PlaybackChannelLookupTests {
    @Test func filtersHundredThousandChannelsToExactlyTheRequestedIDs() async {
        let channels = (0..<100_000).map { PlaybackAppFixtures.channel("c\($0)") }
        var requested = Set(["c5", "c99999", "c50000"].map { PlaybackAppFixtures.id($0) })
        requested.insert(PlaybackAppFixtures.id("absent"))
        // A same-ID updated URL later in the array wins (last write).
        let updated = PlaybackAppFixtures.channel("c5", url: "https://updated.example.invalid/c5")
        let result = await PlaybackChannelLookup.build(channels: channels + [updated], requestedIDs: requested)
        #expect(Set(result.keys) == Set(["c5", "c99999", "c50000"].map { PlaybackAppFixtures.id($0) }))
        #expect(result[PlaybackAppFixtures.id("c5")]?.streamURL == updated.streamURL)
        #expect(result[PlaybackAppFixtures.id("absent")] == nil)
    }

    @Test func contentOverloadFiltersAcrossSourcesAndReportsOnlyNonemptySourcesAsComplete() async {
        let a = SourceContent(
            sourceID: PlaybackAppFixtures.sourceA, sourceName: "A", order: 0,
            channels: [PlaybackAppFixtures.channel("x"), PlaybackAppFixtures.channel("y")], guideChannelIDs: [],
            programmes: [])
        let empty = SourceContent(
            sourceID: PlaybackAppFixtures.sourceB, sourceName: "B", order: 1, channels: [], guideChannelIDs: [],
            programmes: [])
        let result = await PlaybackChannelLookup.build(
            content: [a, empty], requestedIDs: [PlaybackAppFixtures.id("x")])
        #expect(Set(result.keys) == [PlaybackAppFixtures.id("x")])
        #expect(PlaybackChannelLookup.completeSources(content: [a, empty]) == [PlaybackAppFixtures.sourceA])
        let none = await PlaybackChannelLookup.build(content: [a], requestedIDs: [])
        #expect(none.isEmpty)
    }
}
