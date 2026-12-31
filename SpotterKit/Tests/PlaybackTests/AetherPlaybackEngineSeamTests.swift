import AVFoundation
import AetherEngine
import Foundation
import Testing
@testable import Playback

/// The real adapter with a real (never loaded) engine: only configuration and event plumbing are exercised.
/// Each test owns its adapter explicitly and stops it in a `defer`.
@MainActor
struct AetherPlaybackEngineSeamTests {
    private let identity = PlaybackNowPlayingIdentity(title: "Game", subtitle: nil)

    @MainActor private final class Events { var received: [PlaybackEngineEvent] = [] }

    private struct Rig {
        let adapter: AetherPlaybackEngine
        let engine: AetherEngine
        let events: Events
    }

    private func adopt(_ policy: PlaybackSessionPolicy) throws -> Rig {
        let adapter = AetherPlaybackEngine(logTag: "seam")
        let events = Events()
        adapter.onEvent = { _, event in events.received.append(event) }
        adapter.applySessionPolicy(policy, identity: identity)
        let engine = try AetherEngine()
        adapter.adoptForTesting(engine, attemptID: UUID())
        return Rig(adapter: adapter, engine: engine, events: events)
    }

    private func captionEvents(_ events: Events) -> [String?] {
        events.received.compactMap { if case .systemCaptionRequest(let language) = $0 { language } else { nil } }
    }

    private func isCaption(_ event: PlaybackEngineEvent) -> Bool {
        if case .systemCaptionRequest = event { true } else { false }
    }

    @Test func pictureInPictureFlagSetBeforeTheEngineExistsIsAppliedWhenItAttaches() throws {
        let adapter = AetherPlaybackEngine(logTag: "seam")
        defer { adapter.stop() }
        adapter.applySessionPolicy(.pictureInPicture, identity: identity)
        adapter.setPictureInPictureActive(true)
        let engine = try AetherEngine()
        adapter.adoptForTesting(engine, attemptID: UUID())
        #expect(engine.pictureInPictureActive)
    }

    @Test func screenMirroredSetBeforeTheEngineExistsIsAppliedBeforeItLoads() throws {
        let adapter = AetherPlaybackEngine(logTag: "seam")
        defer { adapter.stop() }
        var applied: [Bool] = []
        adapter.mirrorApplier = { _, mirrored in applied.append(mirrored) }
        adapter.applySessionPolicy(.pictureInPicture, identity: identity)
        adapter.setScreenMirrored(true)
        #expect(applied.isEmpty)  // no engine yet: staged, not dropped
        adapter.adoptForTesting(try AetherEngine(), attemptID: UUID())
        #expect(applied == [true])
        // A replacement engine starts from the staged flag too.
        adapter.adoptForTesting(try AetherEngine(), attemptID: UUID())
        #expect(applied == [true, true])
    }

    @Test func receiverVideoSetBeforeTheEngineExistsIsAppliedBeforeItLoads() throws {
        let adapter = AetherPlaybackEngine(logTag: "seam")
        defer { adapter.stop() }
        var applied: [Bool] = []
        adapter.receiverApplier = { _, shows in applied.append(shows) }
        adapter.applySessionPolicy(.pictureInPicture, identity: identity)
        adapter.setAirPlayReceiverShowsVideo(true)
        #expect(applied.isEmpty)  // no engine yet: staged, not dropped
        adapter.adoptForTesting(try AetherEngine(), attemptID: UUID())
        #expect(applied == [true])
        // A replacement engine (load or recovery rung) starts from the staged value too.
        adapter.adoptForTesting(try AetherEngine(), attemptID: UUID())
        #expect(applied == [true, true])
        // Withdrawn: the live engine is told, a fresh one is not.
        adapter.setAirPlayReceiverShowsVideo(false)
        #expect(applied == [true, true, false])
        adapter.adoptForTesting(try AetherEngine(), attemptID: UUID())
        #expect(applied == [true, true, false])
    }

    @Test func screenMirroredFalseNeverTouchesAFreshEngineButClearsAnExistingOne() throws {
        let adapter = AetherPlaybackEngine(logTag: "seam")
        defer { adapter.stop() }
        var applied: [Bool] = []
        adapter.mirrorApplier = { _, mirrored in applied.append(mirrored) }
        adapter.setScreenMirrored(false)
        adapter.adoptForTesting(try AetherEngine(), attemptID: UUID())
        #expect(applied.isEmpty)
        adapter.setScreenMirrored(true)
        adapter.setScreenMirrored(false)
        #expect(applied == [true, false])
        adapter.adoptForTesting(try AetherEngine(), attemptID: UUID())
        #expect(applied == [true, false])
    }

