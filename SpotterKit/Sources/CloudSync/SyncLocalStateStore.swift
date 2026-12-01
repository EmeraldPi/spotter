import Foundation
import SpotterModels
import Storage

/// Loads and saves `SyncLocalState`, with the Keychain flag as the authority for the sync toggle.
///
/// - Missing `sync.json` and missing flag: fresh device ID, sync ON (D2). The fresh file is saved at once so
///   the device ID is stable from the first load.
/// - Flag present: it wins; a disagreeing `sync.json` mirror is corrected.
/// - Flag missing: an explicit OFF in `sync.json` is kept (and the flag healed, atomically and only if it is
///   still missing) rather than silently turning sync ON; otherwise ON.
/// - Flag unreadable (any Keychain error other than not-found, or a damaged value): consent is `.held`. The
///   caller reads and writes nothing in iCloud until it can be read. Nothing is saved on a guess.
///
/// Operations on one store are serialized, so a `save` can never interleave with a `setEnabled` or `load`.
public actor SyncLocalStateStore {
    private let file: JSONFileStore<SyncLocalState>
    private let flag: any SyncEnabledFlagStoring
    private var locked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(fileURL: URL, flag: any SyncEnabledFlagStoring) {
        self.file = JSONFileStore<SyncLocalState>(fileURL: fileURL)
        self.flag = flag
    }

    public func load() async -> SyncLocalStateLoad {
        await acquire()
        defer { release() }
        let onDisk = try? await file.load()
        var state = onDisk ?? SyncLocalState()
        var flagValue: Bool?
        do {
            flagValue = try await flag.read()
            if flagValue == nil, onDisk != nil, !state.isEnabled {
                // Heal the missing flag from the explicit OFF mirror, but only if it is STILL missing: if an
                // explicit write landed since the read, that value wins.
                flagValue = try await flag.writeIfMissing(false)
            }
        } catch {
            return SyncLocalStateLoad(state: state, consent: .held)
        }
        if let flagValue {
            let mirrorDisagrees = onDisk.map { $0.isEnabled != flagValue } ?? false
            state.isEnabled = flagValue
            if mirrorDisagrees { try? await file.save(state) }
        }
        if onDisk == nil { try? await file.save(state) }
        return SyncLocalStateLoad(state: state, consent: state.isEnabled ? .enabled : .disabled)
    }

    /// Persists bookkeeping. Consent is never changed by a save: the persisted mirror's `isEnabled` is kept
    /// (a stale `state` from before a `setEnabled` cannot flip it back). Use `setEnabled` to change consent.
    public func save(_ state: SyncLocalState) async throws {
        await acquire()
        defer { release() }
        var toSave = state
        // Consent is resolved at WRITE time, never trusted from the caller's snapshot: the current flag if
        // readable, else the current mirror if readable, else the snapshot (default ON when it is fresh).
        if let flagValue = try? await flag.read() {
            toSave.isEnabled = flagValue
        } else if let persisted = try? await file.load() {
            toSave.isEnabled = persisted.isEnabled
        }
        try await file.save(toSave)
    }

    /// Writes the flag FIRST. If that fails nothing changes and `flagNotWritable` is thrown. A failure to
    /// write the `sync.json` mirror afterwards is ignored: the flag is authoritative and the next `load`
    /// corrects the mirror.
    public func setEnabled(_ enabled: Bool, in state: SyncLocalState) async throws -> SyncLocalState {
        await acquire()
        defer { release() }
        do {
            try await flag.write(enabled)
        } catch {
            throw SyncConsentError.flagNotWritable
        }
        var updated = state
        updated.isEnabled = enabled
        try? await file.save(updated)
        return updated
    }

    private func acquire() async {
        if locked {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            locked = true
        }
    }

    private func release() {
        if waiters.isEmpty { locked = false } else { waiters.removeFirst().resume() }
    }
}
