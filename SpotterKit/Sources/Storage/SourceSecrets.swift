import Foundation

/// Per-source secrets kept in the Keychain (never in the JSON source list).
public struct SourceSecrets: Codable, Sendable, Equatable {
    public var xtreamPassword: String?
    public var m3uURL: URL?
    public var guideOverrideURL: URL?

    public init(xtreamPassword: String? = nil, m3uURL: URL? = nil, guideOverrideURL: URL? = nil) {
        self.xtreamPassword = xtreamPassword
        self.m3uURL = m3uURL
        self.guideOverrideURL = guideOverrideURL
    }
}
