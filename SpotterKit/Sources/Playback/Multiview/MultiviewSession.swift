import Foundation
import Observation
import SpotterModels

/// Owns up to four tile assignments and their engines' lifetime.
///
/// **Stable primary, volume-only audio.** `primaryTileID` (the sole `.primary` engine) is independent of
/// `audibleTileID`. Audio selection only changes volumes and never stops or reloads an engine. The primary persists
/// while its tile stays assigned and eligible (hidden tiles keep the designation while stopped) and migrates only
/// when it departs (removed, source unavailable, terminal failure, intent withdrawn) to the first eligible survivor
/// in session order, which reloads secondary → primary once. Audio migrates on its own, by the same survivor rule,
/// without a reload.
///
/// Every state change runs one synchronous reconciliation: mute outputs, stop departing and role-changing engines,
/// then set volumes and load what is wanted. Hidden, inactive and ineligible tiles hold no engine. There is no
/// persistence and nothing here logs a URL, credential or error text.
@MainActor @Observable
public final class MultiviewSession {
    public static let expandedLimit = 4
    public static let compactLimit = 2

    public private(set) var tiles: [MultiviewTile] = []
    public private(set) var audibleTileID: UUID?
    public private(set) var visibleTileIDs: [UUID] = []
    public private(set) var visibleLimit = MultiviewSession.compactLimit
    public private(set) var isActive = false
    /// Session-wide mute of the audible tile (volume only; never reloads).
    public private(set) var isAudioMuted = false
    /// Leaving the grid features the tile the user is listening to.
    public var layout: MultiviewLayout = .grid {
        didSet {
            if layout != .grid, oldValue == .grid, let audibleTileID { pinnedTileID = audibleTileID }
        }
    }
    /// The big tile of the featured layout. Independent of audio and of the primary engine: changing it only moves tiles.
    public private(set) var pinnedTileID: UUID?

    /// The tile whose engine is (or, once visible and active, will be) the `.primary` output. Independent of audio.
    public private(set) var primaryTileID: UUID?

    @ObservationIgnored private let controllerFactory: @MainActor (PlaybackRequest) -> PlaybackController
    @ObservationIgnored private let sourceAvailability: @MainActor (SourceID) -> Bool
    /// When set, only these sources may hold engines (the app's enabled-source set). Nil allows every source.
    @ObservationIgnored private var enabledSources: Set<SourceID>?
    /// Told after every reconciliation, so the owner can recompute aggregate playback demand.
    /// Whether platform audio is active; tiles' user-driven loads wait while it is not (see `audioGate`).
    @ObservationIgnored public var audioReady: @MainActor () -> Bool = { true }
    /// Called when a tile's user- or engine-driven availability change arrives (before reconciling).
    @ObservationIgnored public var onUserIntent: (@MainActor () -> Void)?
    /// When set, only these channels may load (validated against a current snapshot). Nil allows every channel.
    @ObservationIgnored private var validatedChannels: Set<ChannelID>?
    @ObservationIgnored public var onDemandChange: (@MainActor () -> Void)?
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var needsReconcile = false

    /// Nothing loads until `setActive(true)`.
    ///
    /// `sourceAvailability` is the seam for source data: it answers whether a channel's source is currently enabled
    /// and usable. An unavailable source's tile is never selected audible and never holds an engine. When the answer
    /// changes, call `refreshAvailability()`. The default treats every source as available; the app coordinator
    /// supplies the real source store's answer.
    public init(
        sourceAvailability: @escaping @MainActor (SourceID) -> Bool = { _ in true },
        controllerFactory: @escaping @MainActor (PlaybackRequest) -> PlaybackController = {
            PlaybackController(request: $0)
        }
    ) {
        self.controllerFactory = controllerFactory
        self.sourceAvailability = sourceAvailability
    }

    /// Re-evaluates eligibility after source availability changed (disabled/removed or returned).
    public func refreshAvailability() { reconcile() }

    /// Restricts engines to `sources` (nil lifts the restriction) and re-evaluates eligibility synchronously.
    public func setEnabledSources(_ sources: Set<SourceID>?) {
        enabledSources = sources
        reconcile()
    }

    /// Forwards a channel snapshot to every tile's queue (see `PlaybackController.reconcile`), then re-evaluates.
    public func reconcileChannels(
        channelsByID: [ChannelID: Channel], enabledSources: Set<SourceID>, completeSources: Set<SourceID>
    ) {
        for tile in tiles {
            tile.controller.reconcile(
                channelsByID: channelsByID, enabledSources: enabledSources, completeSources: completeSources)
        }
        reconcile()
    }

