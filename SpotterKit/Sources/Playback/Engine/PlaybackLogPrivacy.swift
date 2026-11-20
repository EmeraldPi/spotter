import AetherEngine
import Foundation

/// Registers a stream URL's secret-bearing parts with the engine's log redaction before the URL is used.
///
/// Registered: the whole URL, decoded userinfo, query names/values and path segments (so arbitrary provider path
/// tokens are covered), including URLs nested inside encoded query values. Values under four bytes cannot be
/// registered, so the engine's built-in redaction is the only protection. Probed against 7.70.0, it covers only:
/// the whole userinfo when there is no password, the *password* of `user:pass@`, the password slot of the Xtream
/// `/live|movie|series|timeshift/<user>/<pass>/` layout, and query parameters named exactly `password`, `pwd`,
/// `passwd`, `token`, `apikey`, `api_key`, `secret`, `signature`, `access_token`. It does NOT redact a short
/// `user` in `user:pass@`, a short Xtream username, or short values of other names (`username`, `user`, `key`...).
/// Also not hidden: `user:@` (empty password). Any short value outside the covered shapes - including EVERY short
/// query value of an unverified name, credential-like or not (`?hd=1`) - cannot be protected, so the URL is refused before any load and
/// flagged for owner review rather than guessed at.
enum PlaybackLogPrivacy {
    enum Outcome {
        case protected(Protection)
        /// The URL has a short arbitrary path segment no documented redaction shape covers.
        case unsupported
    }

    /// Balanced, idempotent ownership of one set of registrations. Other owners' registrations are reference-counted
    /// by the engine and are never affected by this one's release.
    @MainActor
    final class Protection {
        private var registered: [String]

        fileprivate init(registered: [String]) { self.registered = registered }

        func release() {
            let values = registered
            registered = []
            for value in values { EngineLog.unregisterSecret(value) }
        }

        isolated deinit { release() }
    }

    private static let minimumRegistrableBytes = 4
    private static let xtreamPrefixes: Set<String> = ["live", "movie", "series", "timeshift"]
    /// Query parameter names whose short values the engine's built-in redaction was verified (by probing) to hide.
    static let verifiedShortQueryNames: Set<String> = [
        "password", "pwd", "passwd", "token", "apikey", "api_key", "secret", "signature", "access_token",
    ]
    private static let structuralShortSegments: Set<String> = ["hls", "ts", "tv", "hd", "sd", "uhd", "fhd", "v1", "v2"]

    @MainActor
    static func protect(_ url: URL) -> Outcome {
        var values = Set<String>()
        var unprotectableShortSegment = false
        collect(url, into: &values, unprotectable: &unprotectableShortSegment, depth: 0)
        if unprotectableShortSegment { return .unsupported }
        var registered: [String] = []
        for value in values.sorted() where value.utf8.count >= minimumRegistrableBytes {
            if EngineLog.registerSecret(value) { registered.append(value) }
        }
        return .protected(Protection(registered: registered))
    }

    private static func collect(_ url: URL, into values: inout Set<String>, unprotectable: inout Bool, depth: Int) {
        values.insert(url.absoluteString)
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let user = components.percentEncodedUser.map { $0.removingPercentEncoding ?? $0 }
        let password = components.percentEncodedPassword.map { $0.removingPercentEncoding ?? $0 }
        if let user, !user.isEmpty { values.insert(user) }
        if let password, !password.isEmpty { values.insert(password) }
        // The engine hides a short password and a lone userinfo (`user@`), but not a short user once a colon is
        // present, even with an empty password (`user:@`, probed: nothing is redacted).
        if let user, !user.isEmpty, user.utf8.count < minimumRegistrableBytes, password != nil {
            unprotectable = true
        }
        for item in components.queryItems ?? [] {
            if let value = item.value, !value.isEmpty {
                values.insert(value)
                // Deliberately broad (owner ruling, pending validation against a real source): EVERY short value
                // of an unverified parameter name is refused, not only credential-looking names such as `username`.
                // Benign short values like `?hd=1` are refused too; telling them apart would be guesswork.
                if value.utf8.count < minimumRegistrableBytes, !verifiedShortQueryNames.contains(item.name) {
                    unprotectable = true
                }
                if depth < 3, let nested = URL(string: value), nested.scheme?.hasPrefix("http") == true, nested.host != nil {
                    collect(nested, into: &values, unprotectable: &unprotectable, depth: depth + 1)
                }
            }
        }
        let segments = components.percentEncodedPath.split(separator: "/").map {
            String($0).removingPercentEncoding ?? String($0)
        }
        let isXtream = segments.first.map { xtreamPrefixes.contains($0.lowercased()) } ?? false
        for (index, segment) in segments.enumerated() {
            values.insert(segment)
            guard segment.utf8.count < minimumRegistrableBytes else { continue }
            // Only the Xtream password slot is hidden by the engine; a short username slot is not.
            let xtreamCredential = isXtream && index == 2
            if xtreamCredential || isBenignShortSegment(segment) { continue }
            unprotectable = true
        }
    }

    private static func isBenignShortSegment(_ segment: String) -> Bool {
        segment.allSatisfy(\.isASCII) && (segment.allSatisfy(\.isNumber) || structuralShortSegments.contains(segment.lowercased()))
    }
}
