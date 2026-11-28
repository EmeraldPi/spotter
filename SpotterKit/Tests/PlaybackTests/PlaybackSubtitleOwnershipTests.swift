import Testing
@testable import Playback

struct PlaybackSubtitleOwnershipTests {
    private func track(_ lang: String?, native: Bool = false) -> PlaybackTrack {
        PlaybackTrack(
            id: 1, language: lang, codec: "subrip", channels: 0, isDefault: false, isForced: false,
            isHearingImpaired: false, isNativelyRendered: native)
    }

    private func resolve(
        _ selected: PlaybackTrack?, pip: Bool = false, external: Bool = false, route: PlaybackVideoRoute = .loopback,
        renditions: [PlaybackNativeRendition] = [], ordinal: Int? = nil, ready: Bool = true
    ) -> PlaybackSubtitleOwnership {
        PlaybackSubtitleOwnership.resolve(
            selected: selected, pipActive: pip, externalVideo: external, route: route, renditions: renditions,
            defaultOrdinal: ordinal, ready: ready)
    }

    @Test func localPickIsOverlay() { #expect(resolve(track("eng")) == .overlay) }

    @Test func nativelyRenderedOrBypassIsNone() {
        #expect(resolve(track("eng", native: true)) == .none)
        #expect(resolve(track("eng"), route: .remoteBypass) == .none)
    }

    @Test func pipWithMatchingDefaultReadyRenditionIsNative() {
        let rendition = [PlaybackNativeRendition(ordinal: 0, language: "en")]
        #expect(resolve(track("eng"), pip: true, renditions: rendition, ordinal: 0) == .native)
    }

    @Test func renditionNotReadyIsUnavailableUntilReady() {
        let rendition = [PlaybackNativeRendition(ordinal: 0, language: "eng")]
        #expect(resolve(track("eng"), pip: true, renditions: rendition, ordinal: 0, ready: false) == .unavailableOffDevice)
        #expect(resolve(track("eng"), pip: true, renditions: rendition, ordinal: 0, ready: true) == .native)
    }

    @Test func defaultOrdinalOtherLanguageIsUnavailableOffDevice() {
        let rendition = [PlaybackNativeRendition(ordinal: 0, language: "eng"), PlaybackNativeRendition(ordinal: 1, language: "fra")]
        #expect(resolve(track("fra"), pip: true, renditions: rendition, ordinal: 0) == .unavailableOffDevice)
    }

    @Test func noRenditionsIsUnavailableOffDevice() {
        #expect(resolve(track("eng"), pip: true) == .unavailableOffDevice)
        #expect(resolve(track("eng"), pip: true, renditions: [PlaybackNativeRendition(ordinal: 0, language: "eng")], ordinal: nil) == .unavailableOffDevice)
    }

    @Test func externalVideoAloneIsOffDevice() {
        #expect(resolve(track("eng"), external: true) == .unavailableOffDevice)
    }

    @Test func offIsNone() { #expect(resolve(nil, pip: true) == .none) }
}
