import Foundation
import IPTVKit
import Matching
import Observation
import SpotterModels
import Storage
import SwiftUI

@MainActor @Observable
final class SourcesStore {
    private(set) var sources: [Source] = []
    private(set) var statuses: [SourceID: SourceStatus] = [:]
    private(set) var refreshing: Set<SourceID> = []
    /// The add/edit validation in flight (one sheet at a time); nil until its first update arrives.
    private(set) var checkProgress: LoadProgress?
    /// Channel-list loads in flight, per source. Guide-only refreshes never appear here.
    private(set) var refreshProgress: [SourceID: LoadProgress] = [:]
    /// +1 whenever an enabled source's channels/guide change, or a source is enabled, disabled, deleted or reordered.
    private(set) var contentRevision = 0
    /// Set when the saved sources list couldn't be read.
    private(set) var libraryProblem: SourceProblem?

    /// True once `start()` has read sources.json (success or failure).
    private(set) var hasLoaded = false
    /// Where the list loaded by `start()` came from: `.missing` when there was no file at all, `.file` when one
    /// was read. `nil` before `start()` and when the file was unreadable (it is neither: it is protected).
    private(set) var loadOrigin: SourcesLoadOrigin?

    var hasSources: Bool { !sources.isEmpty }
    var hasEnabledSources: Bool { sources.contains(where: \.isEnabled) }

