import AetherEngine
import Foundation
import Testing
@testable import Playback

/// The real adapter with a real (never loaded) engine: only configuration and event plumbing are exercised.
@MainActor
struct AetherPlaybackEngineSeamTests {
    private let identity = PlaybackNowPlayingIdentity(title: "Game", subtitle: nil)

    private func adopted(policy: PlaybackSessionPolicy) throws -> (AetherPlaybackEngine, AetherEngine, Events) {
        let adapter = AetherPlaybackEngine(logTag: "seam")
        let events = Events()
        adapter.onEvent = { _, event in events.received.append(event) }
        adapter.applySessionPolicy(policy, identity: identity)
        let engine = try AetherEngine()
        adapter.adoptForTesting(engine, attemptID: UUID())
        events.adapter = adapter
        return (adapter, engine, events)
    }

    /// Keeps the adapter alive for the test: the engine's hooks hold it weakly.
    @MainActor private final class Events {
        var received: [PlaybackEngineEvent] = []
        var adapter: AetherPlaybackEngine?
    }

    @Test func standardConfigureLeavesEngineAsToday() throws {
        let (adapter, engine, _) = try adopted(policy: .standard)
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
        #expect(adapter.loadOptions() == PlaybackLoadOptions.live(role: .primary, autoplay: true))
    }

    @Test func pictureInPictureConfigureOwnsNowPlaying() throws {
        let (adapter, engine, _) = try adopted(policy: .pictureInPicture)
        #expect(engine.backgroundPlaybackEnabled)
        #expect(engine.backgroundTeardownGraceSeconds == 15)
        #expect(!engine.rendererAudioSessionActivationEnabled)
        #expect(!engine.deactivatesAudioSessionOnStop)
        #expect(engine.ownsAudioNowPlaying)
        #expect(engine.ownsVideoNowPlayingSession)
        #expect(engine.ownsVideoNowPlayingCommands)
        #expect(engine.ownsSoftwareNowPlaying)
        #expect(engine.nowPlayingCommandInterceptor != nil)
        #expect(adapter.loadOptions().prepareNativeSubtitles)
        #expect(!adapter.loadOptions().eagerNativeSubtitleReaders)
    }

    @Test func interceptorMapsEveryCommandAndConsumes() throws {
        let (_, engine, events) = try adopted(policy: .pictureInPicture)
        let commands: [NowPlayingRemoteCommand] = [
            .play, .pause, .togglePlayPause, .skip(seconds: 10), .skip(seconds: -10), .changePosition(to: 3),
            .nextTrack, .previousTrack,
        ]
        for command in commands {
            events.received.removeAll()
            #expect(engine.nowPlayingCommandInterceptor?(command) == true)
            guard case .remoteCommand(let mapped)? = events.received.last, events.received.count == 1 else {
                Issue.record("expected exactly one remoteCommand for \(command)")
                continue
            }
            #expect(mapped == PlaybackRemoteCommandMapping.map(command))
        }
    }

    @Test func systemCaptionRequestIsDroppedUnderStandard() throws {
        let (_, standardEngine, standardEvents) = try adopted(policy: .standard)
        standardEngine.systemCaptionRequest.send(SystemCaptionRequest(language: "en"))
        #expect(!standardEvents.received.contains { if case .systemCaptionRequest = $0 { true } else { false } })

        let (_, pipEngine, pipEvents) = try adopted(policy: .pictureInPicture)
        pipEngine.systemCaptionRequest.send(SystemCaptionRequest(language: "en"))
        let captionEvents = pipEvents.received.filter { if case .systemCaptionRequest = $0 { true } else { false } }
        #expect(captionEvents.count == 1)
        if case .systemCaptionRequest(let language)? = captionEvents.first { #expect(language == "en") }
    }

    @Test func hostileCaptionLanguageIsSanitized() throws {
        let (_, engine, events) = try adopted(policy: .pictureInPicture)
        engine.systemCaptionRequest.send(SystemCaptionRequest(language: "en\nhttp://u:p@h"))
        if case .systemCaptionRequest(let language)? = events.received.last { #expect(language == nil) }
    }
}