    /// Restricts loads to channels present in a validated snapshot (nil lifts the restriction).
    public func setValidatedChannels(_ channels: Set<ChannelID>?) {
        validatedChannels = channels
        reconcile()
    }

    /// Stops one tile's engine and mutes it, keeping the assignment. Does not reconcile.
    public func stopTile(tileID: UUID) {
        guard let tile = tile(id: tileID) else { return }
        tile.controller.ownerSetVolume(0)
        tile.controller.ownerStop()
    }

    /// Every channel any tile may still play (current and remaining candidates).
    public var requestedChannelIDs: Set<ChannelID> {
        tiles.reduce(into: Set<ChannelID>()) { $0.formUnion($1.controller.requestedChannelIDs) }
    }

    /// True when a tile on screen wants to play and may load (ignores whether the session is active).
    public var hasPlayableVisibleTile: Bool {
        tiles.contains { visibleTileIDs.contains($0.id) && isEligible($0) }
    }

    /// True when the tile exists, wants to play, is not terminal and its source is available.
    public func isPlayable(tileID: UUID) -> Bool { tile(id: tileID).map(isEligible) ?? false }

    // MARK: Queries

    public func tile(id: UUID) -> MultiviewTile? { tiles.first { $0.id == id } }

    /// Pure preflight: no IDs, controllers or engines are created.
    public func previewAdd(_ request: PlaybackRequest) -> MultiviewAdmission {
        if let existing = tile(occupying: request.queue.current.channel.id) { return .existing(tileID: existing.id) }
        return tiles.count >= visibleLimit ? .full(limit: visibleLimit) : .available
    }

    public func hasNextStream(tileID: UUID) -> Bool {
        guard let tile = tile(id: tileID) else { return false }
        return tile.controller.request.queue.next(excluding: occupiedChannels(excluding: tileID)) != nil
    }

    // MARK: Configuration

    /// 2 (before the screen is measured) or 4. Anything else is ignored without actions.
    public func setVisibleLimit(_ limit: Int) {
        guard limit == Self.compactLimit || limit == Self.expandedLimit, limit != visibleLimit else { return }
        visibleLimit = limit
        reconcile()
    }

