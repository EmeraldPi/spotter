import AetherEngine
import Foundation
import Observation
import SpotterModels

/// Owns one stream's engine and exposes Observation state. Views render controllers; they never create or start
/// an engine. A controller is lazy: nothing is created until it is started, and every stop releases the engine.
///
/// Live recovery is bounded: one recovery task per episode, four spent attempts delayed 1/2/4/8 s, at most one
/// retained `retryLiveSourceRecovery()` per episode, and 45 s of observation for a new nonmoving → playing edge.
/// Owners should call `stop()` before releasing a controller; a running recovery task keeps it alive until it ends.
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
    private var isRecovering = false

    // Media state reduced from engine events (player essentials). All guarded: equal writes are skipped.
    public private(set) var subtitleTracks: [PlaybackTrack] = []
    public private(set) var audioTracks: [PlaybackTrack] = []
    public private(set) var selectedSubtitleID: Int?
    public private(set) var selectedAudioID: Int?
    public private(set) var mediaFacts: PlaybackMediaFacts = .unknown
    public private(set) var airPlay: PlaybackAirPlayState = .none
    public private(set) var isExternalVideoActive = false
    public private(set) var nativeRenditions: [PlaybackNativeRendition] = []
    public private(set) var nativeDefaultOrdinal: Int?
    public private(set) var isNativeSubtitleReady = false
    /// Bumped whenever the engine reports a new picture source object (nil → native, native → software, …).
    public private(set) var pictureSourceRevision = 0
    /// Whether the last `.pictureSourceChanged` left a source present; the release path advances the revision
    /// once when that source is lost with the driver.
    @ObservationIgnored private var reportedPictureSource = false
    /// What a PiP controller can be built around right now, read from the attached driver.
    public var pictureSource: PlaybackPictureSource? { observedDriver?.pictureSource }
    /// The policy the next engine is configured with. Set by the owner before `start`; `.standard` is today's behaviour.
    @ObservationIgnored public var sessionPolicy: PlaybackSessionPolicy = .standard

    /// True while the app's Picture in Picture window shows this stream. Set by the owner from the system callbacks;
    /// cleared by the controller the moment the engine that feeds it is released.
    public private(set) var isPictureInPictureActive = false
    /// Told synchronously, inside `releaseEngine()` and before any await, that the picture source behind an active
    /// Picture in Picture window is gone (engine released, or its source replaced). The owner decides at once
    /// whether anything may keep running, so no replacement engine can start in a context that forbids it.
    @ObservationIgnored public var onPictureInPictureSourceLost: (@MainActor () -> Void)?
    /// Consulted before every engine this controller creates. False means a replacement may not be built now
    /// (e.g. the app is backgrounded without Picture in Picture): the controller suspends instead.
    @ObservationIgnored public var replacementGate: (@MainActor () -> Bool)?
    /// True after the stream was released in a context that must not silently restart (a background recovery
    /// that lost its picture source, or a video item the policy released). Only an explicit Play, Retry or Next
    /// reloads it; the foreground resume path does not.
    @ObservationIgnored public private(set) var isAwaitingExplicitPlay = false
    /// Receives interceptor commands and reconciler output (a Picture in Picture window's own play/pause). The
    /// controller never acts on them itself; the owner routes them to its single transport path.
    @ObservationIgnored public var onRemoteCommand: (@MainActor (PlaybackRemoteCommand) -> Void)?
    @ObservationIgnored private var reconciler = PlaybackTransportReconciler()
    /// The last value the owner reported through `setScreenMirrored(_:)`; a fresh engine starts from it.
    @ObservationIgnored private var isScreenMirrored = false
    /// Play intent was recorded while Picture in Picture kept the engine but audio was not active; the driver is
    /// not told to play until `resumeTransport()`.
    @ObservationIgnored private var isTransportHeld = false
    /// Counts owner suspensions so a release can tell that its source-loss callback suspended the controller.
    @ObservationIgnored private var suspensionCount = 0
    /// Captured by `releaseEngine()` before the driver is detached: the released engine reported that the
    /// background policy dropped its video item, so a foreground return must not silently reload.
    @ObservationIgnored private var videoRestoreRequired = false
    /// True while the source-loss callback runs inside `releaseEngine()`. The owner's reaction must not load
    /// anything on this controller: a stop, a suspend or a replacement is already in progress.
    @ObservationIgnored private var isReportingLoss = false

    public var currentCandidate: PlaybackCandidate { request.queue.current }
    public var hasNextStream: Bool { request.queue.next() != nil }
    /// False after a reconciliation found the current channel removed or its source disabled: the stream cannot be
    /// loaded, retried or resumed. Only an explicit Next to a valid successor clears it.
    public private(set) var canStartCurrentCandidate = true
    /// The current and remaining channels, for building a requested-ID lookup.
    public var requestedChannelIDs: Set<ChannelID> { Set(request.queue.remainingCandidates.map(\.id)) }
    /// True while an engine is attached or a recovery episode owns the reload, i.e. the stream is not stopped.
    public var isLoaded: Bool { observedDriver != nil || isRecovering }
    /// The volume last requested by the owner (before mute is applied by the engine).
    public var currentVolume: Float { volume }

    /// "Reconnecting…" while a recovery is running and the stream is not yet moving; otherwise nil.
    public var recoveryMessage: String? {
        isRecovering && status != .playing ? PlaybackRecoveryPolicy.reconnectingMessage : nil
    }

    @ObservationIgnored private let engineFactory: @MainActor (String) throws -> any PlaybackEngineDriving
    @ObservationIgnored private let timing: PlaybackTiming
    private var observedDriver: (any PlaybackEngineDriving)?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var rungLoad: Task<Result<Void, any Error>, Never>?
    @ObservationIgnored private var attemptID: UUID?
    /// The role this controller loads (or will load) with. `resume(role:)` records it even when nothing loads, so a
    /// later Retry/Next/Play always uses the current desired role.
    @ObservationIgnored public private(set) var activeRole: PlaybackOutputRole?
    /// Told after user- or engine-driven changes to play intent or terminal state, never after owner calls such as
    /// `start`, `resume`, `suspend`, `stop` or `setVolume`. A multiview session uses it to migrate audio.
    @ObservationIgnored public var onAvailabilityChange: (@MainActor () -> Void)?
    /// Set by a `MultiviewSession` that owns this controller. While true the public engine-changing commands
    /// (`start`, `resume`, `suspend`, `stop`, `setVolume`) are ignored so nothing outside the session can load a
    /// hidden engine, double audio or skip survivor promotion; the session uses the `owner…` variants.
    @ObservationIgnored var isSessionManaged = false
    /// Consulted by user-driven loads (`play`, `retry`, `tryNextStream`) on a managed controller: the role the
    /// session currently allows, or nil when the tile may not load now (hidden, inactive, source unavailable).
    @ObservationIgnored var loadPolicy: (@MainActor () -> PlaybackOutputRole?)?
    /// Answers whether platform audio is active right now. While it says no, play/retry/next never touch an
    /// engine: they record intent and tell the owner, whose demand path activates audio and then resumes.
    @ObservationIgnored public var audioGate: (@MainActor () -> Bool)?
    @ObservationIgnored private var volume: Float = 1

    // Recovery episode state.
    @ObservationIgnored private var recoveryTask: Task<Void, Never>?
    @ObservationIgnored private var recoveryToken: UUID?
    @ObservationIgnored private(set) var recoveryAttemptsSpent = 0
    @ObservationIgnored private(set) var hasSpentRetainedRetry = false
    /// True after pause/suspend dropped the engine mid-outage; only an explicit Play may reload it.
    @ObservationIgnored private var sessionInvalidated = false
    @ObservationIgnored private var movingEpoch = 0
    @ObservationIgnored private var motionWaiter: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var motionWaitID = 0
    @ObservationIgnored private var motionTimeout: Task<Void, Never>?
    @ObservationIgnored private var healthyTask: Task<Void, Never>?
    @ObservationIgnored private var healthyGeneration = 0
    @ObservationIgnored private var healthySince: Duration = .zero
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var noticeGeneration = 0

    private enum RecoveryTrigger { case reset, error }
    private enum RungOutcome { case moving, transient, terminal, cancelled }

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
        engineFactory: (@MainActor (String) throws -> any PlaybackEngineDriving)? = nil,
        timing: PlaybackTiming = .live
    ) {
        self.request = request
        self.engineFactory = engineFactory ?? { tag in AetherPlaybackEngine(logTag: tag) }
        self.timing = timing
    }

    isolated deinit {
        loadTask?.cancel()
        rungLoad?.cancel()
        recoveryTask?.cancel()
        healthyTask?.cancel()
        noticeTask?.cancel()
        motionTimeout?.cancel()
        observedDriver?.onEvent = nil
        observedDriver?.stop()
    }

    // MARK: Commands

    /// Explicit start: establishes play intent and loads the current stream with a fresh engine.
    public func start(role: PlaybackOutputRole) {
        guard !isSessionManaged else { return }
        wantsToPlay = true
        beginLoad(role: role)
    }

    /// Updates future URL inputs and prunes unavailable successors without reordering or resetting the cursor. An
    /// unavailable current remains a display snapshot but synchronously cancels/stops, finalizes `.sourceUnavailable`
    /// and cannot load or Retry. `completeSources` are the sources with a validated, nonempty snapshot; an omitted
    /// source is unknown and never proves removal.
    public func reconcile(
        channelsByID: [ChannelID: Channel], enabledSources: Set<SourceID>, completeSources: Set<SourceID>
    ) {
        var queue = request.queue
        let currentAvailable = queue.reconcile(
            channelsByID: channelsByID, enabledSources: enabledSources, completeSources: completeSources)
        request.queue = queue
        guard !currentAvailable, canStartCurrentCandidate else { return }
        canStartCurrentCandidate = false
        cancelRecovery()
        resetEpisode()
        finish(with: .sourceUnavailable)
    }

    /// Explicit Play. Never revives a terminal stream; reloads only a session that an outage invalidated.
    public func play() {
        guard !isTerminal, canStartCurrentCandidate, let role = permittedLoadRole() else { return }  // a managed tile asks the session first
        defer { onAvailabilityChange?() }
        wantsToPlay = true
        isAwaitingExplicitPlay = false
        if observedDriver != nil {
            if audioGate?() ?? true {
                isTransportHeld = false
                reconciler.expect(true)
                observedDriver?.play()
            } else if isPictureInPictureActive {
                // The window keeps the engine; reloading would end it. The owner activates audio, then resumes.
                isTransportHeld = true
            } else {
                deferLoad(role: role)  // a fresh live load follows audio activation
            }
        } else if sessionInvalidated {
            beginUserLoad(role: role)
        }
    }

    /// Completes a Play that was held for audio while Picture in Picture kept the engine: tells the driver to play
    /// once, and only if the intent still stands and audio is active now. Otherwise a no-op.
    public func resumeTransport() {
        guard isTransportHeld, wantsToPlay, !isTerminal, audioGate?() ?? true, let driver = observedDriver else { return }
        isTransportHeld = false
        reconciler.expect(true)
        driver.play()
    }

    /// Moves the picture to the AirPlay receiver. Only while the engine says the picture can move; the engine
    /// reloads internally, so this is not a Spotter load (gravity and the engine instance are kept).
    public func showVideoOnReceiver() {
        guard airPlay.pictureCanMoveToReceiver else { return }
        observedDriver?.setAirPlayReceiverShowsVideo(true)
    }

    /// Whether the screen is captured or mirrored (OD3: a recording reads as mirrored too). Stored, applied to
    /// the attached engine at once and re-applied to every engine this controller creates, before its load.
    public func setScreenMirrored(_ mirrored: Bool) {
        guard mirrored != isScreenMirrored else { return }
        isScreenMirrored = mirrored
        observedDriver?.setScreenMirrored(mirrored)
    }

    /// Re-asserts this stream as the system's Now Playing item. Only the Picture in Picture policy owns it.
    public func claimNowPlaying() {
        guard sessionPolicy == .pictureInPicture else { return }
        observedDriver?.claimNowPlaying()
    }

    public func pause() {
        defer { onAvailabilityChange?() }
        wantsToPlay = false
        isTransportHeld = false
        cancelHealthy()
        if isRecovering {
            cancelRecovery()
            releaseEngine()
            sessionInvalidated = true
            status = .paused
            return
        }
        if let driver = observedDriver {
            reconciler.expect(false)
            driver.pause()
        }
    }

    public func setVolume(_ newVolume: Float) {
        guard !isSessionManaged else { return }
        ownerSetVolume(newVolume)
    }

    func ownerSetVolume(_ newVolume: Float) {
        volume = newVolume
        isMuted = newVolume <= 0
        observedDriver?.volume = newVolume
    }

    /// Explicit Retry: a fresh load of the current stream with a new episode and new play intent.
    public func retry() {
        guard canStartCurrentCandidate, let role = permittedLoadRole() else { return }
        wantsToPlay = true
        isAwaitingExplicitPlay = false  // an explicit action ends the hold before the audio-gated path runs
        beginUserLoad(role: role)
        onAvailabilityChange?()
    }

    /// Moves to the next non-excluded candidate and loads it with a fresh episode. False leaves everything unchanged.
    @discardableResult
    public func tryNextStream(excluding: Set<ChannelID> = []) -> Bool {
        guard let role = permittedLoadRole(), request.queue.advance(excluding: excluding) else { return false }
        canStartCurrentCandidate = true
        wantsToPlay = true
        isAwaitingExplicitPlay = false
        beginUserLoad(role: role)
        onAvailabilityChange?()
        return true
    }

    /// Synchronously stops and releases the engine, keeping intent and request. Terminal UI is retained.
    public func suspend() {
        guard !isSessionManaged else { return }
        ownerSuspend()
    }

    func ownerSuspend() {
        suspensionCount += 1
        cancelRecovery()
        cancelHealthy()
        clearNotice()
        releaseEngine()
        if status != .failed && status != .ended { status = .paused }
    }

    /// Records the desired role (even when stopped or terminal), then reloads after a suspension, only if play is
    /// still wanted. An unchanged active role is a no-op; a changed role on a live engine reloads it.
    public func resume(role: PlaybackOutputRole) {
        guard !isSessionManaged else { return }
        ownerResume(role: role)
    }

    /// Records a desired role without loading anything (hidden or ineligible tiles must not keep a stale role).
    func recordDesiredRole(_ role: PlaybackOutputRole) { activeRole = role }

    private func permittedLoadRole() -> PlaybackOutputRole? {
        guard isSessionManaged else { return activeRole ?? .primary }
        return loadPolicy?()
    }

    func ownerResume(role: PlaybackOutputRole) {
        let previousRole = activeRole
        activeRole = role
        guard wantsToPlay, !isTerminal, status != .ended, status != .failed, recoveryTask == nil,
            !isAwaitingExplicitPlay, !isReportingLoss
        else { return }
        if observedDriver != nil && previousRole == role { return }
        beginLoad(role: role)
    }

    /// Synchronously stops and releases the engine and clears play intent. Idempotent.
    public func stop() {
        guard !isSessionManaged else { return }
        ownerStop()
    }

    func ownerStop() {
        cancelRecovery()
        resetEpisode()
        clearNotice()
        releaseEngine()
        sessionInvalidated = false
        isAwaitingExplicitPlay = false
        videoRestoreRequired = false
        wantsToPlay = false
        status = .idle
        problem = nil
        isTerminal = false
    }

    // MARK: Loading

    private func beginUserLoad(role: PlaybackOutputRole) {
        if audioGate?() ?? true { beginLoad(role: role) } else { deferLoad(role: role) }
    }

    /// Releases any engine and leaves the stream wanted but unloaded; the owner resumes it once audio is active.
    private func deferLoad(role: PlaybackOutputRole) {
        cancelRecovery()
        resetEpisode()
        releaseEngine()
        problem = nil
        isTerminal = false
        activeRole = role
        sessionInvalidated = true
        status = .paused
    }

    /// A user-initiated load: supersedes any recovery and starts a new episode.
    private func beginLoad(role: PlaybackOutputRole) {
        guard canStartCurrentCandidate else { return }
        cancelRecovery()
        resetEpisode()
        sessionInvalidated = false
        isAwaitingExplicitPlay = false
        videoRestoreRequired = false
        guard let (newDriver, attempt) = installEngine(role: role, initialStatus: .loading) else { return }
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

    /// Releases the old engine, clears transient UI and attaches a fresh engine with events subscribed.
    private func installEngine(
        role: PlaybackOutputRole, initialStatus: PlaybackStatus
    ) -> (any PlaybackEngineDriving, UUID)? {
        releaseEngine()
        // Fence: a context that forbids a replacement engine (the owner may also have suspended this controller
        // from the source-loss callback above) suspends instead of building one.
        guard replacementGate?() ?? true else {
            holdForExplicitPlay()
            return nil
        }
        clearNotice()
        problem = nil
        isTerminal = false
        activeRole = role
        let attempt = UUID()
        attemptID = attempt

        let newDriver: any PlaybackEngineDriving
        do {
            newDriver = try engineFactory("pb-\(id.uuidString.prefix(8))")
        } catch {
            finish(with: .unsupported)
            return nil
        }
        // Subscribe before load; volume is applied before autoplay can begin.
        reconciler.reset()
        isTransportHeld = false
        newDriver.onEvent = { [weak self] attemptID, event in self?.receive(event, attempt: attemptID) }
        newDriver.volume = isMuted ? 0 : volume
        // The policy and identity are recorded before anything can load.
        newDriver.applySessionPolicy(sessionPolicy, identity: .make(for: request))
        if isPictureInPictureActive { newDriver.setPictureInPictureActive(true) }
        if isScreenMirrored { newDriver.setScreenMirrored(true) }
        videoRestoreRequired = false
        observedDriver = newDriver
        status = initialStatus
        return (newDriver, attempt)
    }

    private func loadSucceeded(attempt: UUID) {
        guard attempt == attemptID, let observedDriver else { return }
        if !wantsToPlay {
            reconciler.expect(false)
            observedDriver.pause()
        }
    }

    private func loadFailed(_ error: any Error, attempt: UUID) {
        guard attempt == attemptID, observedDriver != nil, !isFinished else { return }
        let failure = (error as? PlaybackProblem) ?? .unsupported
        if failure.isAutomaticallyRecoverable {
            handleTransient()
        } else {
            finish(with: failure)
        }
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
                applyStatus(newStatus)
            }
        case .failed(let newProblem):
            guard !isFinished else { return }
            if newProblem.isAutomaticallyRecoverable {
                handleTransient()
            } else {
                finish(with: newProblem)
            }
        case .liveSourceReset:
            guard wantsToPlay, !isFinished, recoveryTask == nil else { return }  // duplicates coalesce
            cancelHealthy()
            startRecovery(trigger: .reset)
        case .liveResumeClamped:
            showNotice()
        case .subtitleTracks(let tracks, let selectedID):
            if subtitleTracks != tracks { subtitleTracks = tracks }
            if selectedSubtitleID != selectedID { selectedSubtitleID = selectedID }
        case .audioTracks(let tracks, let selectedID):
            if audioTracks != tracks { audioTracks = tracks }
            if selectedAudioID != selectedID { selectedAudioID = selectedID }
        case .mediaFacts(let facts):
            if mediaFacts != facts { mediaFacts = facts }
        case .airPlay(let state):
            if airPlay != state { airPlay = state }
        case .externalVideo(let active):
            if isExternalVideoActive != active { isExternalVideoActive = active }
        case .pictureSourceChanged:
            pictureSourceRevision += 1
            reportedPictureSource = observedDriver?.pictureSource != nil
            // Any change of the source object kills a window built around the previous one.
            if isPictureInPictureActive {
                let suspensions = suspensionCount
                let wasRecovering = isRecovering
                reportPictureInPictureSourceLost()
                // Suspending an ACTIVE recovery from here leaves nothing to resume it honestly: hold for Play.
                // An ordinary PiP exit (no recovery running) keeps the plain suspend/resume path.
                if wasRecovering, suspensions != suspensionCount { holdAfterCallbackSuspension() }
            }
        case .nativeSubtitles(let renditions, let defaultOrdinal, let ready):
            if nativeRenditions != renditions { nativeRenditions = renditions }
            if nativeDefaultOrdinal != defaultOrdinal { nativeDefaultOrdinal = defaultOrdinal }
            if isNativeSubtitleReady != ready { isNativeSubtitleReady = ready }
        case .remoteCommand(let command):
            // Only the Picture in Picture policy installs the interceptor; a stray event under another policy is inert.
            if sessionPolicy == .pictureInPicture { onRemoteCommand?(command) }
        case .systemCaptionRequest:
            break  // Reduced by a later task (captions); dropped for now.
        }
    }

    /// Clears every engine-derived media fact; called with the engine so nothing outlives its source.
    private func resetMediaState() {
        if !subtitleTracks.isEmpty { subtitleTracks = [] }
        if !audioTracks.isEmpty { audioTracks = [] }
        if selectedSubtitleID != nil { selectedSubtitleID = nil }
        if selectedAudioID != nil { selectedAudioID = nil }
        if mediaFacts != .unknown { mediaFacts = .unknown }
        if airPlay != .none { airPlay = .none }
        if isExternalVideoActive { isExternalVideoActive = false }
        if !nativeRenditions.isEmpty { nativeRenditions = [] }
        if nativeDefaultOrdinal != nil { nativeDefaultOrdinal = nil }
        if isNativeSubtitleReady { isNativeSubtitleReady = false }
    }

    private var isFinished: Bool { status == .failed || status == .ended }

    /// Applies an engine phase. Only a nonmoving → playing change counts as motion evidence.
    private func applyStatus(_ newStatus: PlaybackStatus) {
        let previous = status
        let command = reconciler.observe(newStatus, wantsToPlay: wantsToPlay, pipActive: isPictureInPictureActive)
        status = newStatus
        if newStatus == .playing {
            if previous != .playing {
                movingEpoch += 1
                resolveMotion(true)
                armHealthy()
                claimNowPlaying()
            }
        } else {
            cancelHealthy()
        }
        // A window-driven pause or play that Spotter did not cause: the owner routes it through its transport path.
        if let command, sessionPolicy == .pictureInPicture { onRemoteCommand?(command) }
    }

    private func finish(with newProblem: PlaybackProblem) {
        cancelRecovery()
        cancelHealthy()
        clearNotice()
        // Mark recovery state before publishing the failure.
        isTerminal = !newProblem.isAutomaticallyRecoverable
        isAwaitingExplicitPlay = false
        releaseEngine()
        videoRestoreRequired = false
        problem = newProblem
        status = .failed
        wantsToPlay = wantsToPlay && !isTerminal
        sessionInvalidated = false
        onAvailabilityChange?()
    }

    private func finishEnded() {
        cancelRecovery()
        cancelHealthy()
        clearNotice()
        isTerminal = true
        releaseEngine()
        videoRestoreRequired = false
        status = .ended
        wantsToPlay = false
        sessionInvalidated = false
        onAvailabilityChange?()
    }

    /// Cancels any load, invalidates the attempt, then stops and releases the engine exactly once.
    private func releaseEngine() {
        loadTask?.cancel()
        loadTask = nil
        rungLoad?.cancel()
        rungLoad = nil
        attemptID = nil
        isTransportHeld = false
        reconciler.reset()
        resetMediaState()
        // Detaching the driver makes `pictureSource` nil without any engine event. What matters is what was last
        // REPORTED, not the driver's current value: a source can go nil and a terminal event can detach the driver
        // before the adapter's coalesced refresh reports it.
        // A source can also be live before its first (coalesced) report, so current presence counts too.
        let hadReportedPictureSource = reportedPictureSource || observedDriver?.pictureSource != nil
        reportedPictureSource = false
        let hadDriver = observedDriver != nil
        // Read before detaching: afterwards the requirement would be unreachable.
        // Only the Picture in Picture policy releases video in the background; `.standard` is today's behaviour.
        if sessionPolicy == .pictureInPicture, observedDriver?.needsForegroundVideoRestore == true {
            videoRestoreRequired = true
        }
        if let old = observedDriver {
            observedDriver = nil
            old.onEvent = nil
            old.stop()
        }
        if hadReportedPictureSource { pictureSourceRevision += 1 }
        // Detached and stopped first, so a re-entrant `suspend()` from the callback is safe.
        if hadDriver, isPictureInPictureActive { reportPictureInPictureSourceLost() }
    }

    /// A source-loss callback suspended the controller mid-recovery: the stream is held for an explicit Play, so a
    /// foreground return never starts another engine on its own.
    private func holdAfterCallbackSuspension() {
        sessionInvalidated = true
        isAwaitingExplicitPlay = true
    }

    private func reportPictureInPictureSourceLost() {
        isPictureInPictureActive = false
        observedDriver?.setPictureInPictureActive(false)  // the driver agrees before the owner hears of it
        let wasReporting = isReportingLoss
        isReportingLoss = true
        defer { isReportingLoss = wasReporting }
        onPictureInPictureSourceLost?()
    }

    /// Suspends in a context that must not restart on its own: the session is invalidated and only an explicit
    /// Play, Retry or Next reloads it. Play intent is kept.
    private func holdForExplicitPlay() {
        suspensionCount += 1
        cancelRecovery()
        cancelHealthy()
        clearNotice()
        sessionInvalidated = true
        isAwaitingExplicitPlay = true
        if status != .failed && status != .ended { status = .paused }
    }

    /// Called when the app returns to the foreground. If the background policy released the video item, the
    /// stream is released here and shows Play; it never reloads silently. False when nothing needed restoring.
    @discardableResult
    public func restoreAfterBackgroundIfNeeded() -> Bool {
        // A finished stream keeps its failure/ended UI; restore never rewrites it.
        guard sessionPolicy == .pictureInPicture, !isTerminal, !isFinished else { return false }
        let heldIntent = isAwaitingExplicitPlay && wantsToPlay
        let live = observedDriver?.needsForegroundVideoRestore == true
        guard live || videoRestoreRequired || heldIntent else { return false }
        cancelRecovery()
        cancelHealthy()
        clearNotice()
        releaseEngine()
        videoRestoreRequired = false
        wantsToPlay = false
        sessionInvalidated = true
        isAwaitingExplicitPlay = true
        status = .paused
        return true
    }

    /// Owner command: forwards the Picture in Picture state to the engine and remembers it for the next engine.
    public func setPictureInPictureActive(_ active: Bool) {
        guard isPictureInPictureActive != active else { return }
        isPictureInPictureActive = active
        observedDriver?.setPictureInPictureActive(active)
    }

    // MARK: Recovery

    /// A transient loss on the current engine: stop it and let recovery (running or new) reload.
    private func handleTransient() {
        let suspensions = suspensionCount
        releaseEngine()
        cancelHealthy()
        if suspensions != suspensionCount {
            // The source-loss callback suspended us (backgrounded without Picture in Picture): no recovery.
            holdAfterCallbackSuspension()
            return
        }
        if recoveryTask != nil {
            status = .reconnecting
            resolveMotion(false)  // the running action treats this as its failed outcome
            return
        }
        guard wantsToPlay else {
            sessionInvalidated = true
            status = .paused
            return
        }
        status = .reconnecting
        startRecovery(trigger: .error)
    }

    private func startRecovery(trigger: RecoveryTrigger) {
        guard wantsToPlay, recoveryTask == nil else { return }
        let token = UUID()
        recoveryToken = token
        isRecovering = true
        recoveryTask = Task { [weak self] in
            await self?.runRecovery(token: token, trigger: trigger)
        }
    }

    private func isCurrent(_ token: UUID) -> Bool { token == recoveryToken && !Task.isCancelled }

    private func runRecovery(token: UUID, trigger initialTrigger: RecoveryTrigger) async {
        var trigger = initialTrigger
        let delays = PlaybackRecoveryPolicy.delays
        while recoveryAttemptsSpent < delays.count {
            let delay = delays[recoveryAttemptsSpent]
            recoveryAttemptsSpent += 1
            do { try await timing.sleep(delay) } catch { return }
            guard isCurrent(token) else { return }

            // One retained retry per episode, only for a reset on a still-attached engine.
            if trigger == .reset, !hasSpentRetainedRetry, let driver = observedDriver {
                hasSpentRetainedRetry = true
                let baseline = movingEpoch
                if driver.retryLiveSourceRecovery() {
                    let moved = await waitForMotion(after: baseline)
                    guard isCurrent(token) else { return }
                    if moved {
                        completeRecovery(token)
                        return
                    }
                }
                // Rejected or stuck: stop, then a full load within this same attempt.
            }

            switch await freshLoadRung(token: token) {
            case .moving:
                completeRecovery(token)
                return
            case .cancelled, .terminal:
                return
            case .transient:
                trigger = .error
            }
        }
        guard isCurrent(token) else { return }
        finish(with: .recoveryExhausted)
    }

    /// Stops the current engine, loads a fresh one and gives it the observation budget to start moving.
    private func freshLoadRung(token: UUID) async -> RungOutcome {
        guard let role = activeRole else { return .cancelled }
        guard canStartCurrentCandidate else { return .terminal }
        let baseline = movingEpoch
        cancelHealthy()
        guard let (driver, attempt) = installEngine(role: role, initialStatus: .reconnecting) else {
            return status == .failed ? .terminal : .cancelled
        }
        let candidate = currentCandidate
        let autoplay = wantsToPlay
        let load = Task<Result<Void, any Error>, Never> {
            do {
                try await driver.load(candidate, role: role, autoplay: autoplay, attemptID: attempt)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        rungLoad = load
        let result = await load.value
        if rungLoad == load { rungLoad = nil }
        guard isCurrent(token) else { return .cancelled }
        switch result {
        case .failure(let error):
            if error is CancellationError { return .transient }  // released by a transient event
            let failure = (error as? PlaybackProblem) ?? .unsupported
            if failure.isAutomaticallyRecoverable {
                let suspensions = suspensionCount
                releaseEngine()
                guard isCurrent(token) else {  // the release may have suspended us
                    if suspensions != suspensionCount { holdAfterCallbackSuspension() }
                    return .cancelled
                }
                status = .reconnecting
                return .transient
            }
            finish(with: failure)
            return .terminal
        case .success:
            guard attempt == attemptID else { return .transient }
            let moved = await waitForMotion(after: baseline)
            guard isCurrent(token) else { return .cancelled }
            if moved { return .moving }
            let suspensions = suspensionCount
            releaseEngine()
            guard isCurrent(token) else {
                if suspensions != suspensionCount { holdAfterCallbackSuspension() }
                return .cancelled
            }
            status = .reconnecting
            return .transient
        }
    }

    private func completeRecovery(_ token: UUID) {
        guard token == recoveryToken else { return }
        recoveryTask = nil
        recoveryToken = nil
        isRecovering = false
    }

    private func cancelRecovery() {
        recoveryTask?.cancel()
        recoveryTask = nil
        recoveryToken = nil
        isRecovering = false
        rungLoad?.cancel()
        resolveMotion(false)
    }

    private func resetEpisode() {
        recoveryAttemptsSpent = 0
        hasSpentRetainedRetry = false
        cancelHealthy()
    }

    // MARK: Motion observation

    /// Waits for a motion edge newer than `baseline`, up to the observation budget. False on timeout or cancel.
    private func waitForMotion(after baseline: Int) async -> Bool {
        if movingEpoch > baseline { return true }
        resolveMotion(false)
        motionWaitID += 1
        let waitID = motionWaitID
        return await withCheckedContinuation { continuation in
            motionWaiter = continuation
            motionTimeout = Task { [weak self, timing] in
                do { try await timing.sleep(PlaybackRecoveryPolicy.observationBudget) } catch { return }
                self?.timeoutMotion(waitID)
            }
        }
    }

    private func timeoutMotion(_ waitID: Int) {
        guard waitID == motionWaitID else { return }
        resolveMotion(false)
    }

    private func resolveMotion(_ moved: Bool) {
        motionTimeout?.cancel()
        motionTimeout = nil
        guard let waiter = motionWaiter else { return }
        motionWaiter = nil
        waiter.resume(returning: moved)
    }

    // MARK: Healthy re-arm

    private func armHealthy() {
        guard recoveryAttemptsSpent > 0 || hasSpentRetainedRetry else { return }
        healthyTask?.cancel()
        healthyGeneration += 1
        let generation = healthyGeneration
        healthySince = timing.now()
        healthyTask = Task { [weak self, timing] in
            do { try await timing.sleep(PlaybackRecoveryPolicy.healthyRearm) } catch { return }
            self?.healthyElapsed(generation)
        }
    }

    private func healthyElapsed(_ generation: Int) {
        guard generation == healthyGeneration, wantsToPlay, status == .playing,
            timing.now() - healthySince >= PlaybackRecoveryPolicy.healthyRearm
        else { return }
        healthyTask = nil
        recoveryAttemptsSpent = 0
        hasSpentRetainedRetry = false
    }

    private func cancelHealthy() {
        healthyTask?.cancel()
        healthyTask = nil
        healthyGeneration += 1
    }

    // MARK: Notice

    private func showNotice() {
        noticeTask?.cancel()
        noticeGeneration += 1
        let generation = noticeGeneration
        notice = PlaybackRecoveryPolicy.liveResumeNotice
        noticeTask = Task { [weak self, timing] in
            do { try await timing.sleep(PlaybackRecoveryPolicy.noticeLifetime) } catch { return }
            self?.expireNotice(generation)
        }
    }

    private func expireNotice(_ generation: Int) {
        guard generation == noticeGeneration else { return }
        notice = nil
        noticeTask = nil
    }

    private func clearNotice() {
        noticeTask?.cancel()
        noticeTask = nil
        noticeGeneration += 1
        if notice != nil { notice = nil }
    }
}
