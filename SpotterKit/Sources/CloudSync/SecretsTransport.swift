import Foundation
import SpotterModels

/// The result of a conditional (last-writer-wins) save.
public enum SecretSaveOutcome: Sendable, Equatable {
    /// Stored, or the identical record was already there.
    case saved
    /// The server holds a strictly newer record; nothing was written. The caller should apply `current`.
    case stale(current: SecretRecord)
}

/// The seam over where per-source secret records live: one record per source, last-writer-wins by stamp,
/// tombstones for deletes. `CloudKitSecretsTransport` is the real private-database implementation and
/// `InMemorySecretsTransport` the fake; nothing else in the code base names CloudKit.
///
/// This type only moves records. It never decides what to upload or apply (see `SecretSyncService`) and it never
/// schedules itself: the coordinator (Task 9) calls `fetchAll()` on `.active`, on `remoteChanges` and after
/// `subscribe()`, and `SecretsOutbox.flush()` after local commits.
public protocol SecretsTransport: Sendable {
    /// Writes `record` unless the server already holds a strictly newer one.
    func save(_ record: SecretRecord) async throws -> SecretSaveOutcome
    func fetch(_ sourceID: SourceID) async throws -> SecretRecord?
    /// Every record, tombstones included. Undecodable records are skipped.
    func fetchAll() async throws -> [SecretRecord]
    /// Registers for silent pushes about changes. Idempotent; push is best-effort, so polling stays the fallback.
    func subscribe() async throws
    /// Redacted classification of the most recent failure (diagnostics only). Never an Error or message.
    var lastFailureCode: String? { get }
    /// One element per remote change signal.
    var remoteChanges: AsyncStream<Void> { get }
}
