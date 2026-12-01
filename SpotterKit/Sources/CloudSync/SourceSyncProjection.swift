import Foundation
import SpotterModels

/// The wire boundary for source metadata. Only the allowlisted fields are representable in a
/// `SourceSyncRecord`, and the server travels as its ORIGIN ONLY: scheme, host and port.
///
/// There is deliberately no slot for a path, query, fragment or userinfo, so nothing credential-bearing can
/// reach KVS whatever the local URL looks like (Xtream stream URLs, token paths, `?password=` all vanish
/// from the wire form; the full local URL is untouched locally). Consequences, all intended:
/// - A server shape never makes a source unprojectable, and merge needs no validation: it joins clean records.
/// - A username that is email- or URL-shaped is left off the record (the record persists without one); peers
///   wait for the credential transport under the Task 4/7 binding gate.
/// - A name that is URL-shaped is the only thing that makes a source unprojectable (it stays local-only).
///
/// POINTER for the engine (Task 6/7): subpath providers, the full server URL, email usernames and M3U/guide
/// URLs ride the CloudKit credential payload (Task 7). The engine diffs local sources against this document
/// to find them, and must never let a document-projected `Source` (origin-only server, maybe no username)
/// overwrite a richer local value.
public enum SourceSyncProjection {
    /// The per-record JSON keys. Document/register/stamp structure keys are pinned by tests separately.
    public static let allowedKeys: Set<String> = [
        "id", "addedAt", "name", "kind", "xtreamServer", "xtreamUsername", "hasGuideOverride", "isEnabled",
    ]

    /// `nil` means unprojectable (URL-shaped name only). Never throws.
    public static func record(from source: Source, stamp: SyncStamp) -> SourceSyncRecord? {
        guard isSafeText(source.name) else { return nil }
        var projected = source
        projected.xtreamServer = origin(of: source.xtreamServer)
        projected.xtreamUsername = source.xtreamUsername.flatMap { isSafeUsername($0) ? $0 : nil }
        return SourceSyncRecord(source: projected, stamp: stamp)
    }

    /// scheme + host + port, or `nil` when the URL is not http(s) with a host.
    static func origin(of url: URL?) -> URL? {
        guard let url, let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty else { return nil }
        var out = URLComponents()
        out.scheme = scheme
        out.host = host
        out.port = c.port
        return out.url
    }

    static func isSafeText(_ text: String) -> Bool {
        !text.contains("://")
    }

    static func isSafeUsername(_ text: String) -> Bool {
        isSafeText(text) && !text.contains("@")
    }

    /// The decode check: a record is valid only in the shape an honest writer emits (safe name and username,
    /// an origin-only server). Invalid records are skipped on decode, never rewritten.
    static func isWireSafe(_ record: SourceSyncRecord) -> Bool {
        isSafeText(record.name.value)
            && (record.xtreamUsername.value.map(isSafeUsername) ?? true)
            && origin(of: record.xtreamServer.value) == record.xtreamServer.value
    }
}
