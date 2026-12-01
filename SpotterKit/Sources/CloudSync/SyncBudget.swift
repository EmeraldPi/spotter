import Foundation

/// Internal limits, deliberately well under the platform's 1 MB total / 1 MB per value / 1024 keys.
public enum SyncBudget {
    public static let perKeyBytes = 256 * 1024
    public static let totalBytes = 900 * 1024
    public static let tombstoneRetention: TimeInterval = 90 * 24 * 60 * 60

    public static func fits(perKey sizes: [Int]) -> Bool {
        sizes.allSatisfy { $0 <= perKeyBytes } && sizes.reduce(0, +) <= totalBytes
    }
}
