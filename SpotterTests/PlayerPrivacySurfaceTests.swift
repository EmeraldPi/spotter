import Foundation
import Playback
import SpotterModels
import Testing
@testable import Spotter

@MainActor
@Suite struct PlayerPrivacySurfaceTests {
    private let en = Locale(identifier: "en_US")
    private let forbidden = ["://", "s3cret", "@", "Bearer"]

    private func assertClean(_ values: [String], _ surface: String) {
        for value in values {
            for word in forbidden {
                #expect(!value.contains(word), "\(surface) leaked \(word): \(value)")
            }
        }
    }

    @Test func hostileMetadataNeverReachesAnySurface() {
        let source = PlaybackAppFixtures.sourceA
        let channel = Channel(
            id: ChannelID(sourceID: source, key: "k"), sourceID: source,
            name: "http://user:s3cret@h/live/user/s3cret/1.ts", normalizedName: "x", quality: .hd,
            streamURL: URL(string: "https://user:s3cret@host.example.invalid/live/user/s3cret/1.ts?password=s3cret")!)
        let candidate = PlaybackCandidate(channel: channel, sourceName: "My IPTV")
        let queue = PlaybackQueue(candidates: [candidate], selected: candidate.id)!
        let request = PlaybackRequest(game: nil, kind: .name, queue: queue)

        let hostile = PlaybackTrack.sanitized(
            id: 1, rawLanguage: "eng\nhttp://u:s3cret@h", rawCodec: "Authorization: Bearer s3cret", channels: 2,
            isDefault: false, isForced: false, isHearingImpaired: false, isNativelyRendered: false)
        let label = PlaybackFactSanitizer.decoderLabel("Authorization: Bearer s3cret")
        let facts = PlaybackMediaFacts(
            videoCodec: PlaybackFactSanitizer.codec("Bearer s3cret"), codedWidth: 1920, codedHeight: 1080,
            pixelAspectRatio: 1, presentedFormat: .sdr, sourceFormat: .sdr, audioDecoderLabel: label,
            audioDelivery: .decoded, route: .loopback)

        let nowPlaying = PlaybackNowPlayingInfo.dictionary(for: .make(for: request))
        assertClean(Array(nowPlaying.values), "Now Playing")
        assertClean(PlayerTrackPickerRows.subtitles([hostile], selected: nil, locale: en).map(\.title), "subtitle picker")
        assertClean(PlayerTrackPickerRows.audio([hostile], selected: 1, canSelect: true, locale: en).map(\.title), "audio picker")
        for pip in [(true, false), (true, true), (false, false)] {
            let state = PlayerPiPButtonState.make(isPossible: pip.0, isActive: pip.1)
            assertClean([state.title, state.value, state.identifier], "PiP button")
        }
        let gravity = [PlaybackVideoGravity.fit, .fill].map { PlayerControlLabels.gravity($0) }
        assertClean(gravity.flatMap { [$0.title, $0.value] }, "Fit/Fill button")
        // Every row, the channel name included, passes the same positive filter (a hostile name reads "Live stream").
        let rows = StreamInfoRows.values(for: candidate, facts: facts, locale: en)
        assertClean(rows.map(\.value), "info rows")
        #expect(rows.first?.value == "Live stream")
    }
}
