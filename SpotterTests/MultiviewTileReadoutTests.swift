import Testing
@testable import Spotter

@Suite struct MultiviewTileReadoutTests {
    @Test func detailAppendsPlaylistName() {
        #expect(MultiviewTileReadout.detail(scoreText: "88–82", sourceName: "Home Xtream") == "88–82 · Home Xtream")
    }

    @Test func emptyOrBlankPlaylistLeavesNoDanglingSeparator() {
        #expect(MultiviewTileReadout.detail(scoreText: "88–82", sourceName: "") == "88–82")
        #expect(MultiviewTileReadout.detail(scoreText: "88–82", sourceName: "  \n") == "88–82")
    }

    @Test func accessibilityIncludesPlaylistAndStatus() {
        let label = MultiviewTileReadout.accessibilityLabel(
            channelName: "ESPN", scoreText: "88–82", sourceName: "Home Xtream", statusText: "Buffering")
        #expect(label == "ESPN, 88–82, Playlist Home Xtream, Buffering")
    }

    @Test func accessibilityOmitsEmptyPlaylistAndStatus() {
        let label = MultiviewTileReadout.accessibilityLabel(
            channelName: "ESPN", scoreText: "Live channel", sourceName: "", statusText: nil)
        #expect(label == "ESPN, Live channel")
    }
}
