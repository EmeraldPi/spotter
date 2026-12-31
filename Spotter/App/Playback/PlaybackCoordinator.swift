import Foundation
import Observation
import Playback
import SpotterModels
import SwiftUI

/// The single authority that arbitrates full-screen vs Multiview playback, source invalidation and the
/// platform-service demand (audio session, idle timer).
///
/// Everything that can *lose* eligibility (scene, tab, interruption, route, source removal) runs synchronously:
/// pending launches are invalidated and affected engines are muted/suspended before any `await`. Only positive
/// demand (audio activation) and snapshot work are asynchronous, and their completions are generation-guarded.
@MainActor @Observable
final class PlaybackCoordinator {
    private(set) var singlePlayer: PlaybackController?
    let multiview: MultiviewSession
    private(set) var pendingAddition: MultiviewAddition?
    private(set) var problem: PlaybackProblem?

    /// The fixed audio-session failure message (no URL or error text), or nil when audio is not failing.
    var audioSessionMessage: String? { problem == .audioSession ? PlaybackProblem.audioSession.message : nil }
    /// Root alert text for a refused disabled-source request. Nil while a full-screen player is up (it covers the
    /// root and shows its own reconciled state); `closeSingle` clears the refusal so it never pops late.
    var sourceRefusalMessage: String? {
        problem == .sourceUnavailable && singlePlayer == nil ? PlaybackProblem.sourceUnavailable.message : nil
    }

    func acknowledgeSourceRefusal() {
        if problem == .sourceUnavailable { problem = nil }
    }
    private(set) var multiviewNavigationID: UUID?
    /// A tile the user chose "Swap stream" on; Task 10's picker consumes and clears it.
    private(set) var pendingSwapTileID: UUID?

    /// Every channel the open players may still try; drives the requested-ID lookup.
    var requestedChannelIDs: Set<ChannelID> {
        var ids = multiview.requestedChannelIDs
        if let singlePlayer { ids.formUnion(singlePlayer.requestedChannelIDs) }
        if let pendingAddition { ids.formUnion(pendingAddition.request.queue.remainingCandidates.map(\.id)) }
        for request in inFlight.values { ids.formUnion(request.queue.remainingCandidates.map(\.id)) }
        return ids
    }

    /// What score chrome is rendered right now: a presented single player takes precedence over Multiview, and only
    /// *visible* Multiview tiles count. `.inactive` alone stays foreground; `.background` is not.
    var scoreContext: PlaybackScoreContext {
        PlaybackScoreContext(
            singleGame: singlePlayer?.request.game,
            multiviewGames: multiview.visibleTileIDs.compactMap { multiview.tile(id: $0)?.game },
            rendersSingle: singlePlayer != nil,
            rendersMultiview: selectedTab == .multiview && singlePlayer == nil,
            isForeground: !backgrounded)
    }

    private enum Interruption { case none, held, awaitingActive }
    private enum TransferTarget { case add, replace(tileID: UUID) }

    @ObservationIgnored private let runtime: any PlaybackRuntimeManaging
    @ObservationIgnored private let controllerFactory: @MainActor (PlaybackRequest) -> PlaybackController

    // Context.
    private var selectedTab: AppTab = .games
    @ObservationIgnored private var scenePhase: ScenePhase = .inactive
    @ObservationIgnored private var visibleLimit = MultiviewSession.compactLimit
    private var backgrounded = false
    @ObservationIgnored private var interruption = Interruption.none
    @ObservationIgnored private var hasAppliedContext = false

    // Sources.
    @ObservationIgnored private var enabledSources: Set<SourceID>?
    @ObservationIgnored private var lastLookup: [ChannelID: Channel] = [:]