    public func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        reconcile()
    }

    public func setMuted(_ muted: Bool) {
        guard muted != isAudioMuted else { return }
        isAudioMuted = muted
        reconcile()
    }

    // MARK: Assignments

    @discardableResult
    public func add(_ request: PlaybackRequest, selectAudio: Bool = false) -> MultiviewAddResult {
        switch previewAdd(request) {
        case .full(let limit):
            return .full(limit: limit)
        case .existing(let id):
            // A healthy duplicate is selected (and revealed); a paused/terminal one is never revived or promoted.
            if let tile = tile(id: id), isEligible(tile) { audibleTileID = id }
            reconcile()
            return .existing(id)
        case .available:
            let tile = MultiviewTile(controller: makeController(request), game: request.game)
            tiles.append(tile)
            if selectAudio || audibleTileID == nil { audibleTileID = tile.id }
            reconcile()
            return .added(tile.id)
        }
    }

    public func selectAudio(tileID: UUID) {
        guard let tile = tile(id: tileID), isEligible(tile) else { return }
        audibleTileID = tileID
        reconcile()
    }

    /// Makes a tile the big one and moves audio to it (when it can play). Volume only: no engine reloads.
    public func pin(tileID: UUID) {
        guard let tile = tile(id: tileID) else { return }
        pinnedTileID = tileID
        if isEligible(tile) { audibleTileID = tileID }
        reconcile()
    }

    /// Swaps the stream in a tile, keeping its ID, order and audio selection. The outgoing engine stops before
    /// anything loads. False when the tile is gone or another tile already holds the channel.
    @discardableResult
    public func replace(tileID: UUID, with request: PlaybackRequest, selectAudio: Bool = false) -> Bool {
        guard let tile = tile(id: tileID) else { return false }
        if let holder = self.tile(occupying: request.queue.current.channel.id), holder.id != tileID { return false }
        let old = tile.controller
        old.onAvailabilityChange = nil
        old.ownerSetVolume(0)
        old.ownerStop()
        tile.controller = makeController(request)
        tile.game = request.game
        if selectAudio { audibleTileID = tileID }
        reconcile()
        return true
    }

    public func remove(tileID: UUID) {
        guard let index = tiles.firstIndex(where: { $0.id == tileID }) else { return }
        let tile = tiles.remove(at: index)
        tile.controller.onAvailabilityChange = nil
        tile.controller.ownerSetVolume(0)
        tile.controller.ownerStop()
        reconcile()
    }

    /// Stops every engine, then clears all assignments.
    public func stopAll() {
        for tile in tiles {
            tile.controller.onAvailabilityChange = nil
            tile.controller.ownerSetVolume(0)
            tile.controller.ownerStop()
        }
        tiles = []
        audibleTileID = nil
        primaryTileID = nil
        pinnedTileID = nil
        visibleTileIDs = []
    }

    /// Next ranked channel, skipping channels other tiles hold. The old engine stops before the new one loads and
    /// the desired role is kept. False when there is nothing to advance to, or the tile is not on screen.
    @discardableResult
    public func tryNextStream(tileID: UUID) -> Bool {
        guard isActive, visibleTileIDs.contains(tileID), let tile = tile(id: tileID) else { return false }
        let excluded = occupiedChannels(excluding: tileID)
        guard tile.controller.request.queue.next(excluding: excluded) != nil else { return false }
        let claimed = claimAudioIfNeeded(tile)
        let advanced = tile.controller.tryNextStream(excluding: excluded)
        if claimed { releaseClaimIfIneligible(tile) }
        return advanced
    }

    /// Explicit Retry of a tile; the load uses the tile's current desired role (secondary after demotion).
    public func retry(tileID: UUID) {
        guard isActive, visibleTileIDs.contains(tileID), let tile = tile(id: tileID) else { return }
        let claimed = claimAudioIfNeeded(tile)
        tile.controller.retry()
        if claimed { releaseClaimIfIneligible(tile) }
    }

    /// Replaces retained metadata for tiles whose game appears in `games`. Never touches engines.
    public func updateGames(_ games: [String: Game]) {
        for tile in tiles {
            guard let id = tile.game?.id, let latest = games[id], latest != tile.game else { continue }
            tile.game = latest
        }
    }

    // MARK: Reconciliation

    private func makeController(_ request: PlaybackRequest) -> PlaybackController {
        let controller = controllerFactory(request)
        controller.isSessionManaged = true
        controller.onAvailabilityChange = { [weak self] in
            self?.onUserIntent?()
            self?.reconcile()
        }
        controller.audioGate = { [weak self] in self?.audioReady() ?? true }
        controller.loadPolicy = { [weak self, weak controller] in
            guard let self, let controller else { return nil }
            return self.permittedRole(of: controller)
        }
        return controller
    }

    private func isEligible(_ tile: MultiviewTile) -> Bool {
        let controller = tile.controller
        return isSourceAvailable(controller.currentCandidate.channel.sourceID)
            && (validatedChannels?.contains(controller.currentCandidate.channel.id) ?? true)
            && controller.canStartCurrentCandidate && controller.wantsToPlay && !controller.isTerminal && controller.status != .failed
            && controller.status != .ended
    }

    /// The role a user-driven load may use right now, or nil when this tile may not load (inactive, hidden,
    /// source unavailable, or no longer owned).
    private func permittedRole(of controller: PlaybackController) -> PlaybackOutputRole? {
        guard isActive, let tile = tiles.first(where: { $0.controller === controller }),
            visibleTileIDs.contains(tile.id), isSourceAvailable(controller.currentCandidate.channel.sourceID),
            controller.canStartCurrentCandidate
        else { return nil }
        return tile.id == primaryTileID ? .primary : .secondary
    }

    private func isSourceAvailable(_ id: SourceID) -> Bool {
        (enabledSources?.contains(id) ?? true) && sourceAvailability(id)
    }

    private func tile(occupying channel: ChannelID) -> MultiviewTile? {
        tiles.first { $0.controller.currentCandidate.channel.id == channel }
    }

    private func occupiedChannels(excluding tileID: UUID) -> Set<ChannelID> {
        Set(tiles.filter { $0.id != tileID }.map { $0.controller.currentCandidate.channel.id })
    }

    /// With no audible tile, a tile about to play becomes audible before it loads. It confers no primary status on
    /// its own: only when no primary exists at all does the tile take that (empty) slot, so it loads exactly once.
    /// Only a tile whose current candidate may start (source available, validated) can claim. Returns true when it did.
    @discardableResult
    private func claimAudioIfNeeded(_ tile: MultiviewTile) -> Bool {
        guard audibleTileID == nil || self.tile(id: audibleTileID!) == nil else { return false }
        let controller = tile.controller
        guard isSourceAvailable(controller.currentCandidate.channel.sourceID), controller.canStartCurrentCandidate,
            validatedChannels?.contains(controller.currentCandidate.channel.id) ?? true
        else { return false }
        audibleTileID = tile.id
        if primaryTileID == nil || self.tile(id: primaryTileID!) == nil {
            primaryTileID = tile.id
            controller.recordDesiredRole(.primary)
        }
        return true
    }

    /// A claim made for a command the controller then refused (e.g. the next candidate's source is unavailable)
    /// must not leave either ID on an ineligible tile.
    private func releaseClaimIfIneligible(_ tile: MultiviewTile) {
        guard !isEligible(tile) else { return }
        if audibleTileID == tile.id { audibleTileID = nil }
        if primaryTileID == tile.id { primaryTileID = nil }
        reconcile()
    }

    private func reconcile() {
        if isReconciling {
            needsReconcile = true
            return
        }
        isReconciling = true
        defer { isReconciling = false }
        repeat {
            needsReconcile = false
            applyDesiredState()
        } while needsReconcile
        isReconciling = false
        onDemandChange?()
    }

    private func applyDesiredState() {
        // Audible target: keep it while eligible (transient recovery keeps it), else the first eligible survivor.
        if let id = audibleTileID, !(tile(id: id).map(isEligible) ?? false) { audibleTileID = nil }
        if audibleTileID == nil { audibleTileID = tiles.first(where: isEligible)?.id }
        let audible = audibleTileID
        // Pinned: keep it while its tile exists (even failed), else feature the audible tile.
        if pinnedTileID.flatMap({ tile(id: $0) }) == nil {
            let next = audible ?? tiles.first?.id
            if pinnedTileID != next { pinnedTileID = next }
        }
        // Primary: keep it while its tile is eligible (hidden tiles keep it); only departure migrates it.
        if let id = primaryTileID, !(tile(id: id).map(isEligible) ?? false) { primaryTileID = nil }
        if primaryTileID == nil { primaryTileID = tiles.first(where: isEligible)?.id }
        let primary = primaryTileID

        let visible = computeVisible(audible: audible)
        if visible != visibleTileIDs { visibleTileIDs = visible }
        let visibleSet = Set(visible)

        struct Plan {
            let tile: MultiviewTile
            let role: PlaybackOutputRole
            let volume: Float
            let shouldLoad: Bool
        }
        let plans = tiles.map { tile in
            Plan(
                tile: tile,
                role: tile.id == primary ? .primary : .secondary,
                volume: tile.id == audible && !isAudioMuted ? 1 : 0,
                shouldLoad: isActive && audioReady() && visibleSet.contains(tile.id) && isEligible(tile))
        }

        // 1. Mute every output that is not wanted audible, before anything stops or loads.
        for plan in plans where plan.volume == 0 && plan.tile.controller.currentVolume != 0 {
            plan.tile.controller.ownerSetVolume(0)
        }
        // 2. Stop departing and role-changing engines (and cancel their recovery) before any replacement load.
        for plan in plans where plan.tile.controller.isLoaded {
            if !plan.shouldLoad || plan.tile.controller.activeRole != plan.role { plan.tile.controller.ownerSuspend() }
        }
        // 3. Volumes and desired roles, so a load starts at the right volume and a later Retry uses the right role.
        for plan in plans {
            let controller = plan.tile.controller
            if controller.currentVolume != plan.volume { controller.ownerSetVolume(plan.volume) }
            if !controller.isLoaded, controller.activeRole != plan.role {
                controller.recordDesiredRole(plan.role)  // records only: never a stale role on a hidden tile
            }
        }
        // 4. Load or resume what is wanted. Already-loaded tiles with the right role are left alone.
        for plan in plans where plan.shouldLoad && !plan.tile.controller.isLoaded {
            plan.tile.controller.ownerResume(role: plan.role)
        }
    }

    /// The audible tile plus the earliest other assignments, in session order, up to `visibleLimit`.
    private func computeVisible(audible: UUID?) -> [UUID] {
        if tiles.count <= visibleLimit { return tiles.map(\.id) }
        var chosen = Set<UUID>()
        if let audible { chosen.insert(audible) }
        for tile in tiles where chosen.count < visibleLimit { chosen.insert(tile.id) }
        return tiles.map(\.id).filter(chosen.contains)
    }
}