    /// Set until next launch when an unreadable sources file couldn't be moved aside: nothing may be written.
    @ObservationIgnored private var isReadOnly = false
    /// Deleted sources whose secrets/cache cleanup hasn't been confirmed; persisted and retried at launch.
    @ObservationIgnored private var pendingDeletions: [SourceID] = []
    @ObservationIgnored private let library: SourceLibrary
    @ObservationIgnored private let loading: any SourceLoading
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    /// Read at every non-forced admission and every channel/guide execution decision, never cached.
    @ObservationIgnored private let refreshIntervals: @MainActor () -> SourceRefreshIntervals
    /// True while an edit reevaluation loop is draining; further edits only set `reevaluationPending`.
    @ObservationIgnored private var isReevaluating = false
    @ObservationIgnored private var reevaluationPending = false
    @ObservationIgnored private var refreshTasks: [SourceID: (token: UUID, task: Task<Void, Never>)] = [:]
    /// Cancelled (disabled/deleted) tasks that haven't finished unwinding; only used to await them.
    @ObservationIgnored private var detachedTasks: [UUID: (id: SourceID, task: Task<Void, Never>)] = [:]
    /// Identifies the current add/edit check; callbacks from a replaced or cancelled check are dropped.
    @ObservationIgnored private var checkToken = UUID()
    /// One per check validation / channels load; progress is accepted only while its load is running, so a
    /// callback queued behind the load's end can't resurrect cleared progress.
    @ObservationIgnored private var checkLoadToken: UUID?
    @ObservationIgnored private var refreshLoadTokens: [SourceID: UUID] = [:]
    @ObservationIgnored private var persistTask: Task<Bool, Never>?
    /// The one in-memory copy of enabled sources' channels and guide data, valid for `contentCacheRevision`.
    @ObservationIgnored private var contentCache: [SourceContent] = []
    @ObservationIgnored private var contentCacheRevision = -1
    /// Fired once per accepted user commit (add, update, enable/disable, delete, reorder) with the resulting list
    /// and the ids that commit deleted, after the commit is accepted and saved; never on rollback, never for a
    /// synced apply.
    @ObservationIgnored var onLocalChange: (@MainActor ([Source], Set<SourceID>) -> Void)?
    /// The config-to-credential gate (sync). `nil` = sync not wired: the store behaves as it did before sync.
    @ObservationIgnored var credentialGate: (any SourceCredentialGating)? {
        didSet { if credentialGate != nil { resumeGateWaiters() } }
    }
    /// The app starts this store concurrently with the sync coordinator, which installs the gate only after its engine
    /// started. While a gate is EXPECTED but not installed, no provider request may be built (an absent gate otherwise
    /// allows everything): refreshes wait, without blocking the launch (they are background tasks), until the gate is
    /// installed and has its verdict, or the expectation is withdrawn. See `expectCredentialGate()`.
    @ObservationIgnored private var expectsCredentialGate = false
    @ObservationIgnored private var gateWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]

    /// The app wiring calls this BEFORE `start()` when a sync coordinator will install a gate.
    func expectCredentialGate() { expectsCredentialGate = true }

    /// Withdraws the expectation (the coordinator finished starting, or never will install a gate) and releases waiters.
    func stopExpectingCredentialGate() {
        expectsCredentialGate = false
        resumeGateWaiters()
    }

    private func resumeGateWaiters() {
        let waiting = gateWaiters
        gateWaiters = [:]
        for continuation in waiting.values { continuation.resume() }
    }

    /// Suspends (cancellation-aware) while a gate is expected and absent.
    private func awaitExpectedGate() async {
        guard credentialGate == nil, expectsCredentialGate else { return }
        let token = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if credentialGate != nil || !expectsCredentialGate || Task.isCancelled {
                    continuation.resume()
                } else {
                    gateWaiters[token] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.gateWaiters.removeValue(forKey: token)?.resume() }
        }
    }
    /// User commits (add/update/enable/delete/move) in flight; a synced apply waits for zero.
    @ObservationIgnored private var editsInFlight = 0
    /// The latest synced snapshot not applied yet, with the effects of every snapshot it superseded.
    @ObservationIgnored /// `baseline` is the live list when the OLDEST unapplied snapshot was delivered: any field the live store has
    /// moved off it since is a newer local edit, which the drain preserves.
    @ObservationIgnored private var queuedSync: (sources: [Source], effects: SourcesApplyEffects, baseline: [Source])?
    /// The running synced apply; user commits wait for it so the two never interleave.
    @ObservationIgnored private var syncApplyTask: Task<Bool, Never>?
    /// Sources whose connection commit is in progress: no refresh may start for them (old secrets, new server).
    @ObservationIgnored private var connectionEditing: Set<SourceID> = []

    init(
        library: SourceLibrary,
        loading: any SourceLoading,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        refreshIntervals: @escaping @MainActor () -> SourceRefreshIntervals = { SourceRefreshIntervals() }
    ) {
        self.library = library
        self.loading = loading
        self.now = now
        self.calendar = calendar
        self.refreshIntervals = refreshIntervals
    }

    // MARK: Lifecycle

    func start() async {
        do {
            let loaded = try await library.load()
            sources = loaded.sources
            statuses = loaded.statuses
            pendingDeletions = loaded.pendingDeletions
            loadOrigin = loaded.origin
            for source in sources where statuses[source.id] == nil { statuses[source.id] = .empty }
            libraryProblem = nil
            contentRevision += 1
        } catch {
            // Keep the unreadable file: a later save must not overwrite it.
            do {
                try await library.quarantineSourcesFile()
            } catch {
                isReadOnly = true
            }
            sources = []
            statuses = [:]
            pendingDeletions = []
            loadOrigin = nil
            libraryProblem = .storage
        }
        hasLoaded = true
        await retryPendingDeletions()
        await refreshIfNeeded()
    }

    func handleScenePhase(_ phase: ScenePhase) async {
        guard phase == .active else { return }
        await refreshIfNeeded()
    }

    /// The user edited the refresh ages. Only a foreground, started store reevaluates; otherwise the next
    /// launch/foreground trigger reads the edited value. Non-forced and latest-value coalesced: edits that
    /// arrive while a pass runs fold into one more pass, and in-flight loads are never cancelled or restarted.
    func refreshIntervalsDidChange(in phase: ScenePhase) async {
        guard phase == .active, hasLoaded else { return }
        reevaluationPending = true
        guard !isReevaluating else { return }
        isReevaluating = true
        defer { isReevaluating = false }
        while reevaluationPending {
            reevaluationPending = false
            await refreshIfNeeded()
        }
    }

    // MARK: Editing

    func add(_ draft: SourceDraft) async throws -> SourceID {
        guard !isReadOnly else { throw SourceProblem.storage }
        await beginEdit()
        do {
            let id = try await performAdd(draft)
            await endEdit()
            return id
        } catch {
            await endEdit()
            throw error
        }
    }

    private func performAdd(_ draft: SourceDraft) async throws -> SourceID {
        let parsed = try Self.parse(draft, existing: nil)
        let id = SourceID.new()
        let checkToken = beginCheck()
        defer { endCheck(checkToken) }
        let load = try await validate(parsed, sourceID: id, token: checkToken)
        try Task.checkCancellation()

        let source = Source(
            id: id, name: parsed.name, kind: parsed.kind, xtreamServer: parsed.server,
            xtreamUsername: parsed.username, hasGuideOverride: parsed.secrets.guideOverrideURL != nil,
            addedAt: now())
        // Past this point cancellation no longer applies: the commit is a separate task that always finishes.
        let secrets = parsed.secrets
        try await Task { try await self.commitNew(source, secrets: secrets, load: load) }.value
        onLocalChange?(sources, [])
        _ = startRefresh(id, forceChannels: false, forceGuide: true)
        return id
    }

    func update(_ id: SourceID, with draft: SourceDraft) async throws {
        guard !isReadOnly else { throw SourceProblem.storage }
        await beginEdit()
        do {
            try await performUpdate(id, with: draft)
            await endEdit()
        } catch {
            await endEdit()
            throw error
        }
    }

    private func performUpdate(_ id: SourceID, with draft: SourceDraft) async throws {
        guard let old = sources.first(where: { $0.id == id }) else { return }
        // Taken before the first await, so `cancelCheck()` invalidates this update from the start.
        let checkToken = beginCheck()
        defer { endCheck(checkToken) }
        let oldSecrets: SourceSecrets?
        do {
            oldSecrets = try await library.secrets(for: id)
        } catch {
            throw SourceProblem.storage
        }
        try Task.checkCancellation()
        guard self.checkToken == checkToken else { throw CancellationError() }
        let parsed = try Self.parse(draft, existing: oldSecrets)

        // Explicitly re-entering the credentials of a source the gate denies is a validation request even when nothing
        // differs from what is stored (the owner's recovery path): it validates, binds and publishes them. A typed
        // password (Xtream) or the address (M3U, which IS the connection) counts; a blank Xtream password keeps the
        // stored one and never makes the gate's verdict "validated" by itself.
        let explicitRevalidation = await isGateDenied(id) && (parsed.kind == .m3u || !draft.xtreamPassword.isEmpty)
        let connectionChanged = old.kind != parsed.kind
            || old.xtreamServer != parsed.server
            || old.xtreamUsername != parsed.username
            || oldSecrets?.m3uURL != parsed.secrets.m3uURL
            || oldSecrets?.xtreamPassword != parsed.secrets.xtreamPassword
            || explicitRevalidation
        let overrideChanged = oldSecrets?.guideOverrideURL != parsed.secrets.guideOverrideURL

        let load: ChannelLoad?
        if connectionChanged {
            load = try await validate(parsed, sourceID: id, token: checkToken)
        } else {
            load = nil
        }
        try Task.checkCancellation()
        guard sources.contains(where: { $0.id == id }) else { return }
        cancelRefresh(id)

        // Same as `add`: the commit runs to completion and rolls back as a whole.
        let secrets = parsed.secrets
        let connectionEdit = connectionChanged || overrideChanged
        let committed = try await Task {
            try await self.commitUpdate(
                id, old: old, oldSecrets: oldSecrets, parsed: parsed, secrets: secrets, load: load,
                connectionEdit: connectionEdit)
        }.value
        if committed, let updated = sources.first(where: { $0.id == id }), updated != old || connectionEdit {
            onLocalChange?(sources, [])
        }
        if committed, connectionEdit {
            _ = startRefresh(id, forceChannels: false, forceGuide: true)
        }
    }

    /// Writes secrets, channel cache and `sources.json` for a new source; undoes all of it on failure.
    private func commitNew(_ source: Source, secrets: SourceSecrets, load: ChannelLoad) async throws {
        let id = source.id
        connectionEditing.insert(id)
        defer { connectionEditing.remove(id) }
        do {
            if let gate = credentialGate {
                // The fenced path: the gate sees the accepted source first, then writes and binds the secrets.
                sources.append(source)
                statuses[id] = .empty
                await gate.connectionEdited(source, stampInvisible: false)
                guard try await gate.commitValidated(secrets: secrets, for: source) else { throw SourceProblem.storage }
            } else {
                try await library.setSecrets(secrets, for: id)
                sources.append(source)
                statuses[id] = .empty
            }
            try await commitChannels(id: id, load: load, token: nil)
            guard await persist() else { throw SourceProblem.storage }
        } catch {
            sources.removeAll { $0.id == id }
            statuses[id] = nil
            var rollbackFailed = false
            do { try await library.delete(id) } catch { rollbackFailed = true }
            if !(await persist()) { rollbackFailed = true }
            if rollbackFailed { libraryProblem = .storage }
            throw (error as? SourceProblem) ?? SourceProblem.storage
        }
    }

    /// `false` when the source disappeared meanwhile (nothing to refresh).
    private func commitUpdate(
        _ id: SourceID, old: Source, oldSecrets: SourceSecrets?, parsed: Parsed, secrets: SourceSecrets,
        load: ChannelLoad?, connectionEdit: Bool
    ) async throws -> Bool {
        guard sources.contains(where: { $0.id == id }) else { return false }
        if connectionEdit { connectionEditing.insert(id) }
        defer { connectionEditing.remove(id) }
        let gate = credentialGate
        let oldStatus = statuses[id]
        // The old state must be readable before anything is written, or the update can't be undone.
        let oldCache: SourceCache?
        do {
            oldCache = load == nil ? nil : try await library.cache(for: id)
        } catch {
            throw SourceProblem.storage
        }
        do {
            if let gate {
                guard let index = sources.firstIndex(where: { $0.id == id }) else { return false }
                applyEdit(at: index, parsed: parsed, secrets: secrets)
                if connectionEdit {
                    let updated = sources[index]
                    await gate.connectionEdited(
                        updated, stampInvisible: Self.isStampInvisible(old: old, new: updated))
                    guard try await gate.commitValidated(secrets: secrets, for: updated) else {
                        throw SourceProblem.storage
                    }
                }
            } else {
                try await library.setSecrets(secrets, for: id)
                guard let index = sources.firstIndex(where: { $0.id == id }) else { return false }
                applyEdit(at: index, parsed: parsed, secrets: secrets)
            }
            if let load { try await commitChannels(id: id, load: load, token: nil) }
            guard sources.contains(where: { $0.id == id }) else { return false }
            guard await persist() else { throw SourceProblem.storage }
            return true
        } catch {
            // Every step is attempted; any failure is surfaced, the original error is rethrown.
            var rollbackFailed = false
            if let gate {
                // Source first, so the gate derives its state from the restored connection; secrets only
                // through the fenced path (without old secrets the binding simply stays unsatisfied).
                restoreSource(old, status: oldStatus)
                if connectionEdit {
                    await gate.connectionEdited(old, stampInvisible: true)
                    if let oldSecrets {
                        do {
                            if !(try await gate.commitValidated(secrets: oldSecrets, for: old)) { rollbackFailed = true }
                        } catch { rollbackFailed = true }
                    } else {
                        rollbackFailed = true
                    }
                }
            } else {
                do { try await library.setSecrets(oldSecrets, for: id) } catch { rollbackFailed = true }
            }
            if load != nil {
                do {
                    if let cache = oldCache {
                        try await library.saveChannels(
                            cache.channels, discoveredGuideURLs: cache.discoveredGuideURLs, for: id)
                    } else {
                        try await library.deleteChannels(for: id)
                    }
                } catch { rollbackFailed = true }
            }
            if gate == nil { restoreSource(old, status: oldStatus) }
            if !(await persist()) { rollbackFailed = true }
            if rollbackFailed { libraryProblem = .storage }
            throw (error as? SourceProblem) ?? SourceProblem.storage
        }
    }

    private func applyEdit(at index: Int, parsed: Parsed, secrets: SourceSecrets) {
        let id = sources[index].id
        if sources[index].name != parsed.name { bumpIfEnabled(id) }
        sources[index].name = parsed.name
        sources[index].kind = parsed.kind
        sources[index].xtreamServer = parsed.server
        sources[index].xtreamUsername = parsed.username
        sources[index].hasGuideOverride = secrets.guideOverrideURL != nil
    }

    private func restoreSource(_ old: Source, status: SourceStatus?) {
        if let current = sources.firstIndex(where: { $0.id == old.id }) {
            sources[current] = old
            statuses[old.id] = status
            bumpIfEnabled(old.id)
        }
    }

    /// True when a connection edit cannot show in the synced stamps (the stamps cover the server origin and a
    /// non-email username): a path-only server edit, an email username, a password, an M3U URL, a guide override.
    /// Conservative: when in doubt this says true, which only costs an extra fencing generation.
    private static func isStampInvisible(old: Source, new: Source) -> Bool {
        func origin(_ url: URL?) -> String? {
            guard let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased() else { return nil }
            return "\(scheme)://\(host):\(parts.port.map(String.init) ?? "")"
        }
        let emailShaped = (old.xtreamUsername?.contains("@") ?? false) || (new.xtreamUsername?.contains("@") ?? false)
        let serverMoved = origin(old.xtreamServer) != origin(new.xtreamServer)
        let usernameMoved = old.xtreamUsername != new.xtreamUsername && !emailShaped
        return !(serverMoved || usernameMoved)
    }

    /// The source as editable fields. The password is never returned.
    func draft(for id: SourceID) async -> SourceDraft? {
        guard let source = sources.first(where: { $0.id == id }) else { return nil }
        let secrets = try? await library.secrets(for: id)
        return SourceDraft(
            name: source.name,
            kind: source.kind,
            m3uURL: secrets?.m3uURL?.absoluteString ?? "",
            xtreamServer: source.xtreamServer?.absoluteString ?? "",
            xtreamUsername: source.xtreamUsername ?? "",
            xtreamPassword: "",
            guideOverride: secrets?.guideOverrideURL?.absoluteString ?? "")
    }

    /// Drops the check in progress: later callbacks from it are ignored and its progress disappears at once.
    func cancelCheck() {
        checkToken = UUID()
        checkLoadToken = nil
        setCheckProgress(nil)
    }

    func previousChannelCount(for id: SourceID) -> Int? {
        guard let count = statuses[id]?.channelCount, count > 0 else { return nil }
        return count
    }

    func setEnabled(_ enabled: Bool, id: SourceID) async {
        guard !isReadOnly else { return }
        await beginEdit()
        await performSetEnabled(enabled, id: id)
        await endEdit()
    }

    private func performSetEnabled(_ enabled: Bool, id: SourceID) async {
        guard let index = sources.firstIndex(where: { $0.id == id }), sources[index].isEnabled != enabled else { return }
        sources[index].isEnabled = enabled
        // Stop the refresh and its progress now: nothing may land while the save is in flight.
        let wasRefreshing = !enabled && refreshTasks[id] != nil
        if !enabled { cancelRefresh(id) }
        guard await persist() else {
            if let current = sources.firstIndex(where: { $0.id == id }) { sources[current].isEnabled = !enabled }
            // A reader during the save may have cached the tentative state.
            contentRevision += 1
            if wasRefreshing { _ = startRefresh(id, forceChannels: true, forceGuide: true) }
            return
        }
        contentRevision += 1
        onLocalChange?(sources, [])
        if enabled { _ = startRefresh(id, forceChannels: false, forceGuide: false) }
    }

    /// Persists the shorter list (with the id marked pending) first; if that fails nothing is touched.
    /// Cleanup then runs; if it fails the id stays pending and is retried at the next launch.
    func delete(_ id: SourceID) async {
        guard !isReadOnly else { return }
        await beginEdit()
        await performDelete(id)
        await endEdit()
    }

    private func performDelete(_ id: SourceID) async {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        let removed = sources[index]
        let removedStatus = statuses[id]
        sources.remove(at: index)
        statuses[id] = nil
        pendingDeletions.append(id)
        // Stop the refresh and its progress now: nothing may land while the save is in flight.
        let wasRefreshing = refreshTasks[id] != nil
        cancelRefresh(id)
        guard await persist() else {
            pendingDeletions.removeAll { $0 == id }
            sources.insert(removed, at: min(index, sources.count))
            statuses[id] = removedStatus
            if wasRefreshing { _ = startRefresh(id, forceChannels: true, forceGuide: true) }
            return
        }
        contentRevision += 1
        await credentialGate?.sourceRemoved(removed, byLocalUser: true)
        onLocalChange?(sources, [id])
        if !(await finishDeletion(id)) { libraryProblem = .storage }
    }

    /// Removes secrets and cache; on success drops the id from the pending list. `false` when it stays pending.
    private func finishDeletion(_ id: SourceID) async -> Bool {
        do {
            try await library.delete(id)
        } catch {
            return false
        }
        pendingDeletions.removeAll { $0 == id }
        _ = await persist()
        return true
    }

    private func retryPendingDeletions() async {
        guard !isReadOnly, !pendingDeletions.isEmpty else { return }
        var allDone = true
        for id in pendingDeletions where !(await finishDeletion(id)) { allDone = false }
        if !allDone { libraryProblem = .storage }
    }

    func move(fromOffsets: IndexSet, toOffset: Int) async {
        guard !isReadOnly else { return }
        await beginEdit()
        await performMove(fromOffsets: fromOffsets, toOffset: toOffset)
        await endEdit()
    }

    private func performMove(fromOffsets: IndexSet, toOffset: Int) async {
        let previousOrder = sources.map(\.id)
        sources.move(fromOffsets: fromOffsets, toOffset: toOffset)
        let producedOrder = sources.map(\.id)
        guard await persist() else {
            // A reader during the save may have cached the tentative order.
            contentRevision += 1
            // A newer move may have reordered the list while this save was in flight: leave that alone.
            guard sources.map(\.id) == producedOrder else { return }
            let position = Dictionary(uniqueKeysWithValues: previousOrder.enumerated().map { ($1, $0) })
            sources.sort { (position[$0.id] ?? .max) < (position[$1.id] ?? .max) }
            return
        }
        contentRevision += 1
        if producedOrder != previousOrder { onLocalChange?(sources, []) }
    }

    // MARK: Sync

    /// Applies the source list the sync engine merged. `true` = applied, queued behind a user commit, or nothing
    /// to do; `false` = refused (not loaded yet, or read-only: an unreadable `sources.json` stays protected and the
    /// coordinator retries next launch) or the save failed (everything is rolled back).
    ///
    /// The incoming list is the wire projection (origin-only servers, maybe an empty name, maybe no username) and
    /// NEVER overwrites a richer local value: only fields whose projected value really differs are applied.
    /// An empty name, a missing username, or a server whose origin equals the local one (so a local subpath
    /// stays) change nothing; a source the engine did not mark `added` is never created; deletes only come from
    /// `effects.deleted`. A no-op apply publishes and saves nothing. It never calls `onLocalChange`.
    ///
    /// While a user add/update/enable/delete/move is in flight the snapshot is queued (the latest wins, effects
    /// accumulate) and applied right after it ends; user commits in turn wait for a running apply.
    ///
    /// A snapshot whose save fails is RE-QUEUED (a newer arrival replaces its snapshot and inherits its effects),
    /// because the engine already baselined that merge: the next drain (the next `applySynced` or the end of the
    /// next user commit) retries it. Nothing is persisted: after a restart the engine's rolled-back pre-pass
    /// state re-merges with identical effects.
    ///
    /// TASK 9 POINTER: the coordinator must not publish local snapshots to the engine while an apply is
    /// pending or failed. On `false`, re-deliver the apply first, then resume local publishing.
    ///
    /// Starvation: user commits wait for a running apply and an apply waits for in-flight commits, so a steady
    /// stream of sync passes could delay a user edit. Accepted as unlikely (each apply is one short save).
    @discardableResult
    func applySynced(_ synced: [Source], effects: SourcesApplyEffects) async -> Bool {
        guard !isReadOnly, hasLoaded else { return false }
        queuedSync = (
            synced, queuedSync.map { $0.effects.union(effects) } ?? effects, queuedSync?.baseline ?? sources)
        guard editsInFlight == 0 else { return true }
        return await drainQueuedSync()
    }

    /// Applies the connection a secrets record was written for (Task 9's `SecretSyncService` applier): the full
    /// server and the username of `updated`, which the coordinator derived with `SecretPayload.adopting`/`filling`.
    /// `applySynced` cannot do this (it never overwrites a richer local value, and a same-origin path edit is not
    /// visible in the wire projection). Only `xtreamServer` and `xtreamUsername` of an existing Xtream source change;
    /// nothing else is touched, no refresh is started (the caller forces one once the credentials are bound), and
    /// `onLocalChange` never fires (the synced stamps do not move). Runs as an edit so it never interleaves with a
    /// user commit or a synced apply. `false` = refused (read-only, not loaded, unknown source, failed binding
    /// check) or the save failed (rolled back); `true` also when nothing differed.
    ///
    /// TRUST BOUNDARY: this method replaces a source's endpoint, so it must never run on a caller's say-so alone.
    /// `binding` is evaluated INSIDE the edit, after any user commit or synced apply ahead of it finished and
    /// immediately before the write; it must re-verify that the record being adopted still belongs to the source's
    /// CURRENT synced connection (the coordinator compares the record's pair with the current KVS projection pair).
    /// A `false` answer writes nothing and returns `false`. The default accepts everything and exists only for
    /// stores with no sync wiring (tests); the coordinator always passes a real check.
    func applyConnection(of updated: Source, verifying binding: @MainActor () async -> Bool = { true }) async -> Bool {
        guard !isReadOnly, hasLoaded else { return false }
        await beginEdit()
        let result: Bool
        if await binding() {
            result = await performConnectionApply(updated)
        } else {
            result = false
        }
        await endEdit()
        return result
    }

    private func performConnectionApply(_ updated: Source) async -> Bool {
        guard let index = sources.firstIndex(where: { $0.id == updated.id }), sources[index].kind == updated.kind else {
            return false
        }
        let before = sources[index]
        guard before.xtreamServer != updated.xtreamServer || before.xtreamUsername != updated.xtreamUsername else {
            return true
        }
        sources[index].xtreamServer = updated.xtreamServer
        sources[index].xtreamUsername = updated.xtreamUsername
        guard await persist() else {
            if let current = sources.firstIndex(where: { $0.id == updated.id }) { sources[current] = before }
            return false
        }
        return true
    }

    private func beginEdit() async {
        while let running = syncApplyTask { _ = await running.value }
        editsInFlight += 1
    }

    private func endEdit() async {
        editsInFlight -= 1
        await drainQueuedSync()
    }

    @discardableResult
    private func drainQueuedSync() async -> Bool {
        if let running = syncApplyTask { return await running.value }
        guard queuedSync != nil, editsInFlight == 0 else { return true }
        let task = Task { () -> Bool in
            var applied = true
            while self.editsInFlight == 0, let job = self.queuedSync {
                self.queuedSync = nil
                applied = await self.performSynced(job.sources, effects: job.effects, baseline: job.baseline)
                if !applied, !self.isReadOnly {
                    // The save failed and was rolled back: keep the job for the next drain (latest snapshot
                    // wins, effects accumulate) instead of dropping a merge the engine already baselined.
                    self.queuedSync = (
                        self.queuedSync?.sources ?? job.sources,
                        self.queuedSync.map { job.effects.union($0.effects) } ?? job.effects,
                        job.baseline)
                    break
                }
            }
            self.syncApplyTask = nil
            return applied
        }
        syncApplyTask = task
        return await task.value
    }

    private func performSynced(
        _ synced: [Source], effects: SourcesApplyEffects, baseline: [Source]
    ) async -> Bool {
        guard !isReadOnly else { return false }
        let beforeSources = sources
        let beforeStatuses = statuses
        let beforePending = pendingDeletions
        let baselineByID = Dictionary(baseline.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // The snapshot was computed before any newer local edit: rebase it on the LIVE store. A field the live
        // source moved off the delivery baseline keeps its live value (the edit publishes and wins through its
        // own stamp); a source the user added since is untouched; remote changes to everything else still land.
        let liveByID = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let remoteByID = Dictionary(
            synced.map { remote in
                (remote.id, Self.rebased(remote, onto: liveByID[remote.id], baseline: baselineByID[remote.id]))
            },
            uniquingKeysWith: { first, _ in first })

        var newSources = sources
        var newStatuses = statuses
        var newPending = pendingDeletions
        var removed: [Source] = []
        var added: [SourceID] = []
        var connectionTouched: Set<SourceID> = []
        var disabled: Set<SourceID> = []
        var enabled: Set<SourceID> = []
        var contentChanged = false

        for id in effects.deleted.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString }) {
            guard let index = newSources.firstIndex(where: { $0.id == id }) else { continue }
            removed.append(newSources.remove(at: index))
            newStatuses[id] = nil
            if !newPending.contains(id) { newPending.append(id) }
            contentChanged = true
        }

        for index in newSources.indices {
            guard let remote = remoteByID[newSources[index].id] else { continue }
            let diff = Self.applyProjectedDiff(of: remote, to: &newSources[index])
            let local = newSources[index]
            if diff.connection { connectionTouched.insert(local.id) }
            if diff.enabled {
                if local.isEnabled { enabled.insert(local.id) } else { disabled.insert(local.id) }
                contentChanged = true
            }
            if diff.name, local.isEnabled { contentChanged = true }
        }

        for remote in synced
        where effects.added.contains(remote.id) && !effects.deleted.contains(remote.id)
            && !newPending.contains(remote.id) && !newSources.contains(where: { $0.id == remote.id }) {
            var source = remote
            if source.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                source.name = source.xtreamServer?.host() ?? (source.kind == .m3u ? "Playlist" : "Xtream")
            }
            newSources.append(source)
            newStatuses[source.id] = .empty
            added.append(source.id)
            if source.isEnabled { contentChanged = true }
        }

        // A reorder is applied only while the user has not moved the sources since delivery.
        let baselineOrder = baseline.map(\.id).filter { liveByID[$0] != nil }
        let userMoved = sources.map(\.id).filter { baselineByID[$0] != nil } != baselineOrder
        if (effects.reordered && !userMoved) || (!added.isEmpty && !userMoved) {
            let position = Dictionary(synced.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
            let known = newSources.filter { position[$0.id] != nil }.sorted { position[$0.id]! < position[$1.id]! }
            let reordered = known + newSources.filter { position[$0.id] == nil }
            if reordered.map(\.id) != newSources.map(\.id) {
                newSources = reordered
                contentChanged = true
            }
        }

        guard newSources != sources || newStatuses != statuses || newPending != pendingDeletions else { return true }

        // Nothing may land for a source that is going away or being switched off while the save is in flight.
        let wasRefreshing = Set((removed.map(\.id) + Array(disabled)).filter { refreshTasks[$0] != nil })
        for id in removed.map(\.id) + Array(disabled) { cancelRefresh(id) }
        sources = newSources
        statuses = newStatuses
        pendingDeletions = newPending

        guard await persist() else {
            // Only this apply's own changes are undone; statuses a refresh wrote meanwhile stay.
            sources = beforeSources
            pendingDeletions = beforePending
            for source in removed { statuses[source.id] = beforeStatuses[source.id] }
            for id in added { statuses[id] = nil }
            contentRevision += 1
            for id in wasRefreshing where sources.first(where: { $0.id == id })?.isEnabled == true {
                _ = startRefresh(id, forceChannels: true, forceGuide: true)
            }
            return false
        }
        if contentChanged { contentRevision += 1 }

        for source in removed {
            await credentialGate?.sourceRemoved(source, byLocalUser: false)
            if !(await finishDeletion(source.id)) { libraryProblem = .storage }
        }

        // A new or connection-changed source loads once, forced, only while enabled AND the gate allows it
        // (credentials that belong to its connection are present). Newly enabled ones get the normal pass.
        for id in added + connectionTouched.sorted(by: { $0.rawValue.uuidString < $1.rawValue.uuidString })
        where sources.first(where: { $0.id == id })?.isEnabled == true {
            if await isGateDenied(id) { continue }
            _ = startRefresh(id, forceChannels: true, forceGuide: true)
        }
        for id in enabled.subtracting(added).subtracting(connectionTouched) {
            _ = startRefresh(id, forceChannels: false, forceGuide: false)
        }
        return true
    }

    /// `remote` with every field the live source has changed since the delivery baseline replaced by the live
    /// value (so the projection diff sees nothing there). A source with no baseline is the user's own: all live.
    private static func rebased(_ remote: Source, onto live: Source?, baseline: Source?) -> Source {
        guard let live else { return remote }
        guard let baseline else { return live }
        var result = remote
        if live.name != baseline.name { result.name = live.name }
        if live.kind != baseline.kind { result.kind = live.kind }
        if live.xtreamServer != baseline.xtreamServer { result.xtreamServer = live.xtreamServer }
        if live.xtreamUsername != baseline.xtreamUsername { result.xtreamUsername = live.xtreamUsername }
        if live.hasGuideOverride != baseline.hasGuideOverride { result.hasGuideOverride = live.hasGuideOverride }
        if live.isEnabled != baseline.isEnabled { result.isEnabled = live.isEnabled }
        return result
    }

    /// Applies to `local` only the fields of the projected `remote` that really differ and cannot be a projection
    /// artifact: a non-empty name, the kind, a server whose origin differs, a username the remote has, the
    /// guide-override flag, and the enabled flag.
    private static func applyProjectedDiff(
        of remote: Source, to local: inout Source
    ) -> (name: Bool, connection: Bool, enabled: Bool) {
        var name = false, connection = false, enabled = false
        if !remote.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, remote.name != local.name {
            local.name = remote.name
            name = true
        }
        if remote.kind != local.kind {
            local.kind = remote.kind
            connection = true
            if remote.kind == .m3u {
                local.xtreamServer = nil
                local.xtreamUsername = nil
            }
        }
        if local.kind == .xtream {
            if let server = remote.xtreamServer, origin(of: server) != origin(of: local.xtreamServer) {
                local.xtreamServer = server
                connection = true
            }
            if let username = remote.xtreamUsername, !username.isEmpty, username != local.xtreamUsername {
                local.xtreamUsername = username
                connection = true
            }
        }
        if remote.hasGuideOverride != local.hasGuideOverride {
            local.hasGuideOverride = remote.hasGuideOverride
            connection = true
        }
        if remote.isEnabled != local.isEnabled {
            local.isEnabled = remote.isEnabled
            enabled = true
        }
        return (name, connection, enabled)
    }

    private static func origin(of url: URL?) -> String? {
        guard let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), let host = parts.host?.lowercased() else { return nil }
        return "\(scheme)://\(host):\(parts.port.map(String.init) ?? "")"
    }

    // MARK: Refreshing

    func refresh(_ id: SourceID, force: Bool) async {
        await startRefresh(id, forceChannels: force, forceGuide: force)?.value
    }

    func refreshIfNeeded() async {
        for source in sources where source.isEnabled {
            await refresh(source.id, force: false)
        }
    }

    /// Resolves when the source's in-flight refresh (if any) has finished.
    func waitForRefresh(_ id: SourceID) async {
        await refreshTasks[id]?.task.value
        for entry in detachedTasks.values where entry.id == id { await entry.task.value }
    }

    // MARK: Content

    /// Enabled sources in priority order (`order` 0…), cached per `contentRevision`.
    func matchContent() async -> [SourceContent] {
        let revision = contentRevision
        if contentCacheRevision == revision { return contentCache }
        var result: [SourceContent] = []
        for (order, source) in sources.filter(\.isEnabled).enumerated() {
            guard let cache = try? await library.cache(for: source.id) else { continue }
            result.append(SourceContent(
                sourceID: source.id, sourceName: source.name, order: order, channels: cache.channels,
                guideChannelIDs: Set(cache.guideChannels.map(\.id)), programmes: cache.programmes))
        }
        contentCache = result
        contentCacheRevision = revision
        return result
    }

    func channels() async -> [Channel] {
        await matchContent().flatMap(\.channels)
    }

    func programmes() async -> [Programme] {
        await matchContent().flatMap(\.programmes)
    }

    // MARK: Refresh workflow

    private func startRefresh(_ id: SourceID, forceChannels: Bool, forceGuide: Bool) -> Task<Void, Never>? {
        if let existing = refreshTasks[id] { return existing.task }
        guard !connectionEditing.contains(id) else { return nil }
        guard sources.first(where: { $0.id == id })?.isEnabled == true else { return nil }
        let status = statuses[id] ?? .empty
        let intervals = refreshIntervals()
        guard forceChannels || forceGuide
            || SourceRefreshPolicy.needsChannels(status, now: now(), intervals: intervals)
            || SourceRefreshPolicy.needsGuide(status, now: now(), intervals: intervals)
        else { return nil }

        let token = UUID()
        refreshing.insert(id)
        let task = Task { await self.runRefresh(id, token: token, forceChannels: forceChannels, forceGuide: forceGuide) }
        refreshTasks[id] = (token, task)
        return task
    }

    private func cancelRefresh(_ id: SourceID) {
        if let entry = refreshTasks[id] {
            entry.task.cancel()
            detachedTasks[entry.token] = (id, entry.task)
        }
        refreshTasks[id] = nil
        refreshing.remove(id)
        refreshLoadTokens[id] = nil
        setRefreshProgress(id, nil)
    }

    private func isLive(_ id: SourceID, _ token: UUID?) -> Bool {
        guard let token else { return true }
        return !Task.isCancelled && refreshTasks[id]?.token == token
            && sources.first(where: { $0.id == id })?.isEnabled == true
    }

    private func runRefresh(_ id: SourceID, token: UUID, forceChannels: Bool, forceGuide: Bool) async {
        defer {
            detachedTasks[token] = nil
            if refreshTasks[id]?.token == token {
                refreshTasks[id] = nil
                refreshing.remove(id)
            }
        }
        guard let status = statuses[id] else { return }
        if forceChannels || SourceRefreshPolicy.needsChannels(status, now: now(), intervals: refreshIntervals()) {
            await refreshChannels(id, token: token)
        }
        guard isLive(id, token), let updated = statuses[id] else { return }
        if updated.channelsProblem == .credentialsMissing { return }
        if forceGuide || SourceRefreshPolicy.needsGuide(updated, now: now(), intervals: refreshIntervals()) {
            await refreshGuide(id, token: token)
        }
    }

    private func refreshChannels(_ id: SourceID, token: UUID) async {
        let secrets: SourceSecrets?
        do {
            secrets = try await library.secrets(for: id)
        } catch {
            // The secret store couldn't be read: that's a storage problem, not missing credentials.
            guard isLive(id, token) else { return }
            setProblem(id) { $0.channelsProblem = .storage }
            await persistIfLive(id, token)
            return
        }
        guard isLive(id, token),
              let source = sources.first(where: { $0.id == id }),
              let configuration = Self.configuration(for: source, secrets: secrets)
        else {
            if isLive(id, token) { setProblem(id) { $0.channelsProblem = .credentialsMissing } }
            await persistIfLive(id, token)
            return
        }
        // The gate is the last thing asked before the request: credentials that don't belong to the source's
        // current connection never reach the provider.
        if await isGateDenied(id) {
            guard isLive(id, token) else { return }
            setProblem(id) { $0.channelsProblem = .credentialsMissing }
            await persistIfLive(id, token)
            return
        }
        guard isLive(id, token) else { return }
        let load: ChannelLoad
        let loadToken = UUID()
        refreshLoadTokens[id] = loadToken
        setRefreshProgress(id, .connecting(source.kind, startedAt: .now))
        defer {
            if refreshTasks[id]?.token == token {
                refreshLoadTokens[id] = nil
                setRefreshProgress(id, nil)
            }
        }
        do {
            load = try await loading.loadChannels(configuration, sourceID: id) { update in
                Task { @MainActor in self.applyRefreshProgress(update, id: id, token: token, loadToken: loadToken) }
            }
            if refreshLoadTokens[id] == loadToken { refreshLoadTokens[id] = nil }
        } catch {
            if refreshLoadTokens[id] == loadToken { refreshLoadTokens[id] = nil }
            guard isLive(id, token) else { return }
            if let problem = Self.problem(from: error, fallback: .unreachable) {
                setProblem(id) { $0.channelsProblem = problem }
            }
            await persistIfLive(id, token)
            return
        }
        guard isLive(id, token) else { return }
        setRefreshProgress(id, Self.saving(load.channels.count, after: refreshProgress[id], kind: source.kind))
        do {
            try await commitChannels(id: id, load: load, token: token)
        } catch {
            guard isLive(id, token) else { return }
            setProblem(id) { $0.channelsProblem = .storage }
        }
        await persistIfLive(id, token)
    }

    private func refreshGuide(_ id: SourceID, token: UUID) async {
        let secrets: SourceSecrets?
        let cache: SourceCache?
        do {
            secrets = try await library.secrets(for: id)
            cache = try await library.cache(for: id)
        } catch {
            // Reading the secret store or the cache failed: a storage problem, not a guide problem.
            guard isLive(id, token) else { return }
            setProblem(id) { $0.guideProblem = .storage }
            await persistIfLive(id, token)
            return
        }
        guard let secrets else {
            guard isLive(id, token) else { return }
            setProblem(id) { $0.guideProblem = .credentialsMissing }
            await persistIfLive(id, token)
            return
        }
        do {
            let discovered = cache?.discoveredGuideURLs ?? []
            let urls = GuideURLs.candidates(override: secrets.guideOverrideURL, discovered: discovered)
            guard isLive(id, token) else { return }

            guard !urls.isEmpty else {
                // Nothing to download (an M3U without a guide address): not an error.
                setProblem(id) {
                    $0.guideProblem = nil
                    $0.guideRefreshedAt = self.now()
                }
                await persistIfLive(id, token)
                return
            }

            if await isGateDenied(id) {
                guard isLive(id, token) else { return }
                setProblem(id) { $0.guideProblem = .credentialsMissing }
                await persistIfLive(id, token)
                return
            }
            guard isLive(id, token) else { return }

            let load = try await loading.loadGuide(urls: urls, window: GuideWindow.around(now: now(), calendar: calendar))
            guard isLive(id, token) else { return }
            let relinked = GuideLinker.link(cache?.channels ?? [], to: load.guide.channels)
            let programmeCount = load.guide.programmes.count
            let date = now()

            // Guide first: if the guide write fails nothing changed; if only the channel write fails the guide
            // is new and the stored links are stale (consumers treat unknown guide ids as unlinked).
            do {
                try await library.saveGuide(channels: load.guide.channels, programmes: load.guide.programmes, for: id)
            } catch {
                guard isLive(id, token) else { return }
                setProblem(id) { $0.guideProblem = .storage }
                await persistIfLive(id, token)
                return
            }
            guard isLive(id, token) else { return }
            var channelsSaved = true
            if let cache, !cache.channels.isEmpty {
                do {
                    try await library.saveChannels(relinked, discoveredGuideURLs: discovered, for: id)
                } catch {
                    channelsSaved = false
                }
                guard isLive(id, token) else { return }
            }
            let linked = relinked.count { $0.guideChannelID != nil }
            setProblem(id) {
                $0.programmeCount = programmeCount
                $0.guideRefreshedAt = date
                if channelsSaved {
                    $0.linkedChannelCount = linked
                    $0.guideProblem = nil
                } else {
                    $0.guideProblem = .storage
                }
            }
            bumpIfEnabled(id)
        } catch {
            guard isLive(id, token) else { return }
            if let problem = Self.problem(from: error, fallback: .guideUnavailable) {
                setProblem(id) { $0.guideProblem = problem }
            }
        }
        await persistIfLive(id, token)
    }

    /// Links `load` against the cached guide channels, saves it, and updates the status. Throws on storage failure.
    private func commitChannels(id: SourceID, load: ChannelLoad, token: UUID?) async throws {
        let cache = try await library.cache(for: id)
        let guideChannels = cache?.guideChannels ?? []
        let linked = guideChannels.isEmpty ? load.channels : GuideLinker.link(load.channels, to: guideChannels)
        guard isLive(id, token) else { return }
        try await library.saveChannels(linked, discoveredGuideURLs: load.guideURLs, for: id)
        guard isLive(id, token) else { return }
        let count = linked.count
        let linkedCount = linked.count { $0.guideChannelID != nil }
        let date = now()
        setProblem(id) {
            $0.channelCount = count
            $0.linkedChannelCount = linkedCount
            $0.channelsRefreshedAt = date
            $0.accountExpiresAt = load.account?.expiresAt
            $0.maxConnections = load.account?.maxConnections
            $0.channelsProblem = nil
        }
        bumpIfEnabled(id)
    }

    private func isGateDenied(_ id: SourceID) async -> Bool {
        await awaitExpectedGate()
        guard let gate = credentialGate else { return false }
        return !(await gate.mayRequest(sourceID: id))
    }

    private func setProblem(_ id: SourceID, _ change: (inout SourceStatus) -> Void) {
        guard sources.contains(where: { $0.id == id }) else { return }
        var status = statuses[id] ?? .empty
        change(&status)
        statuses[id] = status
    }

    private func bumpIfEnabled(_ id: SourceID) {
        if sources.first(where: { $0.id == id })?.isEnabled == true { contentRevision += 1 }
    }

    private func validate(_ parsed: Parsed, sourceID: SourceID, token: UUID) async throws -> ChannelLoad {
        let load: ChannelLoad
        let loadToken = UUID()
        if checkToken == token { checkLoadToken = loadToken }
        do {
            load = try await loading.loadChannels(parsed.configuration, sourceID: sourceID) { update in
                Task { @MainActor in self.applyCheckProgress(update, token: token, loadToken: loadToken) }
            }
            if checkLoadToken == loadToken { checkLoadToken = nil }
        } catch {
            if checkLoadToken == loadToken { checkLoadToken = nil }
            throw Self.problem(from: error, fallback: .unreachable) ?? CancellationError()
        }
        if checkToken == token {
            setCheckProgress(Self.saving(load.channels.count, after: checkProgress, kind: parsed.kind))
        }
        return load
    }

    // MARK: Progress

    private func beginCheck() -> UUID {
        let token = UUID()
        checkToken = token
        checkLoadToken = nil
        setCheckProgress(nil)
        return token
    }

    private func endCheck(_ token: UUID) {
        if checkToken == token { setCheckProgress(nil) }
    }

    private func applyCheckProgress(_ update: LoadProgress, token: UUID, loadToken: UUID) {
        guard checkToken == token, checkLoadToken == loadToken, checkProgress?.phase != .saving else { return }
        setCheckProgress(update)
    }

    private func applyRefreshProgress(_ update: LoadProgress, id: SourceID, token: UUID, loadToken: UUID) {
        guard refreshTasks[id]?.token == token, refreshLoadTokens[id] == loadToken, refreshProgress[id]?.phase != .saving else { return }
        setRefreshProgress(id, update)
    }

    private func setCheckProgress(_ value: LoadProgress?) {
        if checkProgress != value { checkProgress = value }
    }

    private func setRefreshProgress(_ id: SourceID, _ value: LoadProgress?) {
        if refreshProgress[id] != value { refreshProgress[id] = value }
    }

    private static func saving(_ count: Int, after previous: LoadProgress?, kind: SourceKind) -> LoadProgress {
        LoadProgress(
            phase: .saving, kind: kind, channels: count, bytesReceived: previous?.bytesReceived ?? 0,
            bytesExpected: nil, startedAt: previous?.startedAt ?? .now)
    }

    // MARK: Persistence

    /// Serialized: each write waits for the previous one and saves the latest state.
    private func persist() async -> Bool {
        guard !isReadOnly else { return false }
        let previous = persistTask
        let task = Task { () -> Bool in
            _ = await previous?.value
            let saved = await self.writeLibrary()
            self.libraryProblem = saved ? nil : .storage
            return saved
        }
        persistTask = task
        return await task.value
    }

    private func persistIfLive(_ id: SourceID, _ token: UUID) async {
        guard isLive(id, token) else { return }
        _ = await persist()
    }

    private func writeLibrary() async -> Bool {
        do {
            try await library.save(sources: sources, statuses: statuses, pendingDeletions: pendingDeletions)
            return true
        } catch {
            return false
        }
    }

    // MARK: Parsing

    private struct Parsed {
        var name: String
        var kind: SourceKind
        var server: URL?
        var username: String?
        var secrets: SourceSecrets

        var configuration: SourceConfiguration {
            let override = secrets.guideOverrideURL
            switch kind {
            case .m3u:
                // `parse` guarantees these.
                return .m3u(url: secrets.m3uURL ?? URL(fileURLWithPath: "/"), guideOverride: override)
            case .xtream:
                return .xtream(
                    XtreamCredentials(
                        server: server ?? URL(fileURLWithPath: "/"), username: username ?? "",
                        password: secrets.xtreamPassword ?? ""),
                    guideOverride: override)
            }
        }
    }

    private static func parse(_ draft: SourceDraft, existing: SourceSecrets?) throws -> Parsed {
        var override: URL?
        if !draft.guideOverride.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let url = httpURL(draft.guideOverride) else { throw SourceProblem.invalidAddress }
            override = url
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch draft.kind {
        case .m3u:
            guard let url = httpURL(draft.m3uURL) else { throw SourceProblem.invalidAddress }
            return Parsed(
                name: name.isEmpty ? (url.host() ?? "Playlist") : name, kind: .m3u, server: nil, username: nil,
                secrets: SourceSecrets(m3uURL: url, guideOverrideURL: override))
        case .xtream:
            let server = try XtreamServer.normalize(draft.xtreamServer)
            let username = draft.xtreamUsername.trimmingCharacters(in: .whitespacesAndNewlines)
            let password = draft.xtreamPassword.isEmpty ? existing?.xtreamPassword : draft.xtreamPassword
            guard !username.isEmpty, let password, !password.isEmpty else { throw SourceProblem.credentialsMissing }
            return Parsed(
                name: name.isEmpty ? (server.host() ?? "Xtream") : name, kind: .xtream, server: server,
                username: username, secrets: SourceSecrets(xtreamPassword: password, guideOverrideURL: override))
        }
    }

    private static func httpURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty
        else { return nil }
        return url
    }

    private static func configuration(for source: Source, secrets: SourceSecrets?) -> SourceConfiguration? {
        guard let secrets else { return nil }
        switch source.kind {
        case .m3u:
            guard let url = secrets.m3uURL else { return nil }
            return .m3u(url: url, guideOverride: secrets.guideOverrideURL)
        case .xtream:
            guard let server = source.xtreamServer, let username = source.xtreamUsername,
                  let password = secrets.xtreamPassword
            else { return nil }
            return .xtream(
                XtreamCredentials(server: server, username: username, password: password),
                guideOverride: secrets.guideOverrideURL)
        }
    }

    /// `nil` means cancellation: stop silently.
    private static func problem(from error: any Error, fallback: SourceProblem) -> SourceProblem? {
        if error is CancellationError { return nil }
        return (error as? SourceProblem) ?? fallback
    }
}

#if DEBUG
extension SourcesStore {
    /// Previews only: shows state without touching disk or network.
    func seedForPreview(sources: [Source], statuses: [SourceID: SourceStatus], refreshing: Set<SourceID>) {
        self.sources = sources
        self.statuses = statuses
        self.refreshing = refreshing
    }
}
#endif
