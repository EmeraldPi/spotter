import AetherEngine
import Foundation
import Observation

/// Owns one stream's engine and exposes Observation state. Views render controllers; they never create or start
/// an engine. A controller is lazy: nothing is created until it is started, and every stop releases the engine.
@MainActor @Observable
public final class PlaybackController: Identifiable {
    public let id = UUID()
    public private(set) var request: PlaybackRequest
    public private(set) var status: PlaybackStatus = .idle
    public private(set) var problem: PlaybackProblem?
    public private(set) var notice: String?
    public private(set) var wantsToPlay = true
    public private(set) var isMuted = false
    /// A finalized refusal, exhaustion, end or source invalidation, not a transient error handed to recovery.
    public private(set) var isTerminal = false

    public var currentCandidate: PlaybackCandidate { request.queue.current }
    public var hasNextStream: Bool { request.queue.next() != nil }

    @ObservationIgnored private let engineFactory: @MainActor (String) throws -> any PlaybackEngineDriving
    private var observedDriver: (any PlaybackEngineDriving)?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var attemptID: UUID?
    @ObservationIgnored private var activeRole: PlaybackOutputRole?
    @ObservationIgnored private var volume: Float = 1

    /// The concrete engine for rendering, when the production adapter holds one. Fakes yield nil.
    var surfaceEngine: AetherEngine? { (observedDriver as? AetherPlaybackEngine)?.surfaceEngine }

    /// True while a non-production driver is attached, so the surface can say it is a demo preview.
    var usesPreviewDriver: Bool {
        guard let observedDriver else { return false }
        return !(observedDriver is AetherPlaybackEngine)
    }

    /// `engineFactory` receives an opaque log tag. Nil uses the production AetherEngine adapter.
    public init(
        request: PlaybackRequest,
        engineFactory: (@MainActor (String) throws -> any PlaybackEngineDriving)? = nil
    ) {
        self.request = request
        self.engineFactory = engineFactory ?? { tag in AetherPlaybackEngine(logTag: tag) }
    }

    isolated deinit {
        loadTask?.cancel()
        observedDriver?.onEvent = nil
        observedDriver?.stop()
    }

    // MARK: Commands

    /// Explicit start: establishes play intent and loads the current stream with a fresh engine.
    public func start(role: PlaybackOutputRole) {
        wantsToPlay = true
        beginLoad(role: role)
    }

    public func play() {
        wantsToPlay = true
        observedDriver?.play()
    }

    public func pause() {
        wantsToPlay = false
        observedDriver?.pause()
    }

    public func setVolume(_ newVolume: Float) {
        volume = newVolume
        isMuted = newVolume <= 0
        observedDriver?.volume = newVolume
    }

    /// Synchronously stops and releases the engine, keeping intent and request. Terminal UI is retained.
    public func suspend() {
        releaseEngine()
        if status != .failed && status != .ended { status = .paused }
        notice = nil
    }

    /// Reloads after a suspension, only if play is still wanted. An unchanged active role is a no-op.
    public func resume(role: PlaybackOutputRole) {
        guard wantsToPlay, !isTerminal, status != .ended, status != .failed else { return }
        if observedDriver != nil && activeRole == role { return }
        beginLoad(role: role)
    }

    /// Synchronously stops and releases the engine and clears play intent. Idempotent.
    public func stop() {
        releaseEngine()
        wantsToPlay = false
        status = .idle
        problem = nil
        notice = nil
        isTerminal = false
    }

    // MARK: Loading

    private func beginLoad(role: PlaybackOutputRole) {
        releaseEngine()
        problem = nil
        notice = nil
        isTerminal = false
        activeRole = role
        let attempt = UUID()
        attemptID = attempt

        let newDriver: any PlaybackEngineDriving
        do {
            newDriver = try engineFactory("pb-\(id.uuidString.prefix(8))")
        } catch {
            finish(with: .unsupported)
            return
        }
        // Subscribe before load; volume is applied before autoplay can begin.
        newDriver.onEvent = { [weak self] attemptID, event in self?.receive(event, attempt: attemptID) }
        newDriver.volume = isMuted ? 0 : volume
        observedDriver = newDriver
        status = .loading

        let candidate = currentCandidate
        let autoplay = wantsToPlay
        loadTask = Task { [weak self, newDriver] in
            do {
                try await newDriver.load(candidate, role: role, autoplay: autoplay, attemptID: attempt)
            } catch is CancellationError {
                return
            } catch {
                self?.loadFailed(error, attempt: attempt)
                return
            }
            self?.loadSucceeded(attempt: attempt)
        }
    }

    private func loadSucceeded(attempt: UUID) {
        guard attempt == attemptID, let observedDriver else { return }
        if !wantsToPlay { observedDriver.pause() }
    }

    private func loadFailed(_ error: any Error, attempt: UUID) {
        guard attempt == attemptID, observedDriver != nil, !isFinished else { return }
        finish(with: (error as? PlaybackProblem) ?? .unsupported)
    }

    private func receive(_ event: PlaybackEngineEvent, attempt: UUID) {
        guard attempt == attemptID, observedDriver != nil else { return }
        switch event {
        case .status(let newStatus):
            guard !isFinished else { return }
            if newStatus == .ended {
                finishEnded()
            } else if newStatus == .failed {
                finish(with: .unsupported)
            } else {
                status = newStatus
            }
        case .failed(let newProblem):
            guard !isFinished else { return }
            finish(with: newProblem)
        case .liveSourceReset, .liveResumeClamped:
            break  // bounded recovery and notices arrive with Task 3
        }
    }

    private var isFinished: Bool { status == .failed || status == .ended }

    private func finish(with newProblem: PlaybackProblem) {
        // Mark recovery state before publishing the failure.
        isTerminal = !newProblem.isAutomaticallyRecoverable
        releaseEngine()
        problem = newProblem
        status = .failed
        wantsToPlay = wantsToPlay && !isTerminal
    }

    private func finishEnded() {
        isTerminal = true
        releaseEngine()
        status = .ended
        wantsToPlay = false
    }

    /// Cancels any load, invalidates the attempt, then stops and releases the engine exactly once.
    private func releaseEngine() {
        loadTask?.cancel()
        loadTask = nil
        attemptID = nil
        guard let old = observedDriver else { return }
        observedDriver = nil
        old.onEvent = nil
        old.stop()
    }
}
