import Foundation
import Testing
@testable import Playback

@MainActor
struct PlaybackControllerTrackSelectionTests {
    private struct Rig {
        let controller: PlaybackController
        let factory: FakeEngineFactory
        let clock: ManualPlaybackClock
    }

    private func makeRig(policy: PlaybackSessionPolicy = .pictureInPicture, keys: [String] = ["a", "b"]) -> Rig {
        let factory = FakeEngineFactory()
        let clock = ManualPlaybackClock()
        let queue = PlaybackQueue(candidates: keys.map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id(keys[0]))!
        let controller = PlaybackController(
            request: PlaybackRequest(game: nil, kind: .name, queue: queue), engineFactory: factory.make,
            timing: clock.timing)
        controller.sessionPolicy = policy
        return Rig(controller: controller, factory: factory, clock: clock)
    }

    private func started(_ policy: PlaybackSessionPolicy = .pictureInPicture) async -> (Rig, FakePlaybackEngine) {
        let rig = makeRig(policy: policy)
        rig.controller.start(role: .primary)
        await settle()
        return (rig, rig.factory.engines[0])
    }

    private func sub(_ id: Int, _ lang: String?, forced: Bool = false, native: Bool = false) -> PlaybackTrack {
        PlaybackTrack(
            id: id, language: lang, codec: "subrip", channels: 0, isDefault: false, isForced: forced,
            isHearingImpaired: false, isNativelyRendered: native)
    }

    private func aud(_ id: Int, _ lang: String?, channels: Int, codec: String) -> PlaybackTrack {
        PlaybackTrack(
            id: id, language: lang, codec: codec, channels: channels, isDefault: false, isForced: false,
            isHearingImpaired: false, isNativelyRendered: false)
    }

    private func facts(route: PlaybackVideoRoute) -> PlaybackMediaFacts {
        PlaybackMediaFacts(
            videoCodec: nil, codedWidth: nil, codedHeight: nil, pixelAspectRatio: 1, presentedFormat: nil,
            sourceFormat: nil, audioDecoderLabel: nil, audioDelivery: .none, route: route)
    }

    private func count(_ entry: String, _ engine: FakePlaybackEngine) -> Int { engine.log.filter { $0 == entry }.count }

