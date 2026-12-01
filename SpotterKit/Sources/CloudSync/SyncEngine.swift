import Foundation
import SpotterModels
import Storage

/// Pull, merge, report, push: the whole sync algorithm over the key-value seam, with no UI and no Keychain.
///
/// ## Contract for the coordinator (Task 9)
/// - Call `start(local:)` first. It loads `SyncLocalState`, SAVES IT AT ONCE (so the `DeviceID` is stable on disk
///   before anything is stamped), builds the clock from the persisted `lastStamp` and syncs. Every other call is
///   inert before `start`.
/// - Every stamp comes from `stamp()`, which ticks the clock and persists `lastStamp` BEFORE returning it
///   (write-ahead). Nothing else can obtain a stamp, so a restart can never reissue one. If that save fails the
///   engine carries on (best effort; the in-memory clock still never goes backwards).
/// - Report local edits with `localChanged(_:)` and key-value notifications with `remoteChanged(_:local:)`; apply
///   each returned `SyncEngineOutcome` to the local stores (keep-local rules on top, Task 8/9). The engine assumes
///   the outcome was applied: its notion of "what the local stores held last" moves to the outcome's values.
/// - Calls are serialized internally (an operation awaits the state store), so they may be issued concurrently.
///
/// ## Rules the engine enforces
/// - First join (no stored document for a key) uses `joining`, never a merge against a seed, so local defaults
///   cannot outrank cloud values and absence is never deletion. A tombstone is created only for a source the
///   caller reports as deleted (or one that vanishes between two `localChanged` snapshots), never for one that is
///   merely missing (purge shape).
/// - Every pass reads, merges and only then writes, and writes a key only when its canonical body bytes differ from
///   the remote's (no ping-pong). Tombstones older than 90 days are pruned before every compare/write.
/// - DISABLED makes no key-value call at all (documents already joined keep stamping locally, so a later
///   re-enable merges). UNAVAILABLE and a held (unreadable) consent make no cloud call either.
/// - An account switch (D4) drops merge bases and conflict rows and pulls only: no write until the next explicit
///   local edit. Every push re-checks the account right before writing (the fence).
/// - Quota and newer-schema keys are never overwritten; they only set `availability`.
@MainActor
public final class SyncEngine {
    public private(set) var availability: SyncAvailability = .unavailable
    /// Open conflict rows (also persisted in `SyncLocalState`).
    public var conflicts: [SyncConflict] { state.conflicts }
    /// True while pushes are held after an account switch, until the next explicit local edit.
    public var isPushHeld: Bool { state.bases[SyncEngineStateKeys.pushHold] != nil }
    /// The canonical document bodies this device holds, by KVS key (for convergence checks).
    var documents: [String: Data] { state.documents }
    /// Test seam: runs right before the engine writes, after it decided to (used to flip the account mid-push).
    var beforePushForTesting: (@MainActor () -> Void)?

    private let kvs: any KeyValueSyncStoring
    private let account: any CloudAccountProbing
    private let stateStore: SyncLocalStateStore
    private let now: @Sendable () -> Date

    private var state = SyncLocalState()
    private var consent: SyncConsent = .held
    private var clock = HybridClock(device: .new(), last: nil)
    private var started = false
    private var lastLocal: SyncSnapshot?
    private var opStamp: SyncStamp?
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(
        store: any KeyValueSyncStoring, account: any CloudAccountProbing, state: SyncLocalStateStore,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.kvs = store
        self.account = account
        self.stateStore = state
        self.now = now
    }

    // MARK: Public API

    /// Loads state, persists it immediately (stable `DeviceID`), then syncs: the first join onto the cloud copy.
    /// The outcome carries whatever the cloud adds to (or restores into) the local stores.
    @discardableResult
    public func start(local: SyncSnapshot) async -> SyncEngineOutcome {
        await acquire()
        defer { release() }
        let load = await stateStore.load()
        state = load.state
        consent = load.consent
        try? await stateStore.save(state)  // before any tick: the DeviceID must be on disk first
        clock = HybridClock(device: state.device, last: state.lastStamp)
        started = true
        lastLocal = Self.cleared(local)
        let access = checkAccount()
        return await cycle(local: local, fingerprint: access.fingerprint, fresh: true)
    }