    @Test func standardConfigureLeavesEngineAsToday() throws {
        let rig = try adopt(.standard)
        defer { rig.adapter.stop() }
        let engine = rig.engine
        #expect(!engine.backgroundPlaybackEnabled)
        #expect(engine.backgroundTeardownGraceSeconds == 0)
        #expect(!engine.rendererAudioSessionActivationEnabled)
        #expect(!engine.deactivatesAudioSessionOnStop)
        #expect(engine.maximumSubtitleOffsetSeconds == 0)
        #expect(!engine.ownsAudioNowPlaying)
        #expect(!engine.ownsVideoNowPlayingSession)
        #expect(!engine.ownsVideoNowPlayingCommands)
        #expect(!engine.ownsSoftwareNowPlaying)
        #expect(engine.nowPlayingCommandInterceptor == nil)
        #expect(rig.adapter.loadOptions() == PlaybackLoadOptions.live(role: .primary, autoplay: true))
        #expect(!rig.adapter.observesMediaForTesting)
        #expect(rig.adapter.pictureSource == nil)
    }

    /// The TV single player: tracks and media facts, and nothing else the Picture in Picture policy carries.
    @Test func mediaReportingDeliversOnlyFactsAndTracks() throws {
        let rig = try adopt(.mediaReporting)
        defer { rig.adapter.stop() }
        #expect(rig.adapter.observesMediaForTesting)
        #expect(!rig.engine.backgroundPlaybackEnabled)
        #expect(!rig.engine.ownsVideoNowPlayingSession)
        #expect(rig.engine.nowPlayingCommandInterceptor == nil)
        #expect(rig.adapter.pictureSource == nil)
        rig.engine.systemCaptionRequest.send(SystemCaptionRequest(language: "en"))
        rig.adapter.refreshMediaForTesting()
        let names = rig.events.received.map { event -> String in
            switch event {
            case .mediaFacts: "facts"
            case .subtitleTracks: "subtitles"
            case .audioTracks: "audio"
            default: "unexpected \(event)"
            }
        }
        #expect(names == ["facts", "subtitles", "audio"])
    }

