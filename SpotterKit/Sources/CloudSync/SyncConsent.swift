import Foundation

/// Whether this device may touch iCloud, from the authoritative Keychain flag.
public enum SyncConsent: Sendable, Equatable {
    case enabled
    case disabled
    /// The flag exists but cannot be read right now (locked, interaction not allowed, damaged). No iCloud
    /// read or write happens until it can be read; it never defaults to ON.
    case held
}