    // Demand.
    @ObservationIgnored private var reservations = 0
    @ObservationIgnored private var transferToken = UUID()
    @ObservationIgnored private var demandHeld = false
    @ObservationIgnored private var audioReady = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var activationTask: Task<Void, Never>?
    @ObservationIgnored private var isSyncing = false
    /// Non-zero while a handoff commit runs: session callbacks must not resume the suspended originating player.
    @ObservationIgnored private var commitDepth = 0
    /// Requests being transferred (token → request), so their channels join the requested-ID lookup.
    private var inFlight: [UUID: PlaybackRequest] = [:]
    /// Channels found in a validated snapshot. Nothing starts before its channel is in here (when required).
    @ObservationIgnored private var validated: [ChannelID: SourceID] = [:]
    /// Transfers whose channel a complete snapshot definitively omitted. Decided at reconcile time, so a later
    /// (e.g. non-complete) snapshot cannot erase the evidence before the waiter runs.
    @ObservationIgnored private var rejectedTransfers: Set<UUID> = []
    @ObservationIgnored private let requiresValidation: Bool
    /// What the full-screen single player is configured with. The iOS app passes `.pictureInPicture`, the TV app
    /// `.mediaReporting`.
    @ObservationIgnored private let singlePolicy: PlaybackSessionPolicy
    /// The `keepsScreenAwake` half of the demand last handed to the runtime, so a foreground/background change
    /// re-issues it while audio stays on.
    @ObservationIgnored private var issuedKeepsScreenAwake: Bool?
    @ObservationIgnored private var validationWaiters: [CheckedContinuation<Void, Never>] = []
    /// A persistent audio failure rests here until a new trigger; no automatic re-attempt.
    @ObservationIgnored private var audioFailed = false
    @ObservationIgnored private var needsSync = false

    init(
        runtime: any PlaybackRuntimeManaging,
        multiview: MultiviewSession = MultiviewSession(),
        controllerFactory: @escaping @MainActor (PlaybackRequest) -> PlaybackController = {
            PlaybackController(request: $0)
        },
        requiresValidation: Bool = true,
        singlePolicy: PlaybackSessionPolicy = .standard
    ) {
        self.requiresValidation = requiresValidation
        self.singlePolicy = singlePolicy
        self.runtime = runtime
        self.multiview = multiview
        self.controllerFactory = controllerFactory
        multiview.onDemandChange = { [weak self] in self?.syncEngines() }
        multiview.onUserIntent = { [weak self] in self?.audioFailed = false }
        multiview.audioReady = { [weak self] in self?.audioReady ?? true }
        if requiresValidation { multiview.setValidatedChannels([]) }
    }

    /// A new explicit trigger after a persistent audio failure: allows one more activation attempt.
    func retryAudio() {
        audioFailed = false
        syncEngines()
    }

    /// Starts listening for audio interruptions and route changes. Not called in demo mode or the test host.
    func start() {
        runtime.onEvent = { [weak self] in self?.handle($0) }
        runtime.startObserving()
    }

    // MARK: Context (synchronous)

    func applyContext(selectedTab tab: AppTab, scenePhase phase: ScenePhase, visibleLimit limit: Int) {
        // A just-committed handoff holds the tab on Multiview until the root has opened it.
        let effectiveTab = multiviewNavigationID == nil ? tab : .multiview
        if hasAppliedContext, effectiveTab == selectedTab, phase == scenePhase, limit == visibleLimit { return }
        hasAppliedContext = true
        selectedTab = effectiveTab
        scenePhase = phase
        visibleLimit = limit
        // `.inactive` alone (Control Center, banners) never churns playback.
        if phase == .background { backgrounded = true }
        if phase == .active {
            let wasBackgrounded = backgrounded
            backgrounded = false
            if interruption == .awaitingActive { interruption = .none }
            // A video item the background policy released is never reloaded silently: it shows Play.
            if wasBackgrounded { _ = singlePlayer?.restoreAfterBackgroundIfNeeded() }
            singlePlayer?.claimNowPlaying()  // under `.pictureInPicture` only; the controller guards the policy
        }
        syncEngines()
    }

    func acknowledgeMultiviewNavigation(id: UUID) {
        guard multiviewNavigationID == id else { return }
        multiviewNavigationID = nil
    }

