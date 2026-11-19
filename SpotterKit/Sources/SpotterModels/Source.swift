import Foundation

/// A user's IPTV source. Secrets (Xtream password, playlist/guide URLs) are never fields here.
public struct Source: Identifiable, Codable, Sendable, Hashable {
    public let id: SourceID
    public var name: String
    public var kind: SourceKind
    /// Non-secret, normalized base URL (Xtream only).
    public var xtreamServer: URL?
    /// Non-secret (Xtream only).
    public var xtreamUsername: String?
    /// Whether a guide override exists; the override URL itself is a secret.
    public var hasGuideOverride: Bool
    public var isEnabled: Bool
    public var addedAt: Date

    public init(
        id: SourceID,
        name: String,
        kind: SourceKind,
        xtreamServer: URL? = nil,
        xtreamUsername: String? = nil,
        hasGuideOverride: Bool = false,
        isEnabled: Bool = true,
        addedAt: Date
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.xtreamServer = xtreamServer
        self.xtreamUsername = xtreamUsername
        self.hasGuideOverride = hasGuideOverride
        self.isEnabled = isEnabled
        self.addedAt = addedAt
    }
}
