import Foundation
import Testing
@testable import Playback

struct PlaybackTrackLabelTests {
    private let en = Locale(identifier: "en_US")

    private func track(
        _ id: Int = 1, lang: String? = nil, codec: String? = nil, channels: Int = 0, forced: Bool = false,
        sdh: Bool = false
    ) -> PlaybackTrack {
        PlaybackTrack(
            id: id, language: lang, codec: codec, channels: channels, isDefault: false, isForced: forced,
            isHearingImpaired: sdh, isNativelyRendered: false)
    }

    @Test func taggedAudioReadsLanguageChannelsCodec() {
        let text = PlaybackTrackLabel.text(for: track(lang: "eng", codec: "eac3", channels: 6), kind: .audio, position: 1, locale: en)
        #expect(text == "English · 5.1 · eac3")
    }

    @Test func untaggedAudioFallsBackToChannelsAndCodec() {
        let text = PlaybackTrackLabel.text(for: track(codec: "ac3", channels: 2), kind: .audio, position: 2, locale: en)
        #expect(text == "Stereo · ac3")
        #expect(PlaybackTrackLabel.text(for: track(channels: 1), kind: .audio, position: 1, locale: en) == "Mono")
        #expect(PlaybackTrackLabel.text(for: track(channels: 8), kind: .audio, position: 1, locale: en) == "7.1")
        #expect(PlaybackTrackLabel.text(for: track(channels: 3), kind: .audio, position: 1, locale: en) == "3 channels")
    }

    @Test func untaggedSubtitleIsTrackNumberAndCodec() {
        let text = PlaybackTrackLabel.text(for: track(codec: "subrip"), kind: .subtitle, position: 3, locale: en)
        #expect(text == "Track 3 · subrip")
        #expect(PlaybackTrackLabel.text(for: track(), kind: .subtitle, position: 3, locale: en) == "Track 3")
        #expect(PlaybackTrackLabel.text(for: track(), kind: .audio, position: 4, locale: en) == "Track 4")
    }

    @Test func taggedSubtitleOmitsCodec() {
        let text = PlaybackTrackLabel.text(for: track(lang: "fra", codec: "subrip"), kind: .subtitle, position: 1, locale: en)
        #expect(text == "French")
    }

    @Test func flagsAppendForcedAndSDH() {
        let text = PlaybackTrackLabel.text(
            for: track(lang: "en", forced: true, sdh: true), kind: .subtitle, position: 1, locale: en)
        #expect(text == "English · Forced · SDH")
    }

    @Test func unusableCodecIsOmitted() {
        let text = PlaybackTrackLabel.text(for: track(lang: "eng", codec: nil, channels: 2), kind: .audio, position: 1, locale: en)
        #expect(text == "English · Stereo")
    }

    @Test func threeAndTwoLetterCodesAgree() {
        let a = PlaybackTrackLabel.text(for: track(lang: "eng", channels: 2), kind: .audio, position: 1, locale: en)
        let b = PlaybackTrackLabel.text(for: track(lang: "en", channels: 2), kind: .audio, position: 1, locale: en)
        #expect(a == b)
    }

    @Test func hostileSanitizedTrackLabelsAsUntagged() {
        let hostile = PlaybackTrack.sanitized(
            id: 1, rawLanguage: "https://evil.example/x?token=abc", rawCodec: "Bearer abc@def", channels: 0,
            isDefault: false, isForced: false, isHearingImpaired: false, isNativelyRendered: false)
        #expect(PlaybackTrackLabel.text(for: hostile, kind: .subtitle, position: 1, locale: en) == "Track 1")
        #expect(PlaybackTrackLabel.text(for: hostile, kind: .audio, position: 1, locale: en) == "Track 1")
    }
}
