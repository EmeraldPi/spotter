import Foundation

/// The device-only, never-synced `sync-enabled` flag. It is the AUTHORITATIVE copy of the toggle: `sync.json`
/// only mirrors it, because tvOS keeps `sync.json` in purgeable Caches and a purge must not flip an explicit
/// OFF back to ON.
///
/// The Keychain implementation is `SyncEnabledFlag` in `Storage`; `SyncEnabledFlag+Storing.swift` conforms it.
public protocol SyncEnabledFlagStoring: Sendable {
    /// `nil` = no flag stored (not an error). Throws for every other failure, including a damaged value.
    func read() async throws -> Bool?
    func write(_ enabled: Bool) async throws
    /// Stores `enabled` only if no flag exists, atomically, and returns the value stored afterwards (so a
    /// concurrent explicit write always wins over a repair).
    func writeIfMissing(_ enabled: Bool) async throws -> Bool
}
