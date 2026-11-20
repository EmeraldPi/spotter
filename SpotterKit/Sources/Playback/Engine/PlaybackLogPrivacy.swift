import AetherEngine
import Foundation

/// Registers a stream URL's secret-bearing parts with the engine's log redaction before the URL is used.
///
/// Registered: the whole URL, decoded userinfo, query names/values and path segments (so arbitrary provider path
/// tokens are covered), including URLs nested inside encoded query values. Values under four bytes cannot be
/// registered; the engine's built-in redaction covers those only for standard shapes (userinfo, credential-named
/// query parameters, the Xtream `/live/<user>/<pass>/` layout). A short path segment outside those shapes cannot be
/// protected, so the URL is refused before any load and flagged for owner review rather than guessed at.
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
        if let user = components.user, !user.isEmpty { values.insert(components.percentEncodedUser?.removingPercentEncoding ?? user) }
        if let password = components.password, !password.isEmpty {
            values.insert(components.percentEncodedPassword?.removingPercentEncoding ?? password)
        }
        for item in components.queryItems ?? [] {
            if let value = item.value, !value.isEmpty {
                values.insert(value)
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
            let xtreamCredential = isXtream && (1...2).contains(index)
            if xtreamCredential || isBenignShortSegment(segment) { continue }
            unprotectable = true
        }
    }

    private static func isBenignShortSegment(_ segment: String) -> Bool {
        segment.allSatisfy(\.isASCII) && (segment.allSatisfy(\.isNumber) || structuralShortSegments.contains(segment.lowercased()))
    }
}
