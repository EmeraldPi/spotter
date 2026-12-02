import Foundation

/// Which Keychain items may be iCloud-Keychain synchronizable.
///
/// `.never` is the default and today's behaviour: every item is device-only. `.sourcesOnly` makes the per-source
/// secret items (accounts that start with `source.`) synchronizable, the iPhone-iPad convenience path. The
/// `cache-key` and `sync-enabled` items are device-only under EVERY policy, by name as well as by prefix.
///
/// The policy also IS the sync switch for the store: `.sourcesOnly` while sync is on, `.never` while it is off.
/// Off means deletes touch the device-only variant only (D3) and writes never create a synchronizable copy.
public enum KeychainSyncPolicy: Sendable, Equatable {
    case never
    case sourcesOnly

    public static let sourceAccountPrefix = "source."
    public static let deviceOnlyAccounts: Set<String> = ["cache-key", "sync-enabled"]

    public func isSynchronizable(account: String) -> Bool {
        switch self {
        case .never: false
        case .sourcesOnly: account.hasPrefix(Self.sourceAccountPrefix) && !Self.deviceOnlyAccounts.contains(account)
        }
    }
}