    private var isForegroundEligible: Bool { !backgrounded && interruption == .none }

    /// The single player may keep its engine and audio in the background only while its Picture in Picture window
    /// is on screen. Multiview, transfers and reservations always use `isForegroundEligible`.
    private var singleEligible: Bool {
        isForegroundEligible
            // An AirPlay receiver showing the video keeps the engine alive across lock, like Picture in Picture:
            // the picture has somewhere to go, so suspending would black out the TV.
            || (backgrounded && interruption == .none
                && (singlePlayer?.isPictureInPictureActive == true || singlePlayer?.isExternalVideoActive == true))
    }

    /// User-driven Picture in Picture state from the system callbacks. A stale controller ID is ignored.
    func setPictureInPictureActive(singleID: UUID, active: Bool) {
        guard let single = singlePlayer, single.id == singleID else { return }
        single.setPictureInPictureActive(active)
        syncEngines()
    }

    /// The picture source behind an active Picture in Picture window is gone (its engine was released). Decided
    /// synchronously, before the controller's next await: a backgrounded single without Picture in Picture is
    /// ineligible, so it is suspended before any recovery can build a replacement engine.
    private func pictureInPictureSourceLost(of controller: PlaybackController) {
        guard singlePlayer === controller else { return }
        if !singleEligible { controller.suspend() }
        syncEngines()
    }

    private func handle(_ event: PlaybackRuntimeEvent) {
        switch event {
        case .interruptionBegan:
            interruption = .held
        case .interruptionEnded(let shouldResume):
            guard interruption == .held else { return }
            if shouldResume {
                interruption = scenePhase == .active ? .none : .awaitingActive
            } else {
                // The system said not to resume: clear intent so a later scene change cannot auto-play.
                pauseAllIntent()
                interruption = .none
            }
        case .privateRouteLost:
            pauseAllIntent()
        case .airPlayReceiverChanged:
            singlePlayer?.receiverRouteLost()
        }
        syncEngines()
    }

    private func pauseAllIntent() {
        singlePlayer?.pause()
        for tile in multiview.tiles { tile.controller.pause() }
    }

    // MARK: Engines and demand

    private var wantsPlayback: Bool {
        // A reservation drives demand only once its channel is validated: no audio for unvalidated channels.
        if isForegroundEligible,
            inFlight.values.contains(where: { !requiresValidation || validated[$0.queue.current.channel.id] != nil })
        {
            return true
        }
        if let single = singlePlayer { return singleEligible && Self.wants(single) && isValidated(single) }
        return isForegroundEligible && selectedTab == .multiview && multiview.hasPlayableVisibleTile
    }

    private static func wants(_ controller: PlaybackController) -> Bool {
        controller.wantsToPlay && !controller.isTerminal && controller.status != .failed && controller.status != .ended
            && controller.canStartCurrentCandidate && !controller.isAwaitingExplicitPlay
    }

    private func isValidated(_ controller: PlaybackController) -> Bool {
        !requiresValidation || validated[controller.currentCandidate.channel.id] != nil
    }

