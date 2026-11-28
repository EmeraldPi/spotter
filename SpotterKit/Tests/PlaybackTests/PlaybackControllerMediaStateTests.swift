import AVFoundation
import Foundation
import Testing
@testable import Playback

@MainActor
struct PlaybackControllerMediaStateTests {
    private func makeController(
        policy: PlaybackSessionPolicy = .standard
    ) -> (PlaybackController, FakeEngineFactory) {
        let factory = FakeEngineFactory()
        let request = PlaybackRequest(
            game: nil, kind: .name,
            queue: PlaybackQueue(candidates: [PlaybackFixtures.candidate("a")], selected: PlaybackFixtures.id("a"))!)
        let controller = PlaybackController(request: request, engineFactory: factory.make, timing: .live)
        controller.sessionPolicy = policy
        return (controller, factory)
    }

    private func started(policy: PlaybackSessionPolicy = .standard) async -> (PlaybackController, FakePlaybackEngine) {
        let (controller, factory) = makeController(policy: policy)
        controller.start(role: .primary)
        await settle()
        return (controller, factory.engines[0])
    }

    private let english = PlaybackTrack(
        id: 1, language: "en", codec: "aac", channels: 2, isDefault: true, isForced: false, isHearingImpaired: false,
        isNativelyRendered: false)
    private let spanish = PlaybackTrack(
        id: 2, language: "es", codec: "ac3", channels: 6, isDefault: false, isForced: false, isHearingImpaired: false,
        isNativelyRendered: false)

    @Test func trackEventsPublishListsAndSelection() async {
        let (controller, engine) = await started()
        engine.emit(.subtitleTracks([english, spanish], selectedID: 2))
        engine.emit(.audioTracks([english], selectedID: 1))
        #expect(controller.subtitleTracks == [english, spanish])
        #expect(controller.selectedSubtitleID == 2)
        #expect(controller.audioTracks == [english])
        #expect(controller.selectedAudioID == 1)
        let facts = PlaybackMediaFacts(
            videoCodec: "h264", codedWidth: 1920, codedHeight: 1080, pixelAspectRatio: 1, presentedFormat: .sdr,
            sourceFormat: .sdr, audioDecoderLabel: nil, audioDelivery: .streamCopy, route: .loopback)
        engine.emit(.mediaFacts(facts))
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
        engine.emit(.externalVideo(true))
        engine.emit(
            .nativeSubtitles(
                renditions: [PlaybackNativeRendition(ordinal: 0, language: "en")], defaultOrdinal: 0, ready: true))
        #expect(controller.mediaFacts == facts)
        #expect(controller.airPlay.pictureStaysLocal)
        #expect(controller.isExternalVideoActive)
        #expect(controller.nativeRenditions == [PlaybackNativeRendition(ordinal: 0, language: "en")])
        #expect(controller.nativeDefaultOrdinal == 0)
        #expect(controller.isNativeSubtitleReady)
    }

    @Test func staleAttemptEventsAreDropped() async {
        let (controller, engine) = await started()
        engine.emit(.subtitleTracks([english], selectedID: 1), attempt: UUID())
        #expect(controller.subtitleTracks.isEmpty)
        #expect(controller.selectedSubtitleID == nil)
    }

    private let facts = PlaybackMediaFacts(
        videoCodec: "h264", codedWidth: 1920, codedHeight: 1080, pixelAspectRatio: 1, presentedFormat: .sdr,
        sourceFormat: .sdr, audioDecoderLabel: "Decoded", audioDelivery: .decoded, route: .loopback)

    /// Seeds every engine-derived fact so a reset has something to clear.
    private func seedEverything(_ engine: FakePlaybackEngine) {
        engine.emit(.subtitleTracks([english, spanish], selectedID: 2))
        engine.emit(.audioTracks([english, spanish], selectedID: 1))
        engine.emit(.mediaFacts(facts))
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
        engine.emit(.externalVideo(true))
        engine.emit(
            .nativeSubtitles(
                renditions: [PlaybackNativeRendition(ordinal: 0, language: "en")], defaultOrdinal: 0, ready: true))
    }

    private func expectNothingSeeded(_ controller: PlaybackController) {
        #expect(controller.subtitleTracks.isEmpty)
        #expect(controller.audioTracks.isEmpty)
        #expect(controller.selectedSubtitleID == nil)
        #expect(controller.selectedAudioID == nil)
        #expect(controller.mediaFacts == .unknown)
        #expect(controller.airPlay == .none)
        #expect(!controller.isExternalVideoActive)
        #expect(controller.nativeRenditions.isEmpty)
        #expect(controller.nativeDefaultOrdinal == nil)
        #expect(!controller.isNativeSubtitleReady)
    }

    @Test func stopResetsEveryFact() async {
        let (controller, engine) = await started()
        seedEverything(engine)
        #expect(controller.mediaFacts == facts)
        controller.stop()
        expectNothingSeeded(controller)
    }

