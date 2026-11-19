import Foundation

/// A user's IPTV source. Secrets (Xtream password, playlist/guide URLs) are never fields here.
public struct Source: Identifiable, Codable, Sendable, Hashable {
    public let id: SourceID
    public var name: String
    public var kind: SourceKind
    /// Non-secret, normalized base URL (Xtream only).
    /// Any user info (`user:password@`) is stripped on init, decode and assignment.
    public var xtreamServer: URL? {
        didSet { xtreamServer = Self.strippingUserInfo(xtreamServer) }
    }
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
        self.xtreamServer = Self.strippingUserInfo(xtreamServer)
        self.xtreamUsername = xtreamUsername
        self.hasGuideOverride = hasGuideOverride
        self.isEnabled = isEnabled
        self.addedAt = addedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, xtreamServer, xtreamUsername, hasGuideOverride, isEnabled, addedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(SourceID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(SourceKind.self, forKey: .kind)
        xtreamServer = Self.strippingUserInfo(try c.decodeIfPresent(URL.self, forKey: .xtreamServer))
        xtreamUsername = try c.decodeIfPresent(String.self, forKey: .xtreamUsername)
        hasGuideOverride = try c.decode(Bool.self, forKey: .hasGuideOverride)
        isEnabled = try c.decode(Bool.self, forKey: .isEnabled)
        addedAt = try c.decode(Date.self, forKey: .addedAt)
    }

    private static func strippingUserInfo(_ url: URL?) -> URL? {
        guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.user != nil || components.password != nil else { return url }
        components.user = nil
        components.password = nil
        return components.url ?? url
    }
}
