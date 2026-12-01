import Foundation
import SpotterModels

/// A quiet Settings row: both devices changed one connection field of one source since their shared base.
/// The merged value stays the last-writer-wins winner; the row only tells the user what the other side said.
///
/// `kept` and `other` are DISPLAY strings and never carry a credential-shaped value: a server is shown as its
/// host only, and a name or username that looks like a URL or an email is replaced by `redacted`.
public struct SyncConflict: Codable, Sendable, Hashable, Identifiable {
    public static let redacted = "Hidden"
    public static let none = "None"

    /// Stable per (source, field): a newer detection replaces the older row instead of stacking.
    public var id: String { "\(sourceID.rawValue.uuidString).\(field.rawValue)" }
    public var sourceID: SourceID
    public var field: SyncConflictField
    public var kept: String
    public var other: String
    public var detectedAt: Date

    public init(sourceID: SourceID, field: SyncConflictField, kept: String, other: String, detectedAt: Date) {
        self.sourceID = sourceID
        self.field = field
        self.kept = kept
        self.other = other
        self.detectedAt = detectedAt
    }

    private enum CodingKeys: String, CodingKey { case sourceID, field, kept, other, detectedAt }

    /// Host only: no scheme, userinfo, port, path or query.
    public static func displayServer(_ url: URL?) -> String {
        guard let url else { return none }
        guard let host = URLComponents(url: url, resolvingAgainstBaseURL: false)?.host, !host.isEmpty,
              !host.contains("@"), !host.contains("://") else { return redacted }
        return host
    }

    public static func displayText(_ text: String?) -> String {
        guard let text else { return none }
        return SourceSyncProjection.isSafeUsername(text) ? text : redacted
    }
}