    /// Reconciles engines with the current context and demand. Losses are applied before anything else.
    private func syncEngines() {
        if isSyncing || commitDepth > 0 {
            needsSync = true
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        repeat {
            needsSync = false
            let wants = wantsPlayback
            let multiviewContext = selectedTab == .multiview && singlePlayer == nil && isForegroundEligible
            multiview.setVisibleLimit(visibleLimit)
            multiview.setActive(multiviewContext && (audioReady || !wants))
            if let single = singlePlayer {
                if !singleEligible {
                    if single.isLoaded { single.suspend() }
                } else if audioReady, !single.isLoaded, isValidated(single) {
                    single.resume(role: .primary)
                }
            }
            syncDemand()
        } while needsSync
    }

    private func syncDemand() {
        guard wantsPlayback else {
            generation += 1
            activationTask = nil
            audioReady = false
            audioFailed = false
            issuedKeepsScreenAwake = nil
            if demandHeld {
                demandHeld = false
                runtime.clearDemand()
            }
            return
        }
        // Audio stays while the screen may sleep: only the screen-awake half follows the foreground.
        let keepsScreenAwake = !backgrounded
        if audioReady, activationTask == nil, demandHeld, issuedKeepsScreenAwake != keepsScreenAwake {
            issueDemand(keepsScreenAwake: keepsScreenAwake)  // same generation: a newer clear still cancels it
            return
        }
        guard !audioReady, activationTask == nil, !audioFailed else { return }
        demandHeld = true
        issueDemand(keepsScreenAwake: keepsScreenAwake)
    }

    private func issueDemand(keepsScreenAwake: Bool) {
        issuedKeepsScreenAwake = keepsScreenAwake
        let mine = generation
        activationTask = Task { [weak self] in
            var outcome: Bool?
            do {
                // A demand cleared or replaced before this task first ran must never reach the runtime.
                guard let runtime = self?.runtime, self?.generation == mine else { return }
                try await runtime.setDemand(keepsScreenAwake: keepsScreenAwake, needsAudio: true)
                outcome = true
            } catch is CancellationError {
                outcome = nil
            } catch {
                outcome = false
            }
            self?.activationFinished(generation: mine, outcome: outcome)
        }
    }

    private func activationFinished(generation finished: Int, outcome: Bool?) {
        guard finished == generation else { return }
        activationTask = nil
        guard let outcome else { return }
        if outcome {
            audioReady = true
            problem = nil
            multiview.refreshAvailability()  // tiles waiting for audio may load now
        } else {
            demandHeld = false
            audioFailed = true
            problem = .audioSession
        }
        syncEngines()
    }

    /// True once audio is active for the current demand. False on failure, cancellation or lost eligibility.
    private func waitForAudio() async -> Bool {
        audioFailed = false
        syncDemand()
        if audioReady { return true }
        guard let task = activationTask else { return false }
        await task.value
        return audioReady
    }

    // MARK: Full-screen playback

    func play(_ request: PlaybackRequest) async {
        guard admits(request) else {
            problem = .sourceUnavailable
            return
        }
        guard isForegroundEligible else { return }
        problem = nil
        if let old = singlePlayer {
            old.onAvailabilityChange = nil
            old.onExternalVideoChanged = nil
            old.onPictureInPictureSourceLost = nil
            old.onRemoteCommand = nil
            old.stop()
        }
        let controller = controllerFactory(request)
        controller.sessionPolicy = singlePolicy
        controller.onPictureInPictureSourceLost = { [weak self, weak controller] in
            guard let self, let controller else { return }
            self.pictureInPictureSourceLost(of: controller)
        }
        // Lock screen, Control Center and the Picture in Picture window all end in `handleRemote`.
        controller.onRemoteCommand = { [weak self, weak controller] command in
            guard let self, let controller else { return }
            self.handleRemote(singleID: controller.id, command: command)
        }
        // Only a foreground single may build a replacement engine (a background recovery must never restart).
        controller.replacementGate = { [weak self] in self?.isForegroundEligible ?? false }
        controller.onAvailabilityChange = { [weak self] in
            self?.audioFailed = false
            self?.syncEngines()
        }
        // An external-video flip re-evaluates eligibility at once: a receiver gained in the foreground changes
        // nothing, a receiver lost in the background suspends instead of playing to nothing.
        controller.onExternalVideoChanged = { [weak self] in self?.syncEngines() }
        controller.audioGate = { [weak self] in self?.audioReady ?? true }
        singlePlayer = controller
        syncEngines()  // Multiview stops first; the pending launch is demand; the engine loads after activation.
        _ = await waitForAudio()
    }

    /// Closes the full-screen player with this **controller** ID. A stale ID never affects a newer player.
    func closeSingle(id: UUID) {
        guard let single = singlePlayer, single.id == id else { return }
        single.onAvailabilityChange = nil
        single.onExternalVideoChanged = nil
        single.onPictureInPictureSourceLost = nil
        single.onRemoteCommand = nil
        single.stop()
        singlePlayer = nil
        if problem == .sourceUnavailable { problem = nil }
        syncEngines()
    }

    /// User Play/Pause for the full-screen player. A stale ID is ignored. Play records intent first (which makes the
    /// player pending demand), then audio is activated before any audible start; tokens are rechecked after the wait.
    func setPlaying(singleID: UUID, playing: Bool) async {
        guard let single = recordTransportIntent(singleID: singleID, playing: playing), playing else { return }
        await finishUserStart(of: single)
    }

    /// Records Play or Pause intent SYNCHRONOUSLY, in arrival order (a newer Pause can never be overtaken by an
    /// older Play), and defers only the audio wait for a Play. Every route that has no `await` of its own uses this.
    func requestPlaying(singleID: UUID, playing: Bool) {
        guard let single = recordTransportIntent(singleID: singleID, playing: playing), playing else { return }
        Task { await finishUserStart(of: single) }
    }

    /// The synchronous half: intent first, then the engines follow. nil for a stale ID.
    private func recordTransportIntent(singleID: UUID, playing: Bool) -> PlaybackController? {
        guard let single = singlePlayer, single.id == singleID else { return nil }
        if playing { single.play() } else { single.pause() }
        syncEngines()
        return single
    }

    /// The one entry for every transport route that does not start in Spotter's own button: the lock screen and
    /// Control Center (interceptor) and the Picture in Picture window (engine status reconciliation). A stale ID or an
    /// unsupported command is inert. Both intents are recorded synchronously in arrival order; only a Play's audio wait is deferred, and it re-checks intent when it resumes.
    func handleRemote(singleID: UUID, command: PlaybackRemoteCommand) {
        guard let single = singlePlayer, single.id == singleID else { return }
        let playing: Bool
        switch command {
        case .play: playing = true
        case .pause: playing = false
        case .togglePlayPause: playing = !single.wantsToPlay
        case .unsupported: return
        }
        requestPlaying(singleID: singleID, playing: playing)
    }

    /// Fresh load of the current stream with new play intent (explicit Retry).
    func retry(singleID: UUID) async {
        guard let single = singlePlayer, single.id == singleID, isForegroundEligible else { return }
        single.retry()
        syncEngines()
        await finishUserStart(of: single)
    }

    /// Advances to the next ranked channel (never wraps) and loads it.
    func tryNext(singleID: UUID) async {
        guard let single = singlePlayer, single.id == singleID, isForegroundEligible else { return }
        guard single.tryNextStream() else { return }
        syncEngines()
        await finishUserStart(of: single)
    }

    /// Waits for audio activation (demand is already published), then lets the engine load if the same controller
    /// is still the presented player and still wants to play.
    private func finishUserStart(of single: PlaybackController) async {
        guard await waitForAudio(), singlePlayer === single, single.wantsToPlay, singleEligible else { return }
        single.resumeTransport()  // a Play held for audio while Picture in Picture kept the engine; otherwise a no-op
        syncEngines()
    }

    private func admits(_ request: PlaybackRequest) -> Bool {
        enabledSources?.contains(request.queue.current.channel.sourceID) ?? true
    }

    // MARK: Multiview

    func addToMultiview(_ request: PlaybackRequest, fromSingleID: UUID? = nil) async {
        guard admits(request) else {
            problem = .sourceUnavailable
            return
        }
        guard isForegroundEligible else { return }
        var origin: PlaybackController?
        if let fromSingleID {
            guard let single = singlePlayer, single.id == fromSingleID else { return }  // stale origin
            origin = single
        }
        switch multiview.previewAdd(request) {
        case .full:
            // Only records the chooser; the single player keeps playing until the user confirms.
            pendingAddition = MultiviewAddition(request: request, fromSingleID: fromSingleID)
            return
        case .existing(let tileID):
            if !multiview.isPlayable(tileID: tileID) {
                // A paused/terminal duplicate is never implicitly revived. Without a single player there is
                // nothing to transfer, so the game page just opens the retained session.
                if origin == nil { navigateToMultiview() }
                return
            }
        case .available:
            break
        }
        _ = await transfer(request, origin: origin, target: .add)
    }

    // MARK: Multiview tile commands
    //
    // Thin eligibility wrappers around session commands: each rechecks foreground/tab/visibility, lets the session
    // apply the command synchronously (audio selection is volume-only; Retry/Next/remove stop before any reload),
    // publishes demand, and only then awaits audio.

    private var canCommandTiles: Bool { isForegroundEligible && selectedTab == .multiview && singlePlayer == nil }

    /// Moves audio to a tile by volume only (the primary role stays put and no engine reloads). Re-selecting the
    /// audible tile is a no-op.
    func selectAudio(tileID: UUID) async {
        // A hidden (retained) tile may be chosen: the session brings it on screen in place of another.
        guard canCommandTiles, multiview.isPlayable(tileID: tileID), tileID != multiview.audibleTileID else { return }
        multiview.selectAudio(tileID: tileID)
        syncEngines()
        _ = await waitForAudio()
    }

    /// Makes a tile the big one in the featured layout and moves audio to it. No engine reloads.
    func pin(tileID: UUID) async {
        guard canCommandTiles, multiview.tile(id: tileID) != nil else { return }
        multiview.pin(tileID: tileID)
        syncEngines()
        _ = await waitForAudio()
    }

    /// Explicit Retry of a visible tile.
    func retry(tileID: UUID) async {
        guard canCommandTiles, multiview.visibleTileIDs.contains(tileID) else { return }
        multiview.retry(tileID: tileID)
        syncEngines()
        _ = await waitForAudio()
        syncEngines()
    }

    /// Next ranked channel for a visible tile, skipping channels other tiles hold; never wraps.
    func tryNext(tileID: UUID) async {
        guard canCommandTiles, multiview.visibleTileIDs.contains(tileID) else { return }
        guard multiview.tryNextStream(tileID: tileID) else { return }
        syncEngines()
        _ = await waitForAudio()
        syncEngines()
    }

    /// Removes a tile and re-syncs demand.
    func removeTile(tileID: UUID) {
        guard canCommandTiles else { return }
        multiview.remove(tileID: tileID)
        syncEngines()
    }

    /// Stops every engine and clears all assignments.
    func stopAllTiles() {
        guard canCommandTiles else { return }
        multiview.stopAll()
        syncEngines()
    }

    /// Records that the user wants to replace this tile; the swap picker consumes `pendingSwapTileID`.
    func requestSwap(tileID: UUID) {
        guard canCommandTiles, multiview.tile(id: tileID) != nil else { return }
        pendingSwapTileID = tileID
    }

    func clearSwapRequest() { pendingSwapTileID = nil }

    func confirmReplacement(additionID: UUID, tileID: UUID) async {
        guard multiview.tile(id: tileID) != nil else { return }
        await resolveAddition(additionID: additionID, tileID: tileID)
    }

    /// Confirms a pending addition without choosing a target: only valid once the session has room again (or
    /// already holds the channel). A still-full session ignores it.
    func confirmAddition(additionID: UUID) async {
        await resolveAddition(additionID: additionID, tileID: nil)
    }

    private func resolveAddition(additionID: UUID, tileID: UUID?) async {
        guard let addition = pendingAddition, addition.id == additionID else { return }
        var origin: PlaybackController?
        if let fromSingleID = addition.fromSingleID {
            guard let single = singlePlayer, single.id == fromSingleID else {
                pendingAddition = nil
                return
            }
            origin = single
        }
        // Revalidated now (the chooser may have been open across a rotation): a still-full session replaces a
        // **visible** target; one with room again, or already holding the channel, simply adds/selects it.
        let target: TransferTarget
        switch multiview.previewAdd(addition.request) {
        case .full:
            guard let tileID, multiview.visibleTileIDs.contains(tileID) else { return }
            target = .replace(tileID: tileID)
        case .existing, .available:
            target = .add
        }
        if await transfer(addition.request, origin: origin, target: target, additionID: additionID),
            pendingAddition?.id == additionID
        {
            pendingAddition = nil
        }
    }

    func cancelAddition(id: UUID) {
        guard pendingAddition?.id == id else { return }
        pendingAddition = nil
        transferToken = UUID()  // an in-flight confirmation of this addition can no longer commit
        resumeValidationWaiters()
    }

    /// Swaps the stream in a Multiview tile, keeping its position and audio selection.
    func replace(tileID: UUID, with request: PlaybackRequest) async -> Bool {
        guard admits(request) else {
            problem = .sourceUnavailable
            return false
        }
        guard isForegroundEligible, multiview.tile(id: tileID) != nil else { return false }
        return await transfer(request, origin: nil, target: .replace(tileID: tileID), selectsAudio: false)
    }

    /// The handoff transaction: reserve demand, activate audio **while the single player stays alive**, revalidate,
    /// then commit with no suspension point. The reservation spans the commit so demand never dips to zero.
    private func transfer(
        _ request: PlaybackRequest, origin: PlaybackController?, target: TransferTarget, selectsAudio: Bool? = nil,
        additionID: UUID? = nil
    ) async -> Bool {
        reservations += 1
        let token = UUID()
        transferToken = token
        resumeValidationWaiters()
        inFlight[token] = request
        syncEngines()
        defer {
            reservations -= 1
            inFlight[token] = nil
            rejectedTransfers.remove(token)
            syncEngines()
        }
        func isCurrent() -> Bool {
            token == transferToken && isForegroundEligible && admits(request) && singlePlayer === origin
                && (additionID == nil || pendingAddition?.id == additionID)
        }
        // The incoming channel must be in a validated snapshot before audio activates or anything loads.
        let incoming = request.queue.current.channel
        while requiresValidation, validated[incoming.id] == nil {
            await withCheckedContinuation { validationWaiters.append($0) }
            guard isCurrent() else {
                if !admits(request) { problem = .sourceUnavailable }
                return false
            }
            if rejectedTransfers.contains(token) {
                problem = .sourceUnavailable
                return false
            }
        }
        guard await waitForAudio() else { return false }
        guard isCurrent() else {
            if !admits(request) { problem = .sourceUnavailable }
            return false
        }

        let selectAudio = selectsAudio ?? (origin != nil || { if case .replace = target { true } else { false } }())
        // Everything below runs without suspending.
        switch target {
        case .add:
            switch multiview.previewAdd(request) {
            case .full:
                pendingAddition = MultiviewAddition(request: request, fromSingleID: origin?.id)
                return false
            case .existing(let tileID):
                guard multiview.isPlayable(tileID: tileID) || origin == nil else { return false }
            case .available:
                break
            }
        case .replace(let tileID):
            // A retained hidden assignment is never evicted implicitly.
            guard multiview.tile(id: tileID) != nil, multiview.visibleTileIDs.contains(tileID) else { return false }
        }

        // Stop the single player's engine before any tile can load; it is restored if the session refuses.
        commitDepth += 1
        defer { commitDepth -= 1 }
        if case .replace(let tileID) = target {
            // Required order: target, then the single player, then the add/replace.
            if case .existing(let holder) = multiview.previewAdd(request), holder != tileID { return false }
            multiview.stopTile(tileID: tileID)
        }
        origin?.suspend()
        let accepted: Bool
        switch target {
        case .add:
            if case .full = multiview.add(request, selectAudio: selectAudio) { accepted = false } else { accepted = true }
        case .replace(let tileID):
            accepted = multiview.replace(tileID: tileID, with: request, selectAudio: selectAudio)
        }
        guard accepted else {
            origin?.resume(role: .primary)
            return false
        }
        if let origin {
            origin.onAvailabilityChange = nil
            origin.onPictureInPictureSourceLost = nil
            origin.onRemoteCommand = nil
            origin.stop()
            singlePlayer = nil
        }
        commitDepth -= 1
        defer { commitDepth += 1 }  // balanced by the earlier defer
        navigateToMultiview()
        return true
    }

    private func navigateToMultiview() {
        selectedTab = .multiview
        multiviewNavigationID = UUID()
        syncEngines()
    }

    // MARK: Data

    func updateGames(_ games: [Game]) {
        multiview.updateGames(Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
    }

    /// Synchronously stops anything whose source was disabled or removed. Runs before any content reload.
    func restrictSources(to enabled: Set<SourceID>) {
        enabledSources = enabled
        multiview.setEnabledSources(enabled)
        // An enabled-set change alone proves no channel was removed (`completeSources: []`).
        singlePlayer?.reconcile(channelsByID: lastLookup, enabledSources: enabled, completeSources: [])
        multiview.reconcileChannels(channelsByID: lastLookup, enabledSources: enabled, completeSources: [])
        if let pending = pendingAddition, !enabled.contains(pending.request.queue.current.channel.sourceID) {
            pendingAddition = nil
        }
        syncEngines()
    }

    /// Applies a validated snapshot of the requested channels. `completeSources` are sources with a present,
    /// nonempty snapshot; only they can prove removal.
    func reconcileChannels(_ channelsByID: [ChannelID: Channel], completeSources: Set<SourceID>) {
        lastLookup = channelsByID
        // A channel definitively absent from a complete snapshot loses its validated status.
        validated = validated.filter { channelsByID[$0.key] != nil || !completeSources.contains($0.value) }
        for (id, channel) in channelsByID { validated[id] = channel.sourceID }
        // Definitive absence rejects each waiting transfer now, not when its waiter next runs.
        for (token, request) in inFlight {
            let channel = request.queue.current.channel
            if channelsByID[channel.id] == nil, completeSources.contains(channel.sourceID) {
                rejectedTransfers.insert(token)
            }
        }
        if requiresValidation { multiview.setValidatedChannels(Set(validated.keys)) }
        resumeValidationWaiters()
        let enabled = enabledSources ?? completeSources
        singlePlayer?.reconcile(channelsByID: channelsByID, enabledSources: enabled, completeSources: completeSources)
        multiview.reconcileChannels(
            channelsByID: channelsByID, enabledSources: enabled, completeSources: completeSources)
        syncEngines()
    }

    private func resumeValidationWaiters() {
        let waiters = validationWaiters
        validationWaiters = []
        waiters.forEach { $0.resume() }
    }
}

#if DEBUG
extension PlaybackCoordinator {
    /// `-SpotterMultiviewDemo`: adds the scenario's tiles through the public session API while the session is
    /// expanded (so four can be added), then re-applies the REAL viewport limit — a portrait phone keeps two
    /// active and two retained, exactly as production would.
    func seedMultiviewDemo(_ scenario: MultiviewDemoScenario) {
        guard multiview.tiles.isEmpty else { return }
        // Session callbacks re-sync to the coordinator's limit, so expand that (not just the session) while adding.
        let realLimit = visibleLimit
        visibleLimit = MultiviewSession.expandedLimit
        multiview.setVisibleLimit(MultiviewSession.expandedLimit)
        for request in PlaybackPreviewData.multiviewRequests(scenario) { multiview.add(request) }
        if scenario == .focus { multiview.layout = .focus }
        visibleLimit = realLimit
        multiview.setVisibleLimit(realLimit)
        syncEngines()
    }

    /// Opens the scenario's picker through the public commands (no private state injection).
    func presentMultiviewDemoInteraction(_ scenario: MultiviewDemoScenario) async {
        switch scenario {
        case .replacement:
            await addToMultiview(PlaybackPreviewData.request(names: ["Demo Sports 5"]))
        case .swap:
            if let first = multiview.tiles.first { requestSwap(tileID: first.id) }
        case .one, .two, .four, .focus, .connectionLimit:
            break
        }
    }
}
#endif
