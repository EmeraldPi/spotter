import Foundation

public enum SyncEnabledFlagError: Error, Equatable, Sendable {
    /// The stored value is neither "1" nor "0". Treated as unreadable: sync is held, never defaulted ON.
    case damaged
}