    /// Reports the local stores' current content. Records the edit (when documents are joined), then pulls,
    /// merges and pushes. An edit lifts the post-account-switch push hold, unless the switch was detected by
    /// this very call.
    @discardableResult
    public func localChanged(_ snapshot: SyncSnapshot) async -> SyncEngineOutcome {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        let previous = lastLocal ?? snapshot
        let changed = Self.cleared(snapshot) != Self.cleared(previous) || !snapshot.deletedSources.isEmpty
        let access = checkAccount()
        if changed {
            await record(from: previous, to: snapshot)
            if !access.switched { state.bases[SyncEngineStateKeys.pushHold] = nil }
        }
        lastLocal = Self.cleared(snapshot)
        await persist()
        return await cycle(local: snapshot, fingerprint: access.fingerprint, fresh: false)
    }

    /// Reacts to a key-value notification: merges what arrived, reports what changed locally, and writes back
    /// only when the merge differs from the remote bytes.
    @discardableResult
    public func remoteChanged(_ change: KeyValueSyncChange, local: SyncSnapshot) async -> SyncEngineOutcome {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        guard consent == .enabled else {
            availability = consent == .disabled ? .disabled : .unavailable
            return SyncEngineOutcome()
        }
        if change.reason == .quotaViolation {
            state.problem = .quotaExceeded
            availability = .problem(.quotaExceeded)
            await persist()
            return SyncEngineOutcome()
        }
        let access = checkAccount(force: change.reason == .accountChange)
        return await cycle(local: local, fingerprint: access.fingerprint, fresh: false)
    }

    /// Re-evaluates consent-independent conditions (account, quota, schema) and syncs now. For foreground
    /// triggers and for recovering from `unavailable`.
    @discardableResult
    public func refresh(local: SyncSnapshot) async -> SyncEngineOutcome {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        let access = checkAccount()
        return await cycle(local: local, fingerprint: access.fingerprint, fresh: false)
    }

    /// Turns sync on or off. Throws if the consent flag cannot be written (nothing changes then). Turning it on
    /// merges what was stamped while off; turning it off makes no key-value call.
    @discardableResult
    public func setEnabled(_ enabled: Bool, local: SyncSnapshot) async throws -> SyncEngineOutcome {
        await acquire()
        defer { release() }
        guard started else { return SyncEngineOutcome() }
        state = try await stateStore.setEnabled(enabled, in: state)
        consent = enabled ? .enabled : .disabled
        guard enabled else {
            availability = .disabled
            return SyncEngineOutcome()
        }
        let access = checkAccount()
        return await cycle(local: local, fingerprint: access.fingerprint, fresh: false)
    }

    /// Settles a conflict row. `useOther: false` keeps the winner (the row just goes). `useOther: true` restores
    /// the other side's value stamped FRESH, so it wins on every device. It is an explicit local edit.
    @discardableResult
    public func resolve(_ conflict: SyncConflict, useOther: Bool, local: SyncSnapshot) async -> SyncEngineOutcome {
        await acquire()
        defer { release() }
        guard started, let row = state.conflicts.first(where: { $0.id == conflict.id }) else { return SyncEngineOutcome() }
        let stashKey = SyncEngineStateKeys.conflictOther(row.id)
        let other = state.bases[stashKey].flatMap { try? SyncCoding.decode(SyncConflictOther.self, from: $0) }
        state.conflicts.removeAll { $0.id == row.id }
        state.bases[stashKey] = nil
        guard useOther, let other, var doc = stored(SyncKeys.sources, SourcesSyncDocument.self),
            let record = doc.records[row.sourceID]
        else {
            await persist()
            return SyncEngineOutcome()
        }
        let access = checkAccount()
        let stamp = await stamp()
        var source = record.source
        switch row.field {
        case .name: source.name = other.value ?? ""
        case .kind: if let raw = other.value, let kind = SourceKind(rawValue: raw) { source.kind = kind }
        case .xtreamServer: source.xtreamServer = other.value.flatMap(URL.init(string:))
        case .xtreamUsername: source.xtreamUsername = other.value
        }
        let projected = SourceSyncProjection.record(from: source, stamp: stamp)
        let before = doc
        doc.records[row.sourceID] = record.adopting(
            projected, name: row.field == .name, kind: row.field == .kind, server: row.field == .xtreamServer,
            username: row.field == .xtreamUsername)
        var effects = SourcesSyncMerge.effects(local: before, merged: doc)
        state.documents[SyncKeys.sources] = try? SyncCoding.encode(doc)
        if !access.switched { state.bases[SyncEngineStateKeys.pushHold] = nil }
        await persist()
        var adjusted = local
        if !effects.isEmpty { adjusted.sources = doc.sources }
        lastLocal = Self.cleared(adjusted)
        var outcome = await cycle(local: adjusted, fingerprint: access.fingerprint, fresh: false)
        effects = Self.union(effects, outcome.sourceEffects)
        outcome.sourceEffects = effects
        if !effects.isEmpty { outcome.sources = stored(SyncKeys.sources, SourcesSyncDocument.self)?.sources }
        return outcome
    }

