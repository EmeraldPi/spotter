import Testing
@testable import Playback

struct PlaybackFactSanitizerTests {
    @Test func codecKeepsLibavcodecSpelling() {
        #expect(PlaybackFactSanitizer.codec("h264") == "h264")
        #expect(PlaybackFactSanitizer.codec("HEVC") == "hevc")
        #expect(PlaybackFactSanitizer.codec("pcm_s16le") == "pcm_s16le")
    }

    @Test(arguments: ["", "h264?token=x", "http://a", "a b", String(repeating: "a", count: 17), nil as String?])
    func codecRejectsAnythingElse(raw: String?) {
        #expect(PlaybackFactSanitizer.codec(raw) == nil)
    }

    @Test(arguments: ["Stream-copy (EAC3+JOC Atmos)", "TrueHD → FLAC bridge", "libavcodec AC3 → CoreAudio"])
    func decoderLabelKeepsVocabulary(raw: String) {
        #expect(PlaybackFactSanitizer.decoderLabel(raw) == raw)
    }

    @Test(arguments: [
        "Authorization: Bearer secret", "Bearer abc123", "libavcodec s3cret", "AAC abc123", "token abc", "http://h/x",
        "user@host", "a?b", "k=v", "a%20b", "a/b", "line\nbreak", "  ",
        "libavcodec " + String(repeating: "a", count: 60), "secret",
    ])
    func decoderLabelRejectsAnythingOutsideGrammar(raw: String) {
        #expect(PlaybackFactSanitizer.decoderLabel(raw) == nil)
    }

    @Test func audioFallbackNamesDeliveryOnly() {
        #expect(PlaybackFactSanitizer.audioFallback(.decoded) == "Decoded")
        #expect(PlaybackFactSanitizer.audioFallback(.streamCopy) == "Stream copy")
        #expect(PlaybackFactSanitizer.audioFallback(.bridged) == "Bridged")
        #expect(PlaybackFactSanitizer.audioFallback(.playerManaged) == "Player managed")
        #expect(PlaybackFactSanitizer.audioFallback(.none) == "Unknown")
        #expect(PlaybackFactSanitizer.audioFallback(.droppedNoPipeline) == "Unknown")
    }

    @Test(arguments: ["eng", "en", "pt-BR", "zh-Hant"])
    func languageTagKeepsBCP47(raw: String) {
        #expect(PlaybackFactSanitizer.languageTag(raw) == raw)
    }

    @Test(arguments: ["http://x", "eng\nx", "e@g", "english language", "123", ""])
    func languageTagRejects(raw: String) {
        #expect(PlaybackFactSanitizer.languageTag(raw) == nil)
    }

    @Test func sanitizedTrackDropsHostileFields() {
        let track = PlaybackTrack.sanitized(
            id: 3, rawLanguage: "eng\nhttp://u:p@h", rawCodec: "Authorization: Bearer x", channels: -2,
            isDefault: true, isForced: false, isHearingImpaired: false, isNativelyRendered: false)
        #expect(track.id == 3)
        #expect(track.language == nil)
        #expect(track.codec == nil)
        #expect(track.channels == 0)
        #expect(track.isDefault)
    }

    @Test func mediaFactsNormalizeDimensionsAndAspect() {
        let facts = PlaybackMediaFacts(
            videoCodec: "hevc", codedWidth: 0, codedHeight: 1080, pixelAspectRatio: .nan, presentedFormat: nil,
            sourceFormat: nil, audioDecoderLabel: nil, audioDelivery: .none, route: .none)
        #expect(facts.codedWidth == nil)
        #expect(facts.codedHeight == 1080)
        #expect(facts.pixelAspectRatio == 1)
        let negative = PlaybackMediaFacts(
            videoCodec: nil, codedWidth: 1, codedHeight: 1, pixelAspectRatio: -2, presentedFormat: nil,
            sourceFormat: nil, audioDecoderLabel: nil, audioDelivery: .none, route: .none)
        #expect(negative.pixelAspectRatio == 1)
        #expect(PlaybackMediaFacts.unknown.codedWidth == nil)
    }

    @Test func nativeRenditionSanitizesLanguage() {
        #expect(PlaybackNativeRendition(ordinal: 0, language: "en@x").language == nil)
        #expect(PlaybackNativeRendition(ordinal: 1, language: "en").language == "en")
    }
}
