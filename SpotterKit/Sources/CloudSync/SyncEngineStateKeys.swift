import Foundation

/// Reserved `SyncLocalState.bases` keys (engine bookkeeping that needs no field of its own). Real merge bases
/// use the KVS key names; these never collide with them.
enum SyncEngineStateKeys {
    /// Present while pushes are held after an account switch (D4); lifted by the next explicit local edit.
    static let pushHold = "engine.pushHold"
    static func conflictOther(_ conflictID: String) -> String { "engine.conflictOther.\(conflictID)" }
}
