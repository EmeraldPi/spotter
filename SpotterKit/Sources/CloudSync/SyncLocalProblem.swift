import Foundation

/// A condition that pauses sync without losing anything; shown as availability, never as an alert.
public enum SyncLocalProblem: String, Codable, Sendable, Equatable {
    /// The key-value store rejected a write for being over its quota.
    case quotaExceeded
    /// A key was written by a newer schema; it stays read-only until this build updates.
    case newerSchema
}
