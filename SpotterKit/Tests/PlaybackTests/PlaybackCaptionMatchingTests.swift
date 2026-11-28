import Testing
@testable import Playback

struct PlaybackCaptionMatchingTests {
    private func sub(_ id: Int, _ lang: String?, forced: Bool = false) -> PlaybackTrack {
        PlaybackTrack(
            id: id, language: lang, codec: "subrip", channels: 0, isDefault: false, isForced: forced,
            isHearingImpaired: false, isNativelyRendered: false)
    }

    @Test func matchesAcrossCodeLengths() {
        #expect(PlaybackCaptionMatching.subtitleID(for: "en", in: [sub(1, "fra"), sub(2, "eng")]) == 2)
        #expect(PlaybackCaptionMatching.subtitleID(for: "eng", in: [sub(1, "en-US")]) == 1)
    }

    @Test func prefersUnforced() {
        #expect(PlaybackCaptionMatching.subtitleID(for: "en", in: [sub(1, "eng", forced: true), sub(2, "eng")]) == 2)
        #expect(PlaybackCaptionMatching.subtitleID(for: "en", in: [sub(1, "eng", forced: true)]) == 1)
    }

    @Test func nilPicksFirstUnforced() {
        #expect(PlaybackCaptionMatching.subtitleID(for: nil, in: [sub(1, "fra", forced: true), sub(2, "deu"), sub(3, "eng")]) == 2)
    }

    @Test func noMatchSelectsNothing() {
        #expect(PlaybackCaptionMatching.subtitleID(for: "ja", in: [sub(1, "eng")]) == nil)
        #expect(PlaybackCaptionMatching.subtitleID(for: "en", in: []) == nil)
        #expect(PlaybackCaptionMatching.subtitleID(for: nil, in: []) == nil)
    }
}