    @Test func selectSubtitleCallsDriverAndOffClears() async {
        let (rig, engine) = await started()
        engine.emit(.subtitleTracks([sub(3, "eng"), sub(4, "fra")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        #expect(rig.controller.selectedSubtitleID == 3)
        #expect(engine.log.last == "subtitle=3")
        rig.controller.selectSubtitle(id: nil)
        #expect(rig.controller.selectedSubtitleID == nil)
        #expect(engine.log.last == "subtitle=off")
    }

    @Test func unknownTrackIDIsIgnored() async {
        let (rig, engine) = await started()
        engine.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        engine.emit(.audioTracks([aud(1, "eng", channels: 2, codec: "aac")], selectedID: 1))
        rig.controller.selectSubtitle(id: 99)
        rig.controller.selectAudio(id: 99)
        #expect(!engine.log.contains { $0.hasPrefix("subtitle=") || $0.hasPrefix("audio=") })
    }

    @Test func audioSelectionKeepsVolumeAndEngine() async {
        let (rig, engine) = await started()
        engine.emit(.audioTracks([aud(1, "eng", channels: 2, codec: "aac"), aud(2, "fra", channels: 2, codec: "aac")], selectedID: 1))
        let volumeEntries = engine.log.filter { $0.hasPrefix("volume=") }.count
        rig.controller.selectAudio(id: 2)
        #expect(engine.log.last == "audio=2")
        #expect(rig.controller.selectedAudioID == 2)
        #expect(rig.factory.engines.count == 1)
        #expect(engine.loadCount == 1)
        #expect(engine.log.filter { $0.hasPrefix("volume=") }.count == volumeEntries)
    }

    @Test func remoteBypassMakesAudioReadOnly() async {
        let (rig, engine) = await started()
        engine.emit(.mediaFacts(facts(route: .remoteBypass)))
        engine.emit(.audioTracks([aud(1, "eng", channels: 2, codec: "aac"), aud(2, "fra", channels: 2, codec: "aac")], selectedID: 1))
        #expect(!rig.controller.canSelectAudio)
        rig.controller.selectAudio(id: 2)
        #expect(!engine.log.contains { $0.hasPrefix("audio=") })
        engine.emit(.mediaFacts(facts(route: .loopback)))
        #expect(rig.controller.canSelectAudio)
    }

    @Test func onlySystemCaptionRequestAutoSelects() async {
        let (rig, engine) = await started()
        engine.emit(.subtitleTracks([sub(3, "fra"), sub(4, "eng")], selectedID: nil))
        engine.emit(.status(.playing))
        #expect(!engine.log.contains { $0.hasPrefix("subtitle=") })
        engine.emit(.systemCaptionRequest(language: "en"))
        #expect(engine.log.last == "subtitle=4")
        #expect(rig.controller.selectedSubtitleID == 4)
        engine.emit(.systemCaptionRequest(language: "ja"))
        #expect(count("subtitle=4", engine) == 1)
        #expect(engine.log.filter { $0.hasPrefix("subtitle=") }.count == 1)
    }

    @Test func nativeHandoffWaitsForRenditionReadiness() async {
        let (rig, engine) = await started()
        engine.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine.emit(.nativeSubtitles(renditions: [PlaybackNativeRendition(ordinal: 0, language: "eng")], defaultOrdinal: 0, ready: false))
        rig.controller.setPictureInPictureActive(true)
        #expect(!engine.log.contains("nativeRendering=true"))
        #expect(rig.controller.subtitleOwnership == .unavailableOffDevice)
        engine.emit(.nativeSubtitles(renditions: [PlaybackNativeRendition(ordinal: 0, language: "eng")], defaultOrdinal: 0, ready: true))
        #expect(count("nativeRendering=true", engine) == 1)
        #expect(rig.controller.subtitleOwnership == .native)
        rig.controller.setPictureInPictureActive(false)
        #expect(engine.log.last == "nativeRendering=false")
        #expect(count("nativeRendering=true", engine) == 1)
    }

    @Test func nonDefaultPickNeverHandsOff() async {
        let (rig, engine) = await started()
        engine.emit(.subtitleTracks([sub(3, "eng"), sub(4, "fra")], selectedID: nil))
        rig.controller.selectSubtitle(id: 4)
        engine.emit(.nativeSubtitles(
            renditions: [PlaybackNativeRendition(ordinal: 0, language: "eng"), PlaybackNativeRendition(ordinal: 1, language: "fra")],
            defaultOrdinal: 0, ready: true))
        rig.controller.setPictureInPictureActive(true)
        #expect(!engine.log.contains("nativeRendering=true"))
        #expect(rig.controller.subtitleOwnership == .unavailableOffDevice)
    }

    @Test func pipToAirPlayOverlapKeepsNativeUntilBothEnd() async {
        let (rig, engine) = await started()
        engine.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        engine.emit(.nativeSubtitles(renditions: [PlaybackNativeRendition(ordinal: 0, language: "eng")], defaultOrdinal: 0, ready: true))
        rig.controller.selectSubtitle(id: 3)
        rig.controller.setPictureInPictureActive(true)
        #expect(count("nativeRendering=true", engine) == 1)
        engine.emit(.externalVideo(true))
        rig.controller.setPictureInPictureActive(false)
        #expect(!engine.log.contains("nativeRendering=false"))
        engine.emit(.externalVideo(false))
        #expect(count("nativeRendering=false", engine) == 1)
        #expect(count("nativeRendering=true", engine) == 1)
    }

    @Test func offWhileOffDeviceSendsFalse() async {
        let (rig, engine) = await started()
        engine.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        engine.emit(.nativeSubtitles(renditions: [PlaybackNativeRendition(ordinal: 0, language: "eng")], defaultOrdinal: 0, ready: true))
        rig.controller.selectSubtitle(id: 3)
        rig.controller.setPictureInPictureActive(true)
        rig.controller.selectSubtitle(id: nil)
        #expect(engine.log.contains("nativeRendering=false"))
        #expect(rig.controller.subtitleOwnership == .none)
    }

    @Test func standardPolicyNeverTouchesNativeRendering() async {
        let (rig, engine) = await started(.standard)
        engine.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        engine.emit(.nativeSubtitles(renditions: [PlaybackNativeRendition(ordinal: 0, language: "eng")], defaultOrdinal: 0, ready: true))
        rig.controller.selectSubtitle(id: 3)
        rig.controller.setPictureInPictureActive(true)
        engine.emit(.externalVideo(true))
        #expect(!engine.log.contains { $0.hasPrefix("nativeRendering=") })
        engine.emit(.systemCaptionRequest(language: "en"))
        #expect(count("subtitle=3", engine) == 1)  // the user's own pick only; the request is dropped
    }

    @Test func mediaReportingPicksTracksAndDrawsSubtitlesItself() async {
        let (rig, engine) = await started(.mediaReporting)
        engine.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        engine.emit(.audioTracks([aud(1, "eng", channels: 2, codec: "aac"), aud(2, "spa", channels: 2, codec: "aac")], selectedID: 1))
        rig.controller.selectSubtitle(id: 3)
        rig.controller.selectAudio(id: 2)
        #expect(count("subtitle=3", engine) == 1)
        #expect(rig.controller.selectedSubtitleID == 3)
        #expect(rig.controller.selectedAudioID == 2)
        #expect(rig.controller.subtitleOwnership == .overlay)
        #expect(!engine.log.contains { $0.hasPrefix("nativeRendering=") })
    }

    // MARK: Memory across reloads

    private func recover(_ rig: Rig) async {
        rig.factory.engines[0].emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
    }

    @Test func recoveryReloadReappliesSubtitlePickOnAuthoritativeList() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng"), sub(4, "fra")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine1.emit(.subtitleTracks([sub(3, "eng"), sub(4, "fra")], selectedID: 3))  // acknowledged
        await recover(rig)
        #expect(rig.factory.engines.count == 2)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.subtitleTracks([], selectedID: nil))
        #expect(!engine2.log.contains("subtitle=3"))
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        #expect(count("subtitle=3", engine2) == 1)
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))
        #expect(count("subtitle=3", engine2) == 1)
        #expect(rig.controller.selectedSubtitleID == 3)
    }