    /// Drops a conflict row without touching any data.
    public func dismiss(_ conflict: SyncConflict) async {
        await acquire()
        defer { release() }
        guard started else { return }
        state.conflicts.removeAll { $0.id == conflict.id }
        state.bases[SyncEngineStateKeys.conflictOther(conflict.id)] = nil
        await persist()
    }

    // MARK: Stamps (the only way to obtain one)

    /// Ticks the clock and persists `lastStamp` BEFORE handing the stamp out (write-ahead), once per operation.
    private func stamp() async -> SyncStamp {
        if let opStamp { return opStamp }
        let stamp = clock.tick(now: now())
        state.lastStamp = stamp
        try? await stateStore.save(state)
        opStamp = stamp
        return stamp
    }

    private func observe(_ stamps: [SyncStamp]) {
        for stamp in stamps { clock.observe(stamp) }
    }

    // MARK: Account and consent

    private struct Access {
        var fingerprint: Data?
        var switched = false
    }

    /// Decides whether the cloud may be touched, and applies an account switch (D4) when one is seen.
    private func checkAccount(force: Bool = false) -> Access {
        guard consent == .enabled else {
            availability = consent == .disabled ? .disabled : .unavailable
            return Access(fingerprint: nil)
        }
        switch account.current() {
        case .unavailable:
            if force { applySwitch(to: nil) }
            availability = .unavailable
            return Access(fingerprint: nil, switched: force)
        case .available(let fingerprint):
            if force || (state.accountFingerprint != nil && state.accountFingerprint != fingerprint) {
                applySwitch(to: fingerprint)
                return Access(fingerprint: fingerprint, switched: true)
            }
            if state.accountFingerprint == nil { state.accountFingerprint = fingerprint }
            return Access(fingerprint: fingerprint)
        }
    }

    /// D4: drop merge bases (and the conflict rows built on them), forget the old account's quota state, and hold
    /// every push until the next explicit local edit, so account A's library is never copied into account B.
    private func applySwitch(to fingerprint: Data?) {
        state.bases = [:]
        state.conflicts = []
        state.problem = nil
        state.bases[SyncEngineStateKeys.pushHold] = Data([1])
        state.accountFingerprint = fingerprint
    }

    // MARK: Recording local edits

    private func record(from previous: SyncSnapshot, to snapshot: SyncSnapshot) async {
        let stamp = await stamp()
        if let doc = stored(SyncKeys.preferences, PreferencesSyncDocument.self) {
            let updated = doc.recording(from: previous.preferences, to: snapshot.preferences, stamp: stamp)
            state.documents[SyncKeys.preferences] = try? SyncCoding.encode(updated)
        }
        let currentIDs = Set(snapshot.sources.map(\.id))
        let removed = Set(previous.sources.map(\.id)).subtracting(currentIDs)
            .union(snapshot.deletedSources.subtracting(currentIDs))
        if var doc = stored(SyncKeys.sources, SourcesSyncDocument.self) {
            doc = doc.recording(from: previous.sources, to: snapshot.sources, stamp: stamp)
            for id in snapshot.deletedSources.subtracting(currentIDs) {
                guard let record = doc.records[id] else { continue }
                let effective = max(doc.tombstones[id] ?? stamp, stamp)
                guard effective > record.latestStamp else { continue }
                doc.records[id] = nil
                doc.tombstones[id] = effective
            }
            state.documents[SyncKeys.sources] = try? SyncCoding.encode(doc)
        }
        if var doc = stored(SyncKeys.overrides, OverridesSyncDocument.self) {
            doc = doc.recording(from: previous.overrides, to: snapshot.overrides, stamp: stamp)
            Self.removePins(of: removed, from: &doc, at: stamp)
            state.documents[SyncKeys.overrides] = try? SyncCoding.encode(doc)
        }
    }

    /// Pin hygiene: the overrides document cannot see source tombstones, so a deleted source's pins are removed
    /// explicitly (strictly newer than the pins, because the clock has observed them).
    private static func removePins(of sources: Set<SourceID>, from doc: inout OverridesSyncDocument, at stamp: SyncStamp) {
        guard !sources.isEmpty else { return }
        for key in doc.pins.live.keys where sources.contains(key.sourceID) { doc.pins.remove(key, at: stamp) }
    }

