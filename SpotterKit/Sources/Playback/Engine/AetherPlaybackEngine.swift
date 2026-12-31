import AVFoundation
import AetherEngine
import Combine
import Foundation
import Observation

/// The production `PlaybackEngineDriving`: owns at most one concrete `AetherEngine` at a time and bridges its Combine
/// publishers into epoch-gated events. Every full load retires (stops) the previous concrete engine and creates a
/// fresh one whose sinks capture an immutable epoch, so nothing from an older lifetime can reach a successor.
@MainActor @Observable
final class AetherPlaybackEngine: PlaybackEngineDriving {
    /// One concrete engine and everything that must outlive its `stop()` until a cancelled load has unwound.
    @MainActor private final class Lifetime {
        let engine: AetherEngine
        var cancellables = Set<AnyCancellable>()
        var protection: PlaybackLogPrivacy.Protection?
        var activeLoads = 0
        var retired = false
        /// KVO on the current `AVPlayer`'s external playback flag, rebound per player and invalidated on retire.
        var externalPlayback: NSKeyValueObservation?
        /// Bumped on every rebind, so a callback queued for an earlier player can never be delivered.
        var externalGeneration = 0
        var lastExternal: Bool?
        /// Reads the CURRENT external-playback value of the bound player (nil player reads false).
        var readExternal: () -> Bool = { false }
        var observesMedia = false
        /// The policy this engine was configured with. Fixed for the lifetime: a later `applySessionPolicy`
        /// only affects the next load.
        let policy: PlaybackSessionPolicy
        var pictureTracker = PlaybackPictureSourceTracker()
        /// Last values emitted per fact group, so equal snapshots never reach the controller.
        var lastSubtitles: TrackSnapshot?
        func forgetTracks() { lastSubtitles = nil; lastAudio = nil }
        var lastAudio: TrackSnapshot?
        var lastFacts: PlaybackMediaFacts?
        var lastAirPlay: PlaybackAirPlayState?
        var lastNative: NativeSnapshot?
        var refreshPending = false

        init(engine: AetherEngine, protection: PlaybackLogPrivacy.Protection?, policy: PlaybackSessionPolicy) {
            self.policy = policy
            self.engine = engine
            self.protection = protection
        }

        /// Log-redaction registrations are kept until the cancelled load has finished unwinding.
        func releaseProtectionIfUnused() {
            guard retired, activeLoads == 0 else { return }
            protection?.release()
            protection = nil
        }
    }

    private struct TrackSnapshot: Equatable {
        let tracks: [PlaybackTrack]
        let selectedID: Int?
    }

    private struct NativeSnapshot: Equatable {
        let renditions: [PlaybackNativeRendition]
        let defaultOrdinal: Int?
        let ready: Bool
    }

    /// The currently retained concrete engine. Inside Playback only; observable so a surface rebinds after a full load.
    private(set) var surfaceEngine: AetherEngine?

