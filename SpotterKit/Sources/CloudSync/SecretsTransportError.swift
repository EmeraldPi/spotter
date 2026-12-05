import Foundation

/// Why a secrets transport call could not complete. Never a crash and never an alert: the caller keeps its
/// queue and retries on `.active` and on every remote change.
public enum SecretsTransportError: Error, Equatable, Sendable {
    case unavailable(Reason)
    /// The record already stored for the source cannot be read (newer schema or damage), so it cannot be
    /// compared; it was kept and nothing was written. Not retryable until an update reads it.
    case unreadableExisting

    public enum Reason: Sendable, Equatable {
        /// Signed out of iCloud, restricted, or no CloudKit entitlement.
        case noAccount
        /// The user's iCloud storage is full (reads still work).
        case quotaExceeded
        /// Offline, rate limited or the service is temporarily unavailable.
        case network
        case other
    }
}
