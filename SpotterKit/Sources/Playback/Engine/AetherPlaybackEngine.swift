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

        init(engine: AetherEngine, protection: PlaybackLogPrivacy.Protection) {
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
        configure(engine)
        let lifetime = Lifetime(engine: engine, protection: protection)
        let epoch = bridge.begin(attemptID: attemptID)
        subscribe(lifetime, epoch: epoch)
        self.lifetime = lifetime
        surfaceEngine = engine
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
            _ = try await engine.load(url: url, options: PlaybackLoadOptions.live(role: role, autoplay: autoplay))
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

    private func configure(_ engine: AetherEngine) {
        engine.logTag = logTag
        // The host owns audio-session activation and deactivation.
        engine.rendererAudioSessionActivationEnabled = false
        engine.deactivatesAudioSessionOnStop = false
        engine.backgroundPlaybackEnabled = false
        engine.backgroundTeardownGraceSeconds = 0
        engine.videoGravity = .resizeAspect
        engine.maximumSubtitleOffsetSeconds = 0
        engine.volume = volume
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
        retiring.engine.stop()
        retiring.retired = true
        retiring.releaseProtectionIfUnused()
    }

    private static func problem(from engine: AetherEngine) -> PlaybackProblem {
        let info = engine.errorInfo
        return PlaybackProblem.fromEngine(kindRawValue: info?.kind.rawValue, underlyingCode: info?.underlyingCode)
    }
}