    @Test func recoveryReplacementStartsClearAndGetsThePolicyBeforeLoad() async {
        let factory = FakeEngineFactory()
        let clock = ManualPlaybackClock()
        let request = PlaybackRequest(
            game: PlaybackFixtures.game(), kind: .broadcast,
            queue: PlaybackQueue(
                candidates: ["a", "b"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("a"))!)
        let controller = PlaybackController(request: request, engineFactory: factory.make, timing: clock.timing)
        controller.sessionPolicy = .pictureInPicture
        controller.start(role: .primary)
        await settle()
        let first = factory.engines[0]
        first.emit(.status(.playing))
        seedEverything(first)
        #expect(controller.selectedSubtitleID == 2)
        // A source reset the engine cannot renew in place (retry is refused) falls to a full-load rung.
        first.emit(.liveSourceReset)
        await clock.advance(by: 1)
        #expect(factory.engines.count == 2)
        #expect(first.stopCount == 1)
        expectNothingSeeded(controller)
        let second = factory.engines[1]
        let policy = second.log.firstIndex(of: "policy=pictureInPicture")
        let load = second.log.firstIndex(of: "load-enter")
        #expect(policy != nil && load != nil && policy! < load!)
        // The replacement can publish its own facts, and a stale event from the first engine cannot.
        first.emit(.mediaFacts(facts), attempt: first.lastAttemptID)
        #expect(controller.mediaFacts == .unknown)
        second.emit(.mediaFacts(facts))
        #expect(controller.mediaFacts == facts)
    }

    @Test func equalEventsDoNotRepublish() async {
        let (controller, engine) = await started()
        engine.emit(.subtitleTracks([english], selectedID: 1))
        var changes = 0
        func arm() {
            withObservationTracking {
                _ = controller.subtitleTracks
                _ = controller.selectedSubtitleID
                _ = controller.audioTracks
                _ = controller.mediaFacts
                _ = controller.airPlay
                _ = controller.isExternalVideoActive
            } onChange: {
                MainActor.assumeIsolated { changes += 1 }
            }
        }
        arm()
        engine.emit(.subtitleTracks([english], selectedID: 1))
        engine.emit(.mediaFacts(.unknown))
        engine.emit(.airPlay(.none))
        engine.emit(.externalVideo(false))
        #expect(changes == 0)
        engine.emit(.externalVideo(true))
        #expect(changes == 1)
    }

    @Test func pictureSourceChangedBumpsRevision() async {
        let (controller, engine) = await started()
        let before = controller.pictureSourceRevision
        engine.emit(.pictureSourceChanged)
        #expect(controller.pictureSourceRevision == before + 1)
    }

    @Test func releasingAPresentPictureSourceAdvancesRevisionOnce() async {
        let (controller, engine) = await started(policy: .pictureInPicture)
        engine.pictureSource = .playerLayer(AVPlayerLayer())
        engine.emit(.pictureSourceChanged)
        let before = controller.pictureSourceRevision
        controller.stop()
        #expect(controller.pictureSourceRevision == before + 1)
        #expect(controller.pictureSource == nil)
        controller.stop()
        #expect(controller.pictureSourceRevision == before + 1)
    }

    @Test func sourceLostThenTerminalEventBeforeRefreshStillAdvancesRevision() async {
        let (controller, engine) = await started(policy: .pictureInPicture)
        engine.pictureSource = .playerLayer(AVPlayerLayer())
        engine.emit(.pictureSourceChanged)
        let reported = controller.pictureSourceRevision
        // The source disappears, but the adapter's coalesced refresh has not reported it yet...
        engine.pictureSource = nil
        // ...and a terminal event detaches the driver first.
        engine.emit(.status(.ended))
        #expect(controller.status == .ended)
        #expect(controller.pictureSourceRevision == reported + 1)
    }

    @Test func stopBeforeTheFirstReportStillAdvancesRevision() async {
        let (controller, engine) = await started(policy: .pictureInPicture)
        // The source is live but the adapter's coalesced event has not fired yet.
        engine.pictureSource = .playerLayer(AVPlayerLayer())
        let before = controller.pictureSourceRevision
        controller.stop()
        #expect(controller.pictureSourceRevision == before + 1)
    }

    @Test func standardPolicyNeverAdvancesPictureSourceRevisionOnRelease() async {
        let (controller, engine) = await started(policy: .standard)
        engine.pictureSource = .playerLayer(AVPlayerLayer())
        #expect(controller.pictureSource == nil)
        let before = controller.pictureSourceRevision
        controller.stop()
        #expect(controller.pictureSourceRevision == before)
    }

    @Test func releasingWithNoPictureSourceDoesNotAdvanceRevision() async {
        let (controller, _) = await started(policy: .pictureInPicture)
        let before = controller.pictureSourceRevision
        controller.stop()
        #expect(controller.pictureSourceRevision == before)
    }

    @Test func sessionPolicyIsAppliedBeforeEveryLoad() async {
        let (controller, factory) = makeController(policy: .pictureInPicture)
        controller.start(role: .primary)
        await settle()
        let first = factory.engines[0]
        let policyIndex = first.log.firstIndex(of: "policy=pictureInPicture")
        let loadIndex = first.log.firstIndex(of: "load-enter")
        #expect(policyIndex != nil && loadIndex != nil && policyIndex! < loadIndex!)
        // A fresh engine on a user retry gets the policy too.
        controller.retry()
        await settle()
        let second = factory.engines[1]
        let secondPolicy = second.log.firstIndex(of: "policy=pictureInPicture")
        let secondLoad = second.log.firstIndex(of: "load-enter")
        #expect(secondPolicy != nil && secondLoad != nil && secondPolicy! < secondLoad!)
    }

    @Test func defaultPolicyIsStandard() async {
        let factory = FakeEngineFactory()
        let request = PlaybackRequest(
            game: nil, kind: .name,
            queue: PlaybackQueue(candidates: [PlaybackFixtures.candidate("a")], selected: PlaybackFixtures.id("a"))!)
        let controller = PlaybackController(request: request, engineFactory: factory.make)
        controller.start(role: .primary)
        await settle()
        #expect(factory.engines[0].log.contains("policy=standard"))
    }
}