    @Test func secondRecoveryStillReappliesPick() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))  // restored and acknowledged
        #expect(count("subtitle=3", engine2) == 1)
        engine2.emit(.status(.playing))
        await settle()  // the first recovery completes
        engine2.emit(.liveSourceReset)
        await rig.clock.advance(by: 2)  // the second attempt's delay
        #expect(rig.factory.engines.count == 3)
        let engine3 = rig.factory.engines[2]
        engine3.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        engine3.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        #expect(count("subtitle=3", engine3) == 1)
    }

    @Test func recoveryReloadRejectsMismatch() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.subtitleTracks([sub(5, "fra")], selectedID: nil))
        #expect(!engine2.log.contains { $0.hasPrefix("subtitle=") })
        #expect(rig.controller.selectedSubtitleID == nil)
    }

    @Test func recoveryReloadReappliesAudioPick() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        let untagged = aud(2, nil, channels: 2, codec: "ac3")
        engine1.emit(.audioTracks([aud(1, "eng", channels: 6, codec: "eac3"), untagged], selectedID: 1))
        rig.controller.selectAudio(id: 2)
        engine1.emit(.audioTracks([aud(1, "eng", channels: 6, codec: "eac3"), untagged], selectedID: 2))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.mediaFacts(facts(route: .loopback)))
        engine2.emit(.audioTracks([aud(1, "eng", channels: 6, codec: "eac3"), untagged], selectedID: 1))
        #expect(count("audio=2", engine2) == 1)
        #expect(rig.controller.selectedAudioID == 2)
    }

    @Test func statusBeforeSnapshotStillRestoresTheRememberedPick() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        // The adapter delivers `.playing` inline and queues the snapshots, so the list is still the previous (empty) one.
        engine2.emit(.status(.playing))
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        #expect(count("subtitle=3", engine2) == 1)
    }

    // Round 2: the startup list the adapter emits before playback is empty and stale (it encoded the old
    // "authoritative on `.playing`" rule, which lost the pick). Only a list delivered after `.playing` is settled.
    @Test func emptyStartupListThenPlayingThenPopulatedListRestoresThePick() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.subtitleTracks([], selectedID: nil))  // the adapter's startup list
        engine2.emit(.status(.playing))
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))  // the settled list
        #expect(count("subtitle=3", engine2) == 1)
    }

    @Test func emptyListDeliveredAfterPlayingRejectsTheRememberedPick() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.status(.playing))
        engine2.emit(.subtitleTracks([], selectedID: nil))  // settled: genuinely no tracks
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        #expect(!engine2.log.contains("subtitle=3"))
    }

    @Test func playingWithoutAnyListYetNeitherAppliesNorRejects() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: 3))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.status(.playing))
        #expect(!engine2.log.contains { $0.hasPrefix("subtitle=") })
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))  // still remembered
        #expect(count("subtitle=3", engine2) == 1)
    }

    /// Remembers audio track 2 on engine 1, then recovers; returns engine 2.
    private func audioRecovered() async -> (Rig, FakePlaybackEngine, [PlaybackTrack]) {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.mediaFacts(facts(route: .loopback)))
        let untagged = aud(2, nil, channels: 2, codec: "ac3")
        let list = [aud(1, "eng", channels: 6, codec: "eac3"), untagged]
        engine1.emit(.audioTracks(list, selectedID: 1))
        rig.controller.selectAudio(id: 2)
        engine1.emit(.audioTracks(list, selectedID: 2))
        await recover(rig)
        return (rig, rig.factory.engines[1], list)
    }

    // Round 3: the route and the audio list are one update. Facts first, then the list that belongs to them; a
    // facts event alone never resolves against the PREVIOUS list (the old test sent the list before the route).
    @Test func audioRestoreWaitsForTheListThatFollowsTheRouteFacts() async {
        let (_, engine2, list) = await audioRecovered()
        engine2.emit(.status(.playing))
        engine2.emit(.mediaFacts(facts(route: .loopback)))
        #expect(!engine2.log.contains("audio=2"))  // no list of this update yet
        engine2.emit(.audioTracks(list, selectedID: 1))
        #expect(count("audio=2", engine2) == 1)
    }

    @Test func rememberedAudioAppearingInTheNewListIsRestoredNotDiscardedByTheFacts() async {
        let (_, engine2, list) = await audioRecovered()
        engine2.emit(.status(.playing))
        engine2.emit(.audioTracks([list[0]], selectedID: 1))  // the previous refresh's list: no track 2 yet
        engine2.emit(.mediaFacts(facts(route: .loopback)))  // must not reject against the previous list
        engine2.emit(.audioTracks(list, selectedID: 1))  // the update's own list now has it
        #expect(count("audio=2", engine2) == 1)
    }

    @Test func rememberedAudioMissingFromTheNewListSendsNoStaleSelection() async {
        let (rig, engine2, list) = await audioRecovered()
        engine2.emit(.status(.playing))
        engine2.emit(.audioTracks(list, selectedID: 1))  // the previous refresh's list still has track 2
        engine2.emit(.mediaFacts(facts(route: .loopback)))  // must not send against the previous list
        #expect(!engine2.log.contains("audio=2"))
        engine2.emit(.audioTracks([list[0]], selectedID: 1))  // the update's own list dropped it
        #expect(!engine2.log.contains("audio=2"))
        #expect(rig.controller.selectedAudioID == 1)
    }

    // Round 4: `.playing` between the new facts and the new list must not resolve against the previous list.
    @Test func playingBetweenFactsAndListSendsNoStaleAudioSelection() async {
        let (rig, engine2, list) = await audioRecovered()
        engine2.emit(.audioTracks(list, selectedID: 1))  // the previous refresh's list still has track 2
        engine2.emit(.mediaFacts(facts(route: .loopback)))
        engine2.emit(.status(.playing))  // inline, ahead of the queued list
        #expect(!engine2.log.contains("audio=2"))
        engine2.emit(.audioTracks([list[0]], selectedID: 1))  // the update's own list dropped it
        #expect(!engine2.log.contains("audio=2"))
        #expect(rig.controller.selectedAudioID == 1)
    }

    @Test func playingBetweenFactsAndListStillRestoresATrackThatAppears() async {
        let (_, engine2, list) = await audioRecovered()
        engine2.emit(.audioTracks([list[0]], selectedID: 1))  // the previous refresh's list: no track 2
        engine2.emit(.mediaFacts(facts(route: .loopback)))
        engine2.emit(.status(.playing))  // must not reject the pick against the previous list
        engine2.emit(.audioTracks(list, selectedID: 1))
        #expect(count("audio=2", engine2) == 1)
    }

    @Test func audioNeverRestoredOnARemoteBypassRoute() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.mediaFacts(facts(route: .loopback)))
        let untagged = aud(2, nil, channels: 2, codec: "ac3")
        let list = [aud(1, "eng", channels: 6, codec: "eac3"), untagged]
        engine1.emit(.audioTracks(list, selectedID: 1))
        rig.controller.selectAudio(id: 2)
        engine1.emit(.audioTracks(list, selectedID: 2))
        await recover(rig)
        let engine2 = rig.factory.engines[1]
        engine2.emit(.audioTracks(list, selectedID: 1))
        engine2.emit(.mediaFacts(facts(route: .remoteBypass)))
        #expect(!engine2.log.contains("audio=2"))
        #expect(!rig.controller.canSelectAudio)
    }

    // MARK: Pending picks

    @Test func rapidPicksWithLateEventsKeepLastPick() async {
        let (rig, engine) = await started()
        let tracks = [sub(3, "eng"), sub(4, "fra")]
        engine.emit(.subtitleTracks(tracks, selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        rig.controller.selectSubtitle(id: 4)
        rig.controller.selectSubtitle(id: nil)
        engine.emit(.subtitleTracks(tracks, selectedID: 3))
        engine.emit(.subtitleTracks(tracks, selectedID: 4))
        #expect(rig.controller.selectedSubtitleID == nil)
        #expect(engine.log.last == "subtitle=off")
        engine.emit(.subtitleTracks(tracks, selectedID: nil))
        engine.emit(.subtitleTracks(tracks, selectedID: 3))  // acknowledged: later engine truth is adopted
        #expect(rig.controller.selectedSubtitleID == 3)
    }

    @Test func rapidAudioPicksWithLateEventsKeepLastPick() async {
        let (rig, engine) = await started()
        let tracks = [aud(1, "eng", channels: 2, codec: "aac"), aud(2, "fra", channels: 2, codec: "aac"), aud(3, "deu", channels: 2, codec: "aac")]
        engine.emit(.audioTracks(tracks, selectedID: 1))
        rig.controller.selectAudio(id: 2)
        rig.controller.selectAudio(id: 3)
        engine.emit(.audioTracks(tracks, selectedID: 2))
        #expect(rig.controller.selectedAudioID == 3)
        engine.emit(.audioTracks(tracks, selectedID: 3))
        #expect(rig.controller.selectedAudioID == 3)
        #expect(engine.log.last == "audio=3")
    }

    @Test func unacknowledgedPickExpiresToEngineTruth() async {
        let (rig, engine) = await started()
        let tracks = [sub(3, "eng"), sub(4, "fra")]
        engine.emit(.subtitleTracks(tracks, selectedID: 3))
        rig.controller.selectSubtitle(id: 4)
        engine.emit(.subtitleTracks(tracks, selectedID: 3))
        #expect(rig.controller.selectedSubtitleID == 4)
        await rig.clock.advance(by: 3)
        #expect(rig.controller.selectedSubtitleID == 3)
    }

    @Test func nextToUnrelatedChannelReusingIDNeverRestores() async {
        let (rig, engine1) = await started()
        engine1.emit(.status(.playing))
        engine1.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        rig.controller.selectSubtitle(id: 3)
        #expect(rig.controller.tryNextStream())
        await settle()
        let engine2 = rig.factory.engines[1]
        engine2.emit(.subtitleTracks([sub(3, "eng")], selectedID: nil))
        #expect(!engine2.log.contains { $0.hasPrefix("subtitle=") })
        #expect(rig.controller.selectedSubtitleID == nil)
    }
}