    // MARK: The sync pass

    private struct RemoteRead<Doc: Codable & Sendable> {
        var body: Doc?
        var newer = false
    }

    private struct PendingWrite {
        var key: String
        var envelope: Data
    }

    private func readRemote<Doc: Codable & Sendable>(_ key: String, _ type: Doc.Type) -> RemoteRead<Doc> {
        guard let data = kvs.data(forKey: key) else { return RemoteRead() }
        switch SyncEnvelope<Doc>.read(data) {
        case .readable(let envelope): return RemoteRead(body: envelope.body)
        case .newerSchema: return RemoteRead(newer: true)
        case .malformed: return RemoteRead()  // unreadable bytes are treated as empty and overwritten
        }
    }

    private func stored<Doc: Decodable>(_ key: String, _ type: Doc.Type) -> Doc? {
        state.documents[key].flatMap { try? SyncCoding.decode(type, from: $0) }
    }

    /// One pass: read all three keys, merge, compute what changed locally, then write what differs.
    /// `fresh` (app start) reports changes against the LOCAL SNAPSHOT instead of the stored documents, so a
    /// purged local store gets everything restored (never deleted, never tombstoned).
    private func cycle(local: SyncSnapshot, fingerprint: Data?, fresh: Bool) async -> SyncEngineOutcome {
        guard let fingerprint else {
            await persist()
            return SyncEngineOutcome()
        }
        availability = .syncing
        let current = now()
        let tombstoneCutoff = current.addingTimeInterval(-SyncBudget.tombstoneRetention)
        let exclusionCutoff = current.addingTimeInterval(-OverridesSyncDocument.exclusionRetention)
        var outcome = SyncEngineOutcome()
        var newerSchema = false
        var quota = false

        // Read everything first, so the clock has seen every stamp before it issues one.
        let remoteSources = readRemote(SyncKeys.sources, SourcesSyncDocument.self)
        let remotePrefs = readRemote(SyncKeys.preferences, PreferencesSyncDocument.self)
        let remoteOverrides = readRemote(SyncKeys.overrides, OverridesSyncDocument.self)
        newerSchema = remoteSources.newer || remotePrefs.newer || remoteOverrides.newer
        if let body = remoteSources.body { observe(SyncStampScan.stamps(in: body)) }
        if let body = remotePrefs.body { observe(SyncStampScan.stamps(in: body)) }
        if let body = remoteOverrides.body { observe(SyncStampScan.stamps(in: body)) }
        opStamp = nil  // stamps issued from here on come after everything observed above
        let dummy = SyncStamp(millis: 0, counter: 0, device: state.device)

        // Sources
        let storedSources = stored(SyncKeys.sources, SourcesSyncDocument.self)
        let seededSources = SourcesSyncDocument.seeded(from: local.sources, stamp: dummy)
        let beforeSources = (fresh || storedSources == nil) ? seededSources : storedSources!
        var mergedSources = storedSources
        var effects = SourceSyncEffects()
        var sourcesBaseAdvances = true
        if !remoteSources.newer {
            var merged: SourcesSyncDocument
            var found: [SyncConflict] = []
            if let localDoc = storedSources {
                if let remote = remoteSources.body {
                    let base = state.bases[SyncKeys.sources].flatMap { try? SyncCoding.decode(SourcesSyncDocument.self, from: $0) }
                    let result = SourcesSyncMerge.merge(local: localDoc, remote: remote, base: base, now: current)
                    merged = result.merged
                    found = result.conflicts
                    // The base is the last document known to be shared: it advances when news arrived or the
                    // cloud already equals the merge, never on a bare local-ahead push (that would hide a
                    // concurrent edit from conflict detection).
                    let remoteBytes = try? SyncCoding.encode(remote)
                    let localBytes = try? SyncCoding.encode(localDoc)
                    let mergedBytes = try? SyncCoding.encode(result.merged)
                    sourcesBaseAdvances = mergedBytes != localBytes  // the cloud brought news
                        || mergedBytes == remoteBytes  // the cloud already holds everything we have
                        || state.bases[SyncKeys.sources] == nil
                } else {
                    merged = localDoc
                }
                if fresh || !found.isEmpty || remoteSources.body != nil {
                    effects = SourcesSyncMerge.effects(local: beforeSources, merged: merged)
                }
            } else {
                let stamp = await stamp()
                merged = remoteSources.body?.joining(local.sources, stamp: stamp)
                    ?? SourcesSyncDocument.seeded(from: local.sources, stamp: stamp)
                effects = SourcesSyncMerge.effects(local: beforeSources, merged: merged)
            }
            merged.pruneTombstones(olderThan: tombstoneCutoff)
            record(conflicts: found, local: storedSources, remote: remoteSources.body, merged: merged)
            mergedSources = merged
        }
        if let mergedSources {
            let liveIDs = Set(mergedSources.sources.map(\.id))
            for row in state.conflicts where !liveIDs.contains(row.sourceID) {
                state.bases[SyncEngineStateKeys.conflictOther(row.id)] = nil
            }
            state.conflicts.removeAll { !liveIDs.contains($0.sourceID) }
        }
        outcome.sourceEffects = effects
        if !effects.isEmpty, let mergedSources { outcome.sources = mergedSources.sources }
        outcome.newConflicts = newConflictRows

        // Preferences
        let storedPrefs = stored(SyncKeys.preferences, PreferencesSyncDocument.self)
        let seededPrefs = PreferencesSyncDocument.seeded(from: local.preferences, stamp: dummy)
        let beforePrefs = (fresh || storedPrefs == nil) ? seededPrefs : storedPrefs!
        var mergedPrefs = storedPrefs
        if !remotePrefs.newer {
            var merged: PreferencesSyncDocument
            if let localDoc = storedPrefs {
                merged = remotePrefs.body.map { localDoc.merged(with: $0) } ?? localDoc
            } else {
                let stamp = await stamp()
                merged = remotePrefs.body?.joining(local.preferences, stamp: stamp)
                    ?? PreferencesSyncDocument.seeded(from: local.preferences, stamp: stamp)
            }
            merged.favorites.pruneTombstones(olderThan: tombstoneCutoff)
            merged.hiddenLeagues.pruneTombstones(olderThan: tombstoneCutoff)
            mergedPrefs = merged
            if merged.preferences != beforePrefs.preferences { outcome.preferences = merged.preferences }
        }

        // Overrides
        let storedOverrides = stored(SyncKeys.overrides, OverridesSyncDocument.self)
        let seededOverrides = OverridesSyncDocument.seeded(from: local.overrides, stamp: dummy)
        let beforeOverrides = (fresh || storedOverrides == nil) ? seededOverrides : storedOverrides!
        var mergedOverrides = storedOverrides
        let liveBefore = Set(beforeSources.sources.map(\.id))
        let liveAfter = mergedSources.map { Set($0.sources.map(\.id)) } ?? liveBefore
        if !remoteOverrides.newer {
            var merged: OverridesSyncDocument
            if let localDoc = storedOverrides {
                merged = remoteOverrides.body.map { OverridesSyncMerge.merge(local: localDoc, remote: $0, now: current) }
                    ?? localDoc.pruningExclusions(before: exclusionCutoff)
            } else {
                let stamp = await stamp()
                merged = (remoteOverrides.body?.joining(local.overrides, stamp: stamp)
                    ?? OverridesSyncDocument.seeded(from: local.overrides, stamp: stamp))
                    .pruningExclusions(before: exclusionCutoff)
            }
            if !effects.deleted.isEmpty {
                let stamp = await stamp()
                Self.removePins(of: effects.deleted, from: &merged, at: stamp)
            }
            merged.pruneTombstones(olderThan: tombstoneCutoff)
            mergedOverrides = merged
            let before = beforeOverrides.overrides(liveSources: liveBefore, pruneBefore: exclusionCutoff)
            let after = merged.overrides(liveSources: liveAfter, pruneBefore: exclusionCutoff)
            // Also strip pins the caller still holds for a source that is gone (a local delete leaves them behind).
            let orphaned = local.overrides.pins.contains { !liveAfter.contains($0.sourceID) }
            if after != before || orphaned { outcome.overrides = after }
        }

        // Persist documents and bases; plan the writes.
        var pending: [PendingWrite] = []
        func plan<Doc: Codable & Sendable>(_ key: String, _ merged: Doc?, _ remote: RemoteRead<Doc>) {
            guard let merged, !remote.newer, let body = try? SyncCoding.encode(merged) else { return }
            state.documents[key] = body
            if key == SyncKeys.sources, sourcesBaseAdvances { state.bases[key] = body }
            let remoteBody = remote.body.flatMap { try? SyncCoding.encode($0) }
            guard body != remoteBody,
                let envelope = try? SyncCoding.encode(SyncEnvelope(writer: state.device, body: merged))
            else { return }
            pending.append(PendingWrite(key: key, envelope: envelope))
        }
        plan(SyncKeys.preferences, mergedPrefs, remotePrefs)
        plan(SyncKeys.sources, mergedSources, remoteSources)
        plan(SyncKeys.overrides, mergedOverrides, remoteOverrides)

        if !pending.isEmpty, !isPushHeld {
            quota = !push(pending, fingerprint: fingerprint)
        }

        state.problem = newerSchema ? .newerSchema : (quota ? .quotaExceeded : nil)
        state.lastSyncedAt = current
        availability = state.problem.map { .problem($0) } ?? .upToDate(current)
        var adjusted = local
        if let preferences = outcome.preferences { adjusted.preferences = preferences }
        if let sources = outcome.sources { adjusted.sources = sources }
        if let overrides = outcome.overrides { adjusted.overrides = overrides }
        lastLocal = Self.cleared(adjusted)
        await persist()
        return outcome
    }

