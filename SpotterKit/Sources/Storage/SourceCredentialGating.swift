import Foundation
import SpotterModels

/// The seam between `SourcesStore` and the credential binding (`CredentialBinding`, owned by
/// `SecretSyncService`). The store never touches the binding or the Keychain itself when a gate is installed; the
/// app's sync coordinator implements this over the secrets service (Task 9). With no gate (sync not wired, tests)
/// the store behaves exactly as before sync existed.
///
/// RULES the store follows (the implementation may rely on them):
/// - `mayRequest` is asked before EVERY background provider request (a channel refresh or a guide refresh), and
///   only there. Explicit user validation, which uses freshly typed credentials, never asks.
/// - `connectionEdited` is called ONLY for a local, accepted, connection-affecting edit (server including a
///   path-only change, username including an email, password, M3U URL, guide override) and NEVER for a rename,
///   an enable toggle, a reorder or a synced apply. `stampInvisible` is true when the edit cannot show in the
///   synced stamps (path-only server, email username, password, M3U URL, guide override): the implementation must
///   then issue a new fencing generation (`setConfig(_:for:localEdit: true)`).
/// - `commitValidated` is the ONLY way the store writes a source's secrets once a gate is installed: every
///   legitimate secret write goes through it. Callers are a local add or update the user just validated, a
///   guide-override-only edit (typed values, no network validation), and the rollback restore of an update's old
///   secrets. It is never called for an upload, a retry, a merge or a synced apply. Whether the binding becomes
///   satisfied follows the pair match inside the gate (the call is scoped to the source's latest connection);
///   `true` means the credentials are now current for it.
/// - The `Source` passed in carries the connection fields as the store holds them AFTER the edit was accepted;
///   the implementation derives whatever stamps it needs from it (the store knows none).
public protocol SourceCredentialGating: Sendable {
    func mayRequest(sourceID: SourceID) async -> Bool
    func connectionEdited(_ source: Source, stampInvisible: Bool) async
    func commitValidated(secrets: SourceSecrets, for source: Source) async throws -> Bool
    /// The source is gone from this device: a local delete was accepted
    /// (`byLocalUser`), or a synced delete was applied (`byLocalUser` false: the tombstone is already known, so
    /// nothing new should be published). The gate forgets the source's binding.
    func sourceRemoved(_ source: Source, byLocalUser: Bool) async
}
