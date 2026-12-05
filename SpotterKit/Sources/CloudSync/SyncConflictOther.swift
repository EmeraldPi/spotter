import Foundation

/// The raw value the losing side held for a conflicted field, kept so "use the other" can restore it exactly
/// (the row itself only carries display strings, a server as its host). Lives in `SyncLocalState.bases` under a
/// reserved key, so an account change drops it together with the rows.
struct SyncConflictOther: Codable, Equatable {
    var value: String?
}
