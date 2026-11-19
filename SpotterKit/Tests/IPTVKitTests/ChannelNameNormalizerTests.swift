import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct ChannelNameNormalizerTests {
    @Test(arguments: [
        ("US: ESPN HD", "espn"),
        ("UK | Sky Sports Main Event FHD", "sky sports main event"),
        ("ESPN2 (Backup)", "espn2"),
        ("TSN 1 4K", "tsn 1"),
        ("Fox Sports 1", "fox sports 1"),
        ("WWE Raw", "wwe raw"),
        ("CA - Sportsnet [HD]", "sportsnet"),
        ("CBS - Sports", "cbs sports"),
        ("ESPN: College Extra", "espn college extra"),
        ("Canal+ Sport é", "canal sport e"),
    ])
    func normalizes(input: String, expected: String) {
        #expect(ChannelNameNormalizer.normalize(input) == expected)
    }

    @Test(arguments: [
        ("ESPN FHD", StreamQuality.fhd),
        ("TSN 1 4K", .uhd),
        ("Show UHD", .uhd),
        ("Movie 2160p", .uhd),
        ("ESPN 1080p", .fhd),
        ("ESPN HD", .hd),
        ("ESPN 720", .hd),
        ("CBS SD", .sd),
        ("CBS", .unknown),
    ])
    func quality(input: String, expected: StreamQuality) {
        #expect(ChannelNameNormalizer.quality(of: input) == expected)
    }

    @Test func backupDetection() {
        #expect(ChannelNameNormalizer.isBackup("ESPN (Backup)"))
        #expect(ChannelNameNormalizer.isBackup("ESPN ALT"))
        #expect(!ChannelNameNormalizer.isBackup("ESPN"))
        #expect(!ChannelNameNormalizer.isBackup("Altitude Sports"))
    }

    @Test func vodRule() throws {
        func vod(_ s: String) -> Bool { VODFilter.isVOD(url: URL(string: s)!, group: nil) }
        #expect(vod("http://h.example.com:8080/movie/u/p/1.mp4"))
        #expect(!vod("http://h.example.com:8080/live/movie/pass/1.ts"))
        #expect(vod("http://h.example.com/series/u/p/2.mkv"))
        #expect(vod("http://h.example.com/Series/u/p/2"))
        #expect(!vod("http://h.example.com/live/u/p/2.ts"))
    }

    @Test func sectionHeaders() {
        #expect(SectionHeaderFilter.isSectionHeader("##### SPORTS #####"))
        #expect(SectionHeaderFilter.isSectionHeader("-----"))
        #expect(SectionHeaderFilter.isSectionHeader("  # NFL #  "))
        #expect(!SectionHeaderFilter.isSectionHeader("ESPN"))
        #expect(!SectionHeaderFilter.isSectionHeader("#1 Sports"))
    }
}
