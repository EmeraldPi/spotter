import SpotterModels
import Testing
@testable import Playback

struct PlaybackTrackMemoryTests {
    private let channel = PlaybackFixtures.id("a")
    private let other = PlaybackFixtures.id("b")

    private func track(
        _ id: Int, _ lang: String?, channels: Int = 0, codec: String? = nil
    ) -> PlaybackTrack {
        PlaybackTrack(
            id: id, language: lang, codec: codec, channels: channels, isDefault: false, isForced: false,
            isHearingImpaired: false, isNativelyRendered: false)
    }

    @Test func emptyListWaitsThenPopulatedListApplies() {
        var memory = PlaybackTrackMemory()
        memory.remember(.track(id: 3, language: "eng", codec: nil, channels: 0), kind: .subtitle, candidate: channel)
        #expect(memory.resolve(kind: .subtitle, tracks: [], authoritative: false, candidate: channel).resolution == .waiting)
        let result = memory.resolve(kind: .subtitle, tracks: [track(3, "eng")], authoritative: true, candidate: channel)
        #expect(result.resolution == .applied(3))
        #expect(result.apply == .track(id: 3, language: "eng", codec: nil, channels: 0))
    }

    @Test func emptyListAfterPlayingIsAuthoritativeRejection() {
        var memory = PlaybackTrackMemory()
        memory.remember(.track(id: 3, language: "eng", codec: nil, channels: 0), kind: .subtitle, candidate: channel)
        #expect(memory.resolve(kind: .subtitle, tracks: [], authoritative: true, candidate: channel).resolution == .rejected)
        #expect(memory.resolve(kind: .subtitle, tracks: [track(3, "eng")], authoritative: true, candidate: channel).apply == nil)
    }

    @Test func subtitleMismatchRejects() {
        var memory = PlaybackTrackMemory()
        memory.remember(.track(id: 3, language: "eng", codec: nil, channels: 0), kind: .subtitle, candidate: channel)
        let result = memory.resolve(kind: .subtitle, tracks: [track(3, "fra")], authoritative: true, candidate: channel)
        #expect(result.resolution == .rejected)
        #expect(result.apply == nil)
    }

    @Test func audioMatchNeedsLanguageChannelsAndCodec() {
        var memory = PlaybackTrackMemory()
        let choice = PlaybackTrackMemory.Choice.track(id: 1, language: "eng", codec: "eac3", channels: 6)
        memory.remember(choice, kind: .audio, candidate: channel)
        #expect(
            memory.resolve(kind: .audio, tracks: [track(1, "eng", channels: 6, codec: "eac3")], authoritative: true, candidate: channel)
                .resolution == .applied(1))
        memory.remember(choice, kind: .audio, candidate: channel)
        #expect(
            memory.resolve(kind: .audio, tracks: [track(1, "eng", channels: 2, codec: "aac")], authoritative: true, candidate: channel)
                .resolution == .rejected)
    }

    @Test func rememberedOffAppliesOff() {
        var memory = PlaybackTrackMemory()
        memory.remember(.off, kind: .subtitle, candidate: channel)
        let result = memory.resolve(kind: .subtitle, tracks: [track(3, "eng")], authoritative: true, candidate: channel)
        #expect(result.resolution == .applied(nil))
        #expect(result.apply == .off)
    }

    @Test func newPickSupersedesUnresolvedMemory() {
        var memory = PlaybackTrackMemory()
        memory.remember(.track(id: 3, language: "eng", codec: nil, channels: 0), kind: .subtitle, candidate: channel)
        #expect(memory.supersede(kind: .subtitle) == .superseded)
        #expect(memory.supersede(kind: .subtitle) == nil)
        #expect(memory.resolve(kind: .subtitle, tracks: [track(3, "eng")], authoritative: true, candidate: channel).apply == nil)
    }

    @Test func candidateChangeClearsMemory() {
        var memory = PlaybackTrackMemory()
        memory.remember(.track(id: 3, language: "eng", codec: nil, channels: 0), kind: .subtitle, candidate: channel)
        memory.candidateChanged(to: other)
        #expect(memory.resolve(kind: .subtitle, tracks: [track(3, "eng")], authoritative: true, candidate: other).apply == nil)
    }

    @Test func memoryForADifferentCandidateNeverApplies() {
        var memory = PlaybackTrackMemory()
        memory.remember(.track(id: 3, language: "eng", codec: nil, channels: 0), kind: .subtitle, candidate: channel)
        let result = memory.resolve(kind: .subtitle, tracks: [track(3, "eng")], authoritative: true, candidate: other)
        #expect(result.apply == nil)
    }
}