    /// Writes the planned keys unless a budget or the account fence says no. Returns `false` when the store (or
    /// the budget) refused: nothing is half-written by the budget check, and a rejected write leaves that key's
    /// bytes as they were.
    private func push(_ pending: [PendingWrite], fingerprint: Data) -> Bool {
        let planned = Dictionary(uniqueKeysWithValues: pending.map { ($0.key, $0.envelope) })
        let sizes = SyncKeys.all.map { planned[$0]?.count ?? kvs.data(forKey: $0)?.count ?? 0 }
        guard SyncBudget.fits(perKey: sizes) else { return false }
        beforePushForTesting?()
        // Fence: a write queued for the old account must never reach the new one.
        guard account.current() == .available(fingerprint: fingerprint) else { return true }
        for write in pending {
            kvs.set(write.envelope, forKey: write.key)
            guard kvs.data(forKey: write.key) == write.envelope else { return false }
        }
        kvs.synchronize()
        return true
    }

    // MARK: Conflict rows

    private var newConflictRows: [SyncConflict] = []

    /// Stores rows that are new or whose values changed (a repeat of the same row is not raised again) and
    /// stashes the loser's raw value for "use the other".
    private func record(
        conflicts found: [SyncConflict], local: SourcesSyncDocument?, remote: SourcesSyncDocument?,
        merged: SourcesSyncDocument
    ) {
        newConflictRows = []
        for conflict in found {
            if let existing = state.conflicts.first(where: { $0.id == conflict.id }),
                existing.kept == conflict.kept, existing.other == conflict.other
            { continue }
            state.conflicts.removeAll { $0.id == conflict.id }
            state.conflicts.append(conflict)
            newConflictRows.append(conflict)
            if let l = local?.records[conflict.sourceID], let r = remote?.records[conflict.sourceID],
                let m = merged.records[conflict.sourceID]
            {
                let lv = Self.raw(conflict.field, l), mv = Self.raw(conflict.field, m), rv = Self.raw(conflict.field, r)
                let other = SyncConflictOther(value: lv == mv ? rv : lv)
                state.bases[SyncEngineStateKeys.conflictOther(conflict.id)] = try? SyncCoding.encode(other)
            }
        }
    }

    private static func raw(_ field: SyncConflictField, _ record: SourceSyncRecord) -> String? {
        switch field {
        case .name: record.name.value
        case .kind: record.kind.value.rawValue
        case .xtreamServer: record.xtreamServer.value?.absoluteString
        case .xtreamUsername: record.xtreamUsername.value
        }
    }

    // MARK: Helpers

    private func persist() async {
        try? await stateStore.save(state)
    }

    private static func cleared(_ snapshot: SyncSnapshot) -> SyncSnapshot {
        var copy = snapshot
        copy.deletedSources = []
        return copy
    }

    private static func union(_ a: SourceSyncEffects, _ b: SourceSyncEffects) -> SourceSyncEffects {
        var out = a
        out.added.formUnion(b.added)
        out.deleted.formUnion(b.deleted)
        out.connectionChanged.formUnion(b.connectionChanged)
        out.renamed.formUnion(b.renamed)
        out.enabledChanged.formUnion(b.enabledChanged)
        out.reordered = a.reordered || b.reordered
        return out
    }

    private func acquire() async {
        if locked {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            locked = true
        }
        opStamp = nil
        newConflictRows = []
    }

    private func release() {
        if waiters.isEmpty { locked = false } else { waiters.removeFirst().resume() }
    }
}