    @Test func pictureInPictureConfigureOwnsNowPlaying() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        let engine = rig.engine
        #expect(engine.backgroundPlaybackEnabled)
        #expect(engine.backgroundTeardownGraceSeconds == 15)
        #expect(!engine.rendererAudioSessionActivationEnabled)
        #expect(!engine.deactivatesAudioSessionOnStop)
        #expect(engine.ownsAudioNowPlaying)
        #expect(engine.ownsVideoNowPlayingSession)
        #expect(engine.ownsVideoNowPlayingCommands)
        #expect(engine.ownsSoftwareNowPlaying)
        #expect(engine.nowPlayingCommandInterceptor != nil)
        #expect(rig.adapter.loadOptions().prepareNativeSubtitles)
        #expect(!rig.adapter.loadOptions().eagerNativeSubtitleReaders)
        #expect(rig.adapter.observesMediaForTesting)
    }

    @Test func interceptorMapsEveryCommandAndConsumes() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        let commands: [NowPlayingRemoteCommand] = [
            .play, .pause, .togglePlayPause, .skip(seconds: 10), .skip(seconds: -10), .changePosition(to: 3),
            .nextTrack, .previousTrack,
        ]
        for command in commands {
            rig.events.received.removeAll()
            #expect(rig.engine.nowPlayingCommandInterceptor?(command) == true)
            guard case .remoteCommand(let mapped)? = rig.events.received.last, rig.events.received.count == 1 else {
                Issue.record("expected exactly one remoteCommand for \(command)")
                continue
            }
            #expect(mapped == PlaybackRemoteCommandMapping.map(command))
        }
    }

    @Test func systemCaptionRequestIsDroppedUnderStandard() throws {
        let standard = try adopt(.standard)
        defer { standard.adapter.stop() }
        standard.engine.systemCaptionRequest.send(SystemCaptionRequest(language: "en"))
        #expect(!standard.events.received.contains(where: isCaption))

        let pip = try adopt(.pictureInPicture)
        defer { pip.adapter.stop() }
        pip.engine.systemCaptionRequest.send(SystemCaptionRequest(language: "en"))
        #expect(captionEvents(pip.events) == ["en"])
    }

    @Test func hostileCaptionLanguageIsSanitized() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        rig.engine.systemCaptionRequest.send(SystemCaptionRequest(language: "en\nhttp://u:p@h"))
        let captions = captionEvents(rig.events)
        #expect(captions.count == 1)
        #expect(captions.first ?? "unexpected" == nil)
    }

    @Test func laterPolicyChangeNeverReachesARunningEngine() throws {
        // Adopted under .standard, the next-load policy flips to PiP: this engine must still drop captions.
        let standard = try adopt(.standard)
        defer { standard.adapter.stop() }
        standard.adapter.applySessionPolicy(.pictureInPicture, identity: identity)
        standard.engine.systemCaptionRequest.send(SystemCaptionRequest(language: "en"))
        #expect(captionEvents(standard.events).isEmpty)
        standard.adapter.claimNowPlaying()
        standard.adapter.setNativeSubtitleRendering(true)
        #expect(!standard.adapter.observesMediaForTesting)

        // Adopted under PiP, the next-load policy drops to .standard: this engine keeps forwarding.
        let pip = try adopt(.pictureInPicture)
        defer { pip.adapter.stop() }
        pip.adapter.applySessionPolicy(.standard, identity: identity)
        pip.engine.systemCaptionRequest.send(SystemCaptionRequest(language: "es"))
        #expect(captionEvents(pip.events) == ["es"])
        #expect(pip.adapter.observesMediaForTesting)
    }

    @MainActor private final class Live {
        var value = false
        var reads = 0
        func read() -> Bool { reads += 1; return value }
    }

    private func externals(_ events: Events) -> [Bool] {
        events.received.compactMap { if case .externalVideo(let active) = $0 { active } else { nil } }
    }

    @Test func staleBindingCallbackNeverReadsOrDelivers() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        let a = Live()
        let b = Live()
        // A → nil → B. Each callback goes through the production handler.
        let genA = rig.adapter.bindExternalPlaybackForTesting(AVPlayer(), read: a.read)
        _ = rig.adapter.bindExternalPlaybackForTesting(nil)
        let genB = rig.adapter.bindExternalPlaybackForTesting(AVPlayer(), read: b.read)
        a.value = true
        let readsBefore = a.reads
        rig.adapter.deliverCurrentExternalForTesting(generation: genA)
        #expect(a.reads == readsBefore)  // the generation is checked before the value is read
        #expect(externals(rig.events).last != true)
        b.value = true
        rig.adapter.deliverCurrentExternalForTesting(generation: genB)
        #expect(b.reads == 1)
        #expect(externals(rig.events).last == true)
        // A late callback from A cannot override B.
        rig.adapter.deliverCurrentExternalForTesting(generation: genA)
        #expect(externals(rig.events).last == true)
        // Equal current values are not re-emitted.
        let count = externals(rig.events).count
        rig.adapter.deliverCurrentExternalForTesting(generation: genB)
        #expect(externals(rig.events).count == count)
    }

    @Test func mediaFactsAreDeliveredBeforeTheTrackListsOfTheSameSnapshot() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        rig.adapter.refreshMediaForTesting()
        let names = rig.events.received.compactMap { event -> String? in
            switch event {
            case .mediaFacts: "facts"
            case .subtitleTracks: "subtitles"
            case .audioTracks: "audio"
            default: nil
            }
        }
        #expect(names == ["facts", "subtitles", "audio"])
    }

    @Test func aRouteChangeResendsTheAudioListRightAfterTheFacts() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        rig.adapter.refreshMediaForTesting()
        let before = rig.events.received.count
        rig.adapter.forgetFactsForTesting()  // the next refresh sees a different route (nil -> none)
        rig.adapter.refreshMediaForTesting()
        let tail = rig.events.received.dropFirst(before).compactMap { event -> String? in
            switch event {
            case .mediaFacts: "facts"
            case .audioTracks: "audio"
            case .subtitleTracks: "subtitles"
            default: nil
            }
        }
        #expect(tail == ["facts", "audio"])
    }

    @Test func playingForgetsTheDeliveredTrackListsSoTheSettledOnesFollowIt() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        rig.adapter.refreshMediaForTesting()
        let before = rig.events.received.count
        rig.adapter.refreshMediaForTesting()
        #expect(rig.events.received.count == before)  // equal snapshots are dropped
        rig.adapter.forgetTracksForTesting()
        rig.adapter.refreshMediaForTesting()
        let tail = rig.events.received.dropFirst(before)
        #expect(tail.count == 2)  // both lists are re-sent, nothing else
    }

    @Test func externalPlaybackDeliversTheCurrentValueNotTheCapturedOne() throws {
        let rig = try adopt(.pictureInPicture)
        defer { rig.adapter.stop() }
        let live = Live()
        let generation = rig.adapter.bindExternalPlaybackForTesting(AVPlayer(), read: live.read)
        // Two same-binding callbacks are queued (true, then false). They run late and out of order, but each
        // delivers the player's current value, so the last word is the real state.
        live.value = true
        rig.adapter.deliverCurrentExternalForTesting(generation: generation)
        live.value = false
        rig.adapter.deliverCurrentExternalForTesting(generation: generation)
        rig.adapter.deliverCurrentExternalForTesting(generation: generation)  // the older "true" callback runs last
        #expect(externals(rig.events).suffix(2) == [true, false])
        #expect(externals(rig.events).last == false)
    }
}