    @ObservationIgnored var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)?
    @ObservationIgnored var volume: Float = 1 {
        didSet { lifetime?.engine.volume = volume }
    }

    @ObservationIgnored private let logTag: String
    @ObservationIgnored private let makeEngine: @MainActor () throws -> AetherEngine
    @ObservationIgnored private var lifetime: Lifetime?
    @ObservationIgnored private var bridge: PlaybackEngineBridge!
    @ObservationIgnored private var policy: PlaybackSessionPolicy = .standard
    /// The Picture in Picture flag the owner last set. The engine is created inside `load`, so a value set
    /// before that is applied when the engine attaches.
    @ObservationIgnored private var pictureInPictureActive = false
    /// The owner's screen-capture state, staged like the PiP flag: it survives until an engine exists and is
    /// re-applied to every engine this adapter creates, before that engine loads.
    @ObservationIgnored private var screenMirrored = false
    /// How the staged flag reaches a concrete engine (replaceable so tests can observe the real adapter path).
    @ObservationIgnored var mirrorApplier: (AetherEngine, Bool) -> Void = { $0.setScreenMirrored($1) }
    /// Whether the receiver on the audio route shows video, staged like the mirroring flag: the engine is made inside
    /// `load`, so a value set earlier is applied to every engine this adapter creates, before that engine loads.
    @ObservationIgnored private var receiverShowsVideo = false
    @ObservationIgnored var receiverApplier: (AetherEngine, Bool) -> Void = { $0.setAirPlayReceiverShowsVideo($1) }
    @ObservationIgnored private var identity = PlaybackNowPlayingIdentity(title: "Live stream", subtitle: nil)

    init(logTag: String, makeEngine: @escaping @MainActor () throws -> AetherEngine = { try AetherEngine() }) {
        self.logTag = logTag
        self.makeEngine = makeEngine
        self.bridge = PlaybackEngineBridge { [weak self] attemptID, event in
            self?.onEvent?(attemptID, event)
        }
    }

    isolated deinit { retireCurrent() }

    func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws {
        // A load cancelled before it starts (start-then-stop) must not create or load an engine.
        try Task.checkCancellation()
        retireCurrent()
        let url = candidate.channel.streamURL
        // Register the URL's secrets with log redaction before anything can use it.
        guard case .protected(let protection) = PlaybackLogPrivacy.protect(url) else { throw PlaybackProblem.unsupported }
        let engine: AetherEngine
        do { engine = try makeEngine() } catch {
            protection.release()
            throw PlaybackProblem.unsupported
        }
        let loadPolicy = policy
        let loadIdentity = identity
        let lifetime = Lifetime(engine: engine, protection: protection, policy: loadPolicy)
        let epoch = bridge.begin(attemptID: attemptID)
        configure(engine, epoch: epoch, policy: loadPolicy, identity: loadIdentity)
        subscribe(lifetime, epoch: epoch)
        self.lifetime = lifetime
        surfaceEngine = engine
        if pictureInPictureActive { engine.pictureInPictureActive = true }
        if screenMirrored { mirrorApplier(engine, true) }
        if receiverShowsVideo { receiverApplier(engine, true) }
        lifetime.activeLoads += 1
        defer {
            lifetime.activeLoads -= 1
            lifetime.releaseProtectionIfUnused()
        }
        if Task.isCancelled {
            retireCurrentIfOwned(lifetime)
            throw CancellationError()
        }

        do {
            _ = try await engine.load(
                url: url, options: loadOptions(role: role, autoplay: autoplay, policy: loadPolicy))
        } catch is CancellationError {
            retireCurrentIfOwned(lifetime)
            throw CancellationError()
        } catch {
            // A superseded or stopped load is never a media failure.
            guard bridge.isCurrent(epoch), !Task.isCancelled else {
                retireCurrentIfOwned(lifetime)
                throw CancellationError()
            }
            throw Self.problem(from: engine)
        }
        guard bridge.isCurrent(epoch), !Task.isCancelled else {
            retireCurrentIfOwned(lifetime)
            throw CancellationError()
        }
    }

    func retryLiveSourceRecovery() -> Bool { lifetime?.engine.retryLiveSourceRecovery() ?? false }
    func play() { lifetime?.engine.play() }
    func pause() { lifetime?.engine.pause() }
    func stop() { retireCurrent() }

    // MARK: Player essentials

    func applySessionPolicy(_ policy: PlaybackSessionPolicy, identity: PlaybackNowPlayingIdentity) {
        self.policy = policy
        self.identity = identity
    }

    var pictureSource: PlaybackPictureSource? {
        // Only the PiP policy publishes one: tiles and tvOS never track or publish a picture source.
        guard let lifetime, lifetime.policy == .pictureInPicture else { return nil }
        let engine = lifetime.engine
        if let layer = engine.nativePlayerLayer { return .playerLayer(layer) }
        if let source = engine.softwarePiPSource { return .sampleBuffer(source) }
        return nil
    }

    var needsForegroundVideoRestore: Bool { lifetime?.engine.needsForegroundVideoRestore ?? false }
    func setPictureInPictureActive(_ active: Bool) {
        pictureInPictureActive = active
        lifetime?.engine.pictureInPictureActive = active
    }
    func claimNowPlaying() {
        guard let lifetime, lifetime.policy == .pictureInPicture else { return }
        lifetime.engine.claimNowPlaying()
    }

    func selectSubtitleTrack(id: Int?) {
        guard let engine = lifetime?.engine else { return }
        if let id { engine.selectSubtitleTrack(index: id) } else { engine.clearSubtitle() }
    }

    func selectAudioTrack(id: Int) { lifetime?.engine.selectAudioTrack(index: id) }
    func setNativeSubtitleRendering(_ enabled: Bool) {
        guard let lifetime, lifetime.policy == .pictureInPicture else { return }
        lifetime.engine.setNativeSubtitleRendering(enabled)
    }
    func setAirPlayReceiverShowsVideo(_ shows: Bool) {
        receiverShowsVideo = shows
        if let engine = lifetime?.engine { receiverApplier(engine, shows) }
    }
    func setScreenMirrored(_ mirrored: Bool) {
        screenMirrored = mirrored
        if let engine = lifetime?.engine { mirrorApplier(engine, mirrored) }
    }

    func setVideoGravity(_ gravity: PlaybackVideoGravity) {
        lifetime?.engine.videoGravity = gravity == .fit ? .resizeAspect : .resizeAspectFill
    }

    func currentSubtitleFrame() -> PlaybackSubtitleFrame {
        guard let engine = lifetime?.engine else { return .empty }
        let lines = engine.subtitleCues.map(Self.line(from:))
        return PlaybackSubtitleFrame(
            lines: lines, sourceTime: engine.clock.sourceTime, followsPicture: engine.clock.sourceTimeFollowsPicture)
    }

    /// The load options for the current policy (exposed to the seam tests).
    func loadOptions(
        role: PlaybackOutputRole = .primary, autoplay: Bool = true, policy: PlaybackSessionPolicy? = nil
    ) -> LoadOptions {
        PlaybackLoadOptions.live(role: role, autoplay: autoplay, policy: policy ?? lifetime?.policy ?? self.policy)
    }

    /// Test seam: attaches an already-made engine exactly as `load` would, without loading anything.
    func adoptForTesting(_ engine: AetherEngine, attemptID: UUID) {
        retireCurrent()
        let lifetime = Lifetime(engine: engine, protection: nil, policy: policy)
        let epoch = bridge.begin(attemptID: attemptID)
        configure(engine, epoch: epoch, policy: policy, identity: identity)
        subscribe(lifetime, epoch: epoch)
        self.lifetime = lifetime
        surfaceEngine = engine
        if pictureInPictureActive { engine.pictureInPictureActive = true }
        if screenMirrored { mirrorApplier(engine, true) }
        if receiverShowsVideo { receiverApplier(engine, true) }
    }

    private func configure(
        _ engine: AetherEngine, epoch: UInt64, policy: PlaybackSessionPolicy, identity: PlaybackNowPlayingIdentity
    ) {
        let configuration = PlaybackEngineConfiguration.make(for: policy)
        engine.logTag = logTag
        // The host owns audio-session activation and deactivation.
        engine.rendererAudioSessionActivationEnabled = configuration.rendererAudioSessionActivationEnabled
        engine.deactivatesAudioSessionOnStop = configuration.deactivatesAudioSessionOnStop
        engine.backgroundPlaybackEnabled = configuration.backgroundPlaybackEnabled
        engine.backgroundTeardownGraceSeconds = configuration.backgroundTeardownGraceSeconds
        engine.videoGravity = .resizeAspect
        engine.maximumSubtitleOffsetSeconds = configuration.maximumSubtitleOffsetSeconds
        engine.volume = volume
        // The four Now Playing owners follow one flag; none is set under `.standard`.
        engine.ownsAudioNowPlaying = configuration.ownsNowPlaying
        engine.ownsVideoNowPlayingSession = configuration.ownsNowPlaying
        engine.ownsVideoNowPlayingCommands = configuration.ownsNowPlaying
        engine.ownsSoftwareNowPlaying = configuration.ownsNowPlaying
        guard configuration.ownsNowPlaying else { return }
        engine.setNowPlayingInfo(PlaybackNowPlayingInfo.dictionary(for: identity))
        // Every command is consumed here; the coordinator decides what each one means.
        engine.nowPlayingCommandInterceptor = { [weak self] command in
            self?.bridge.handle(
                engineEvent: .remoteCommand(PlaybackRemoteCommandMapping.map(command)), epoch: epoch)
            return true
        }
    }

    private static func line(from cue: SubtitleCue) -> PlaybackSubtitleLine {
        let content: PlaybackSubtitleLine.Content
        switch cue.body {
        case .text(let text): content = .text(text)
        case .richText(let runs): content = .text(runs.map(\.text).joined())
        case .image(let image): content = .image(image.cgImage, position: image.position)
        }
        return PlaybackSubtitleLine(id: cue.id, start: cue.startTime, end: cue.endTime, content: content)
    }

    /// Subscribes once for this concrete engine's lifetime, before its first load. Sinks capture the immutable epoch.
    private func subscribe(_ lifetime: Lifetime, epoch: UInt64) {
        let engine = lifetime.engine
        engine.$playbackPhase
            .dropFirst()  // the current value is replayed on subscription
            .sink { [weak self, weak engine] phase in
                // Combine delivers on the engine's main actor; the value is the emitted one (willSet).
                MainActor.assumeIsolated {
                    let event: PlaybackEngineEvent
                    if case .error = phase, let engine {
                        event = .failed(Self.problem(from: engine))
                    } else {
                        event = .status(PlaybackPhaseMapping.status(phase))
                    }
                    self?.bridge.handle(engineEvent: event, epoch: epoch)
                }
            }
            .store(in: &lifetime.cancellables)
        engine.liveSourceReset
            .sink { [weak self] in
                MainActor.assumeIsolated { self?.bridge.handle(engineEvent: .liveSourceReset, epoch: epoch) }
            }
            .store(in: &lifetime.cancellables)
        engine.liveResumeClamped
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.bridge.handle(engineEvent: .liveResumeClamped, epoch: epoch) }
            }
            .store(in: &lifetime.cancellables)
        // The system's caption request is subscribed once per engine lifetime, before `load` (engine contract), but
        // is only forwarded under the PiP policy; the language passes the positive grammar.
        let lifetimePolicy = lifetime.policy
        engine.systemCaptionRequest
            .sink { [weak self] request in
                MainActor.assumeIsolated {
                    guard let self, lifetimePolicy == .pictureInPicture else { return }
                    self.bridge.handle(
                        engineEvent: .systemCaptionRequest(language: PlaybackFactSanitizer.languageTag(request.language)),
                        epoch: epoch)
                }
            }
            .store(in: &lifetime.cancellables)
        // `.standard` observes no media. `.mediaReporting` gets facts and tracks; PiP source tracking, AirPlay state
        // and external-playback KVO exist only for the PiP policy.
        if lifetime.policy.reportsMedia { subscribeMedia(lifetime, epoch: epoch) }
    }

    /// Test seam: the adapter's coalesced media refresh, run now.
    func refreshMediaForTesting() { if let lifetime { refreshMedia(lifetime, epoch: bridge.epoch) } }

    /// Test seam: forgets the delivered facts, as a route change would.
    func forgetFactsForTesting() { lifetime?.lastFacts = nil }

    /// Test seam: what `.playing` does to the delivered track snapshots.
    func forgetTracksForTesting() { lifetime?.forgetTracks() }

    /// True while this lifetime watches media publishers (test seam).
    var observesMediaForTesting: Bool { lifetime?.observesMedia ?? false }

    /// Every media-related publisher schedules one coalesced refresh. `@Published` emits on willSet, so the
    /// refresh runs a main-actor turn later and reads settled values; equal snapshots are dropped per group.
    private func subscribeMedia(_ lifetime: Lifetime, epoch: UInt64) {
        lifetime.observesMedia = true
        let engine = lifetime.engine
        let triggers: [AnyPublisher<Void, Never>] = [
            engine.$subtitleTracks.map { _ in }.eraseToAnyPublisher(),
            engine.$activeSubtitleTrackIndex.map { _ in }.eraseToAnyPublisher(),
            engine.$audioTracks.map { _ in }.eraseToAnyPublisher(),
            engine.$activeAudioTrackIndex.map { _ in }.eraseToAnyPublisher(),
            engine.$sourceVideoCodecName.map { _ in }.eraseToAnyPublisher(),
            engine.$videoFormat.map { _ in }.eraseToAnyPublisher(),
            engine.$sourceVideoFormat.map { _ in }.eraseToAnyPublisher(),
            engine.$activeAudioDecoder.map { _ in }.eraseToAnyPublisher(),
            engine.$audioDelivery.map { _ in }.eraseToAnyPublisher(),
            engine.$videoRoute.map { _ in }.eraseToAnyPublisher(),
            engine.$airPlayPictureStaysLocal.map { _ in }.eraseToAnyPublisher(),
            engine.$airPlayPictureCanMoveToReceiver.map { _ in }.eraseToAnyPublisher(),
            engine.$nativeSubtitleTracks.map { _ in }.eraseToAnyPublisher(),
            engine.$nativeSubtitleDefaultOrdinal.map { _ in }.eraseToAnyPublisher(),
            engine.$nativeSubtitleRenditionAvailable.map { _ in }.eraseToAnyPublisher(),
            engine.$softwarePiPSource.map { _ in }.eraseToAnyPublisher(),
            engine.$currentAVPlayer.map { _ in }.eraseToAnyPublisher(),
            engine.$playbackPhase.map { _ in }.eraseToAnyPublisher(),
        ]
        // `.playing` is delivered inline while the track refresh is queued, so the controller can see `.playing`
        // before the settled lists. Forget the delivered track snapshots on `.playing`: the queued refresh then
        // sends the settled lists AFTER it, which is what lets an empty list count as authoritative.
        engine.$playbackPhase
            .sink { [weak lifetime] phase in
                MainActor.assumeIsolated { if PlaybackPhaseMapping.status(phase) == .playing { lifetime?.forgetTracks() } }
            }
            .store(in: &lifetime.cancellables)
        Publishers.MergeMany(triggers)
            .sink { [weak self, weak lifetime] in
                MainActor.assumeIsolated {
                    guard let self, let lifetime, !lifetime.refreshPending else { return }
                    lifetime.refreshPending = true
                    Task { @MainActor [weak self, weak lifetime] in
                        guard let self, let lifetime else { return }
                        lifetime.refreshPending = false
                        self.refreshMedia(lifetime, epoch: epoch)
                    }
                }
            }
            .store(in: &lifetime.cancellables)
        guard lifetime.policy == .pictureInPicture else { return }
        engine.$currentAVPlayer
            .sink { [weak self, weak lifetime] player in
                MainActor.assumeIsolated {
                    guard let self, let lifetime else { return }
                    self.bindExternalPlayback(player, lifetime: lifetime, epoch: epoch)
                }
            }
            .store(in: &lifetime.cancellables)
    }

    private func bindExternalPlayback(_ player: AVPlayer?, lifetime: Lifetime, epoch: UInt64) {
        lifetime.externalPlayback?.invalidate()
        lifetime.externalPlayback = nil
        lifetime.externalGeneration += 1
        let generation = lifetime.externalGeneration
        lifetime.readExternal = { [weak player] in player?.isExternalPlaybackActive ?? false }
        guard let player else {
            deliverExternal(false, generation: generation, lifetime: lifetime, epoch: epoch)
            return
        }
        lifetime.externalPlayback = player.observe(\.isExternalPlaybackActive, options: [.initial, .new]) {
            [weak self, weak lifetime] _, _ in
            // The flag is re-read after the actor hop, so same-binding callbacks that arrive out of order still
            // deliver the player's current value.
            Task { @MainActor [weak self, weak lifetime] in
                guard let self, let lifetime else { return }
                self.handleExternalCallback(generation: generation, lifetime: lifetime, epoch: epoch)
            }
        }
    }

    /// The one handler for a KVO callback's main-actor hop. The binding generation is checked BEFORE the live
    /// value is read, so a callback from a replaced binding never touches the new state at all.
    private func handleExternalCallback(generation: Int, lifetime: Lifetime, epoch: UInt64) {
        guard lifetime.externalGeneration == generation else { return }
        deliverExternal(lifetime.readExternal(), generation: generation, lifetime: lifetime, epoch: epoch)
    }

    /// Delivers an external-playback value only if it belongs to the current binding and changes the last value.
    private func deliverExternal(_ active: Bool, generation: Int, lifetime: Lifetime, epoch: UInt64) {
        guard lifetime.externalGeneration == generation, lifetime.lastExternal != active else { return }
        lifetime.lastExternal = active
        bridge.handle(engineEvent: .externalVideo(active), epoch: epoch)
    }

    /// Test seam: rebinds as a `$currentAVPlayer` change would and returns the new binding generation.
    /// `read` replaces the bound player's live value so ordering can be scripted.
    func bindExternalPlaybackForTesting(_ player: AVPlayer?, read: (() -> Bool)? = nil) -> Int {
        guard let lifetime else { return -1 }
        bindExternalPlayback(player, lifetime: lifetime, epoch: bridge.epoch)
        if let read { lifetime.readExternal = read }
        return lifetime.externalGeneration
    }

    /// Test seam: a KVO callback's main-actor hop for `generation`, through the production handler.
    func deliverCurrentExternalForTesting(generation: Int) {
        guard let lifetime else { return }
        handleExternalCallback(generation: generation, lifetime: lifetime, epoch: bridge.epoch)
    }

    private func refreshMedia(_ lifetime: Lifetime, epoch: UInt64) {
        guard bridge.isCurrent(epoch), self.lifetime === lifetime else { return }
        let engine = lifetime.engine

        // Facts first: the route a snapshot belongs to must be current before its track lists are delivered.
        let delivery = Self.delivery(from: engine.audioDelivery)
        let facts = PlaybackMediaFacts(
            videoCodec: PlaybackFactSanitizer.codec(engine.sourceVideoCodecName),
            codedWidth: Int(engine.sourceVideoWidth), codedHeight: Int(engine.sourceVideoHeight),
            pixelAspectRatio: Double(engine.sourceVideoPixelAspectRatio),
            presentedFormat: Self.format(from: engine.videoFormat),
            sourceFormat: Self.format(from: engine.sourceVideoFormat),
            audioDecoderLabel: PlaybackFactSanitizer.decoderLabel(engine.activeAudioDecoder),
            audioDelivery: delivery, route: Self.route(from: engine.videoRoute))
        if facts != lifetime.lastFacts {
            // A route-only change re-sends the audio list too: route and list are delivered together.
            if facts.route != lifetime.lastFacts?.route { lifetime.lastAudio = nil }
            lifetime.lastFacts = facts
            bridge.handle(engineEvent: .mediaFacts(facts), epoch: epoch)
        }
        let subtitles = TrackSnapshot(
            tracks: engine.subtitleTracks.map(Self.track(from:)), selectedID: engine.activeSubtitleTrackIndex)
        if subtitles != lifetime.lastSubtitles {
            lifetime.lastSubtitles = subtitles
            bridge.handle(engineEvent: .subtitleTracks(subtitles.tracks, selectedID: subtitles.selectedID), epoch: epoch)
        }
        let audio = TrackSnapshot(
            tracks: engine.audioTracks.map(Self.track(from:)), selectedID: engine.activeAudioTrackIndex)
        if audio != lifetime.lastAudio {
            lifetime.lastAudio = audio
            bridge.handle(engineEvent: .audioTracks(audio.tracks, selectedID: audio.selectedID), epoch: epoch)
        }
        guard lifetime.policy == .pictureInPicture else { return }
        let airPlay = PlaybackAirPlayState(
            pictureStaysLocal: engine.airPlayPictureStaysLocal,
            pictureCanMoveToReceiver: engine.airPlayPictureCanMoveToReceiver)
        if airPlay != lifetime.lastAirPlay {
            lifetime.lastAirPlay = airPlay
            bridge.handle(engineEvent: .airPlay(airPlay), epoch: epoch)
        }
        let native = NativeSnapshot(
            renditions: engine.nativeSubtitleTracks.map {
                PlaybackNativeRendition(ordinal: $0.ordinal, language: $0.language)
            },
            defaultOrdinal: engine.nativeSubtitleDefaultOrdinal, ready: engine.nativeSubtitleRenditionAvailable)
        if native != lifetime.lastNative {
            lifetime.lastNative = native
            bridge.handle(
                engineEvent: .nativeSubtitles(
                    renditions: native.renditions, defaultOrdinal: native.defaultOrdinal, ready: native.ready),
                epoch: epoch)
        }
        // `nativePlayerLayer` is not published, so it is re-read on every refresh.
        if lifetime.pictureTracker.update(native: engine.nativePlayerLayer, software: engine.softwarePiPSource) {
            bridge.handle(engineEvent: .pictureSourceChanged, epoch: epoch)
        }
    }

    private static func track(from info: TrackInfo) -> PlaybackTrack {
        // `name` is dropped on purpose: it can carry anything.
        PlaybackTrack.sanitized(
            id: info.id, rawLanguage: info.language, rawCodec: info.codec, channels: info.channels,
            isDefault: info.isDefault, isForced: info.isForced, isHearingImpaired: info.isHearingImpaired,
            isNativelyRendered: info.isNativelyRenderedSubtitle)
    }

    private static func format(from format: VideoFormat?) -> PlaybackVideoFormat? {
        guard let format else { return nil }
        switch format {
        case .sdr: return .sdr
        case .hdr10: return .hdr10
        case .hdr10Plus: return .hdr10Plus
        case .dolbyVision: return .dolbyVision
        case .hlg: return .hlg
        default: return nil
        }
    }

    private static func delivery(from delivery: AudioDelivery) -> PlaybackAudioDelivery {
        switch delivery {
        case .none: .none
        case .noAudioInSource: .noAudioInSource
        case .streamCopy: .streamCopy
        case .bridged: .bridged
        case .decoded: .decoded
        case .droppedNoPipeline: .droppedNoPipeline
        case .playerManaged: .playerManaged
        @unknown default: .none
        }
    }

    private static func route(from route: VideoRoute) -> PlaybackVideoRoute {
        switch route {
        case .none: .none
        case .remoteBypass: .remoteBypass
        case .loopback: .loopback
        case .software: .software
        case .audio: .audio
        @unknown default: .none
        }
    }

    /// A cancelled load retires its own lifetime, but never a successor's.
    private func retireCurrentIfOwned(_ owner: Lifetime) {
        if lifetime === owner { retireCurrent() }
    }

    private func retireCurrent() {
        bridge.invalidate()
        guard let retiring = lifetime else { return }
        lifetime = nil
        surfaceEngine = nil
        retiring.cancellables.removeAll()
        retiring.externalPlayback?.invalidate()
        retiring.externalPlayback = nil
        retiring.engine.stop()
        retiring.retired = true
        retiring.releaseProtectionIfUnused()
    }

    private static func problem(from engine: AetherEngine) -> PlaybackProblem {
        let info = engine.errorInfo
        return PlaybackProblem.fromEngine(kindRawValue: info?.kind.rawValue, underlyingCode: info?.underlyingCode)
    }
}
