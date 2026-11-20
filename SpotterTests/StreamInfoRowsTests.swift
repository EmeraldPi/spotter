import Foundation
import Playback
import SpotterModels
import Testing
@testable import Spotter

@MainActor
@Suite struct StreamInfoRowsTests {
    private func candidate(quality: StreamQuality) -> PlaybackCandidate {
        let source = PlaybackAppFixtures.sourceA
        let channel = Channel(
            id: ChannelID(sourceID: source, key: "k"), sourceID: source, name: "ESPN HD", normalizedName: "espn",
            quality: quality,
            streamURL: URL(string: "https://user:s3cretpass@host.example.invalid/live/token9999/1.ts?password=s3cretpass")!)
        return PlaybackCandidate(channel: channel, sourceName: "My IPTV")
    }

    @Test func exactlyChannelSourceQualityInOrder() {
        let rows = StreamInfoRows.values(for: candidate(quality: .fhd))
        #expect(rows.map(\.label) == ["Channel", "Source", "Quality"])
        #expect(rows.map(\.value) == ["ESPN HD", "My IPTV", "FHD"])
    }

    @Test func noURLHeaderOrCredentialAppearsInAnyValue() {
        let rows = StreamInfoRows.values(for: candidate(quality: .unknown))
        for row in rows {
            for forbidden in ["s3cretpass", "token9999", "https", "example.invalid", "password", "user"] {
                #expect(!row.value.localizedStandardContains(forbidden) && !row.label.localizedStandardContains(forbidden))
            }
        }
        #expect(rows.last?.value == "Unknown")
    }

    @Test func qualityLabels() {
        #expect(StreamInfoRows.values(for: candidate(quality: .uhd)).last?.value == "4K")
        #expect(StreamInfoRows.values(for: candidate(quality: .hd)).last?.value == "HD")
        #expect(StreamInfoRows.values(for: candidate(quality: .sd)).last?.value == "SD")
    }
}
