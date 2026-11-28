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

    // MARK: Media rows (Task 6)

    private let enUS = Locale(identifier: "en_US")

    private func facts(
        codec: String? = "h264", width: Int? = 1920, height: Int? = 1080, par: Double = 1,
        presented: PlaybackVideoFormat? = .sdr, source: PlaybackVideoFormat? = .sdr, label: String? = "libavcodec AC3 → CoreAudio",
        delivery: PlaybackAudioDelivery = .decoded
    ) -> PlaybackMediaFacts {
        PlaybackMediaFacts(
            videoCodec: codec, codedWidth: width, codedHeight: height, pixelAspectRatio: par, presentedFormat: presented,
            sourceFormat: source, audioDecoderLabel: label, audioDelivery: delivery, route: .loopback)
    }

    private func rows(_ facts: PlaybackMediaFacts, locale: Locale? = nil) -> [String: String] {
        let list = StreamInfoRows.values(for: candidate(quality: .fhd), facts: facts, locale: locale ?? enUS)
        return Dictionary(uniqueKeysWithValues: list.map { ($0.label, $0.value) })
    }

    @Test func mediaRowsUseOnlyEngineFacts() {
        let list = StreamInfoRows.values(for: candidate(quality: .fhd), facts: facts(), locale: enUS)
        #expect(list.map(\.label) == ["Channel", "Source", "Quality", "Video", "Format", "Audio"])
        #expect(list.map(\.value) == ["ESPN HD", "My IPTV", "FHD", "h264 · 1920 × 1080", "SDR", "libavcodec AC3 → CoreAudio"])
    }

    @Test func unknownFactsReadUnknown() {
        let r = rows(.unknown)
        #expect(r["Video"] == "Unknown")
        #expect(r["Format"] == "Unknown")
        #expect(r["Audio"] == "Unknown")
    }

    @Test func formatShowsPresentedFromSource() {
        #expect(rows(facts(presented: .hdr10, source: .dolbyVision))["Format"] == "HDR10 ← Dolby Vision")
        #expect(rows(facts(presented: .hdr10Plus, source: .hdr10Plus))["Format"] == "HDR10+")
        #expect(rows(facts(presented: .hlg, source: nil))["Format"] == "HLG")
    }

    @Test func partialFormatKnownSourceUnknownPresented() {
        #expect(rows(facts(presented: nil, source: .dolbyVision))["Format"] == "Unknown ← Dolby Vision")
    }

    @Test func partialVideoFacts() {
        #expect(rows(facts(width: nil, height: nil))["Video"] == "h264")
        #expect(rows(facts(codec: nil))["Video"] == "1920 × 1080")
        #expect(rows(facts(codec: nil, width: nil, height: nil))["Video"] == "Unknown")
    }

    @Test func nonSquarePixelsShowRatioPerLocale() {
        #expect(rows(facts(width: 1440, par: 4.0 / 3.0))["Video"] == "h264 · 1440 × 1080 · PAR 1.33")
        #expect(rows(facts(width: 1440, par: 4.0 / 3.0), locale: Locale(identifier: "de_DE"))["Video"]
            == "h264 · 1440 × 1080 · PAR 1,33")
    }

    @Test func droppedAudioReadsVideoOnly() {
        #expect(rows(facts(delivery: .droppedNoPipeline))["Audio"] == "Video only (audio couldn't play)")
    }

    @Test func noAudioInSourceReadsNoAudio() {
        #expect(rows(facts(label: nil, delivery: .noAudioInSource))["Audio"] == "No audio")
    }

    @Test func rejectedDecoderLabelFallsBackToDelivery() {
        #expect(rows(facts(label: nil, delivery: .decoded))["Audio"] == "Decoded")
    }

    @Test func tvRowsUnchanged() {
        let list = StreamInfoRows.values(for: candidate(quality: .fhd))
        #expect(list.map(\.label) == ["Channel", "Source", "Quality"])
    }
}
