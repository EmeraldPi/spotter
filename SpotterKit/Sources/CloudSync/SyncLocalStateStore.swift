import Foundation
import SpotterModels
import Storage

/// Loads and saves `SyncLocalState`, with the Keychain flag as the authority for the sync toggle.
///
/// - Missing `sync.json` and missing flag: fresh device ID, sync ON (D2). The fresh file is saved at once so
///   the device ID is stable from the first load.
/// - Flag present: it wins; a disagreeing `sync.json` mirror is corrected.
/// - Flag missing: an explicit OFF in `sync.json` is kept (and the flag healed) rather than silently turning
///   sync ON; otherwise ON.
/// - Flag unreadable (any Keychain error other than not-found, or a damaged value): consent is `.held`. The
///   caller reads and writes nothing in iCloud until it can be read. Nothing is saved on a guess.
public struct SyncLocalStateStore: Sendable {
    private let file: JSONFileStore<SyncLocalState>
    private let flag: any SyncEnabledFlagStoring

    public init(fileURL: URL, flag: any SyncEnabledFlagStoring) {
        self.file = JSONFileStore<SyncLocalState>(fileURL: fileURL)
        self.flag = flag
    }

    public func load() async -> SyncLocalStateLoad {
        let onDisk = try? await file.load()
        var state = onDisk ?? SyncLocalState()
        let flagValue: Bool?
        do {
            flagValue = try await flag.read()
        } catch {
            return SyncLocalStateLoad(state: state, consent: .held)
        }
        if let flagValue {
            let mirrorDisagrees = onDisk.map { $0.isEnabled != flagValue } ?? false
            state.isEnabled = flagValue
            if mirrorDisagrees { try? await file.save(state) }
        } else if onDisk != nil, !state.isEnabled {
            try? await flag.write(false)
        }
        if onDisk == nil { try? await file.save(state) }
        return SyncLocalStateLoad(state: state, consent: state.isEnabled ? .enabled : .disabled)
    }

    /// Persists everything except the toggle's authority: `isEnabled` here is only the mirror.
    public func save(_ state: SyncLocalState) async throws {
        try await file.save(state)
    }

    /// Writes the flag FIRST. If that fails nothing changes and `flagNotWritable` is thrown. A failure to
    /// write the `sync.json` mirror afterwards is ignored: the flag is authoritative and the next `load`
    /// corrects the mirror.
    public func setEnabled(_ enabled: Bool, in state: SyncLocalState) async throws -> SyncLocalState {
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
}
