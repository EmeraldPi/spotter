import Foundation

/// Why an override identifier was refused at the wire boundary.
public enum OverridesSyncError: Error, Sendable, Equatable {
    case invalidIdentifier

    /// Longest identifier (UTF-8 bytes) that may travel; real network keys, game IDs and channel IDs are far shorter.
    static let maximumIdentifierBytes = 512

    /// An override identifier travels only when it is non-empty, bounded and not URL-shaped (a tvg-id or channel
    /// key can be a stream URL, which may carry credentials).
    static func isValid(identifier: String) -> Bool {
        !identifier.isEmpty
            && identifier.utf8.count <= maximumIdentifierBytes
            && SourceSyncRecord.isSafeText(identifier)
    }
}
