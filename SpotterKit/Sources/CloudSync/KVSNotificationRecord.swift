import Foundation

/// One raw key-value notification the device received, as redacted diagnostics: the system's reason code (`nil`
/// when the notification carried no parseable code), how many keys it named, and when it arrived. Key names,
/// values, accounts and errors are never recorded.
public struct KVSNotificationRecord: Sendable, Equatable {
    public let reasonCode: Int?
    public let keyCount: Int
    public let at: Date

    public init(reasonCode: Int?, keyCount: Int, at: Date) {
        self.reasonCode = reasonCode
        self.keyCount = keyCount
        self.at = at
    }

    /// Display name for a known system change-reason code (`NSUbiquitousKeyValueStore*Change`); `nil` for
    /// anything else, which the engine treats as a guess-free unknown.
    public static func reasonName(for code: Int?) -> String? {
        switch code {
        case 0: "server change"
        case 1: "initial sync"
        case 2: "quota violation"
        case 3: "account change"
        default: nil
        }
    }
}
