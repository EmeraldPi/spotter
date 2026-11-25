import Foundation
import Testing
@testable import SpotterTV

/// The spike accepts ONE credential-free loopback fixture and nothing else (review A1). Offline: no network.
@Suite struct TVSurfaceSpikeArgumentTests {
    private let fixture = "http://127.0.0.1:8765/live.m3u8"

    @Test func parsesURL() {
        let value = TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike", fixture])
        #expect(value?.url == URL(string: fixture))
    }

    @Test func rejectsNonHTTPURLsAndMissingURL() {
        #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike", "file:///tmp/x"]) == nil)
        #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike"]) == nil)
        #expect(TVSurfaceSpikeArgument.parse([]) == nil)
    }

    @Test func rejectsEverythingButTheExactLoopbackFixture() {
        let rejected = [
            "http://user:secret@127.0.0.1:8765/live.m3u8",
            "http://127.0.0.1:8765/live.m3u8?token=abc",
            "http://127.0.0.1:8765/live.m3u8#frag",
            "http://127.0.0.1:9999/live.m3u8",
            "http://127.0.0.1:8765/other.m3u8",
            "http://127.0.0.1/live.m3u8",
            "https://127.0.0.1:8765/live.m3u8",
            "http://localhost:8765/live.m3u8",
            "http://example.com:8765/live.m3u8",
            "http://10.0.0.5:8765/live.m3u8",
        ]
        for text in rejected {
            #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike", text]) == nil, "\(text)")
            #expect(TVSurfaceSpikeArgument.isFixture(text) == false, "\(text)")
        }
        #expect(TVSurfaceSpikeArgument.isFixture(fixture))
    }

    @Test func aRejectedValueIsStillARequestSoStartupStaysInert() {
        #expect(TVSurfaceSpikeArgument.isRequested(["-SpotterSurfaceSpike", "http://example.com/x"]))
        #expect(TVSurfaceSpikeArgument.isRequested(["-SpotterSurfaceSpike"]))
        #expect(TVSurfaceSpikeArgument.isRequested([]) == false)
        // An orphan tile-count flag (no URL flag) is still a spike request and parses to nothing: never live startup (review A4).
        #expect(TVSurfaceSpikeArgument.isRequested(["-SpotterSurfaceSpikeTiles", "4"]))
        #expect(TVSurfaceSpikeArgument.isRequested(["-SpotterSurfaceSpikeTiles"]))
        #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpikeTiles", "4"]) == nil)
    }

    @Test func parsesFourTiles() {
        let four = TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike", fixture, "-SpotterSurfaceSpikeTiles", "4"])
        #expect(four?.tiles == 4)
        #expect(four?.url == URL(string: fixture))
        #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpikeTiles", "4", "-SpotterSurfaceSpike", fixture])?.tiles == 4)
        #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike", fixture])?.tiles == 1)
        #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike", fixture, "-SpotterSurfaceSpikeTiles"]) == nil)
    }

    @Test(arguments: ["0", "1", "2", "3", "5", "four"])
    func rejectsOtherTileCounts(_ count: String) {
        #expect(TVSurfaceSpikeArgument.parse(["-SpotterSurfaceSpike", fixture, "-SpotterSurfaceSpikeTiles", count]) == nil)
        #expect(TVSurfaceSpikeArgument.isRequested(["-SpotterSurfaceSpike", fixture, "-SpotterSurfaceSpikeTiles", count]))
    }

    @Test func needsNoDemoContentFlag() {
        let args = ["-SpotterSurfaceSpike", fixture]
        #expect(args.contains("-SpotterDemoContent") == false)
        #expect(TVSurfaceSpikeArgument.parse(args) != nil)
    }
}
