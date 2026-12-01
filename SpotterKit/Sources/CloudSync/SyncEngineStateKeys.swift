import Foundation

/// Reserved `SyncLocalState.bases` keys (engine bookkeeping that needs no field of its own). Real merge bases
/// use the KVS key names; these never collide with them.
enum SyncEngineStateKeys {
    /// Present while pushes are held after an account switch (D4); lifted by the next explicit local edit.
    static let pushHold = "engine.pushHold"
    /// Present when the account changed while sync was off; installs the push hold at re-enable.
    static let pendingSwitch = "engine.pendingSwitch"
    /// Deletions made before the first join, so that join honors them.
    static let pendingDeletes = "engine.pendingDeletes"
    /// The account fingerprint pre-join deletions were captured under (an intent never crosses accounts).
    static let pendingDeletesAccount = "engine.pendingDeletesAccount"
    static func conflictOther(_ conflictID: String) -> String { "engine.conflictOther.\(conflictID)" }
}
