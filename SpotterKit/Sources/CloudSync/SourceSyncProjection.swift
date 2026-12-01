import Foundation
import SpotterModels

/// The wire boundary for source metadata. Only the allowlisted fields are representable in a
/// `SourceSyncRecord`, and anything credential-shaped is refused here (the source then stays local-only; the
/// secrets themselves never travel through KVS).
///
/// Refused: a server URL with userinfo, a query, a fragment or a non-http(s) scheme, or whose path is not a
/// credential-free base (more than two segments, any segment containing `.`, or any segment equal to the
/// username, case-insensitively and after percent-decoding); a name or username that is URL-shaped (contains
/// `://`); an email-shaped username (contains `@`).
public enum SourceSyncProjection {
    /// The per-record JSON keys. Document/register/stamp structure keys are pinned by tests separately.
    public static let allowedKeys: Set<String> = [
        "id", "addedAt", "name", "kind", "xtreamServer", "xtreamUsername", "hasGuideOverride", "isEnabled",
    ]

    /// `nil` means unprojectable. Never throws.
    public static func record(from source: Source, stamp: SyncStamp) -> SourceSyncRecord? {
        guard isSafeText(source.name),
              isSafeServer(source.xtreamServer, username: source.xtreamUsername),
              source.xtreamUsername.map(isSafeUsername) ?? true else { return nil }
        return SourceSyncRecord(source: source, stamp: stamp)
    }

    static func isSafeText(_ text: String) -> Bool {
        !text.contains("://")
    }

    static func isSafeUsername(_ text: String) -> Bool {
        isSafeText(text) && !text.contains("@")
    }

    static func isSafeServer(_ url: URL?, username: String?) -> Bool {
        guard let url else { return true }
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              !url.absoluteString.contains("?"), !url.absoluteString.contains("#") else { return false }
        return isCredentialFreePath(c.path, username: username)
    }

    /// A base path is at most two segments, none with a `.` (file names, versions, tokens like `42.ts`) and none
    /// equal to the username (Xtream stream URLs embed `/user/pass/id`).
    static func isCredentialFreePath(_ path: String, username: String?) -> Bool {
        let segments = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard segments.count <= 2, !segments.contains(where: { $0.contains(".") }) else { return false }
        guard let username, !username.isEmpty else { return true }
        return !segments.contains { $0.caseInsensitiveCompare(username) == .orderedSame }
    }

    /// Reduces any URL to scheme, host, port and base path (drops userinfo, query, fragment); a path that is not
    /// a credential-free base is dropped too. A URL that is not http(s) with a host becomes `nil`.
    static func sanitizedServer(_ url: URL?, username: String?) -> URL? {
        guard let url, let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty else { return nil }
        var out = URLComponents()
        out.scheme = c.scheme
        out.host = host
        out.port = c.port
        out.path = isCredentialFreePath(c.path, username: username) ? c.path : ""
        return out.url
    }

    static func sanitizedName(_ name: String) -> String {
        isSafeText(name) ? name : "Untitled Source"
    }

    static func sanitizedUsername(_ name: String?) -> String? {
        guard let name else { return nil }
        return isSafeUsername(name) ? name : nil
    }
}
