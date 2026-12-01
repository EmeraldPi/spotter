import Foundation

/// Why sync is paused without losing anything (the persisted form is `SyncLocalProblem`).
public typealias SyncProblem = SyncLocalProblem

/// What Settings shows about sync. Never an alert.
public enum SyncAvailability: Sendable, Equatable {
    /// The user (or the Keychain flag) turned sync off: no key-value reads or writes happen.
    case disabled
    /// iCloud is signed out, restricted, or the consent flag cannot be read right now: no cloud calls happen.
    case unavailable
    /// A sync pass is running.
    case syncing
    /// The last pass finished cleanly at this time.
    case upToDate(Date)
    /// Paused for a reason the user can act on (quota, or a newer app version wrote a key).
    case problem(SyncProblem)
}
