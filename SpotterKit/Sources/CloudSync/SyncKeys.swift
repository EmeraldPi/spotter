import Foundation

/// The only key-value store keys sync uses (well under the 128 UTF-16 unit limit).
public enum SyncKeys {
    public static let preferences = "spotter.v1.preferences"
    public static let sources = "spotter.v1.sources"
    public static let overrides = "spotter.v1.overrides"

    public static let all = [preferences, sources, overrides]

    /// The key-value store only ever sees these keys. Adapters reject every other key.
    public static func isAllowed(_ key: String) -> Bool { all.contains(key) }
}
