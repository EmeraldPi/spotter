import Foundation
import SpotterModels
import Storage

/// Loads and saves `SyncLocalState`, with the Keychain flag as the authority for the sync toggle.
///
/// `load()` is a PURE READ. It derives consent as `flag ?? mirror ?? default ON` and writes nothing: no flag
/// creation, no mirror repair, no fresh-state save. (A fresh install therefore derives ON in memory; callers
/// must `save` once to persist it, which also makes the fresh `DeviceID` stable.)
/// - A readable flag takes precedence over the kept `sync.json` mirror; the mirror is used only while the flag
///   is missing (so an explicit OFF in the mirror is never silently turned ON).
/// - An unreadable flag (any Keychain error other than not-found, or a damaged value) yields consent `.held`:
///   the caller reads and writes nothing in iCloud until it can be read.
///
/// The serial save path is the SOLE writer of the flag and the mirror. At execution time it resolves consent
/// as `pending intent ?? current flag ?? current mirror ?? default ON` (never the caller's snapshot) and
/// writes the flag first, then the mirror. `setEnabled` only records the intent and triggers that save, so a
/// stale bookkeeping save can never override persisted consent in either direction. Operations on one store
/// are serialized.
public actor SyncLocalStateStore {
    private let file: JSONFileStore<SyncLocalState>
    private let flag: any SyncEnabledFlagStoring
    private var pendingIntent: Bool?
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
        do {
            if let flagValue = try await flag.read() { state.isEnabled = flagValue }
        } catch {
            return SyncLocalStateLoad(state: state, consent: .held)
        }
        return SyncLocalStateLoad(state: state, consent: state.isEnabled ? .enabled : .disabled)
    }

    /// Persists bookkeeping. Consent in `state` is ignored: it is resolved at write time (see the type docs).
    /// Use `setEnabled` to change consent.
    public func save(_ state: SyncLocalState) async throws {
        await acquire()
        defer { release() }
        try await persist(state)
    }

    /// Records the intent and saves: flag first, then the mirror. If the flag cannot be written nothing
    /// changes and `flagNotWritable` is thrown. A failure to write the `sync.json` mirror afterwards is
    /// ignored: the flag is authoritative and the next save rewrites the mirror.
    public func setEnabled(_ enabled: Bool, in state: SyncLocalState) async throws -> SyncLocalState {
        await acquire()
        defer { release() }
        pendingIntent = enabled
        defer { pendingIntent = nil }
        do {
            try await persist(state)
        } catch let error as SyncConsentError {
            throw error
        } catch {
            // Only the mirror failed; the flag already holds the new value.
        }
        var updated = state
        updated.isEnabled = enabled
        return updated
    }

    private func persist(_ state: SyncLocalState) async throws {
        let mirror = try? await file.load()
        let resolved: Bool
        if let intent = pendingIntent {
            do {
                try await flag.write(intent)
            } catch {
                throw SyncConsentError.flagNotWritable
            }
            resolved = intent
        } else {
            do {
                if let current = try await flag.read() {
                    resolved = current
                } else {
                    // Missing flag: create it from the mirror (default ON), never over a value that landed since.
                    resolved = try await flag.writeIfMissing(mirror?.isEnabled ?? true)
                }
            } catch {
                // Unreadable flag: leave it alone and keep whatever the mirror already says.
                resolved = mirror?.isEnabled ?? true
            }
        }
        var toSave = state
        toSave.isEnabled = resolved
        try await file.save(toSave)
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
