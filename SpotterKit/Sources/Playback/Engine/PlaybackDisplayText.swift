import Foundation

/// The positive filter for untrusted display names (channel or game names) before they reach Now Playing.
/// Anything URL- or credential-shaped is dropped, never redacted piecemeal.
public enum PlaybackDisplayText {
    private static let forbidden = ["://", "@", "?", "=", "%", "\\", "/", "www."]
    /// Words that introduce or name a credential. A name carrying one is dropped whole: a detached
    /// "Bearer abc123" has no URL shape to catch, so the keyword is the only signal.
    private static let credentialWords: Set<String> = [
        "bearer", "authorization", "password", "passwd", "pwd", "token", "apikey", "api_key", "secret", "username",
    ]

    /// `knownSecrets` are credential values the caller holds (stream URL user, password, query values, path
    /// segments). A name containing any of them, in any letter case, is dropped.
    public static func safe(_ raw: String?, knownSecrets: [String] = []) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
            trimmed.count <= 120
        else { return nil }
        guard !trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
            return nil
        }
        let lowered = trimmed.lowercased()
        guard !forbidden.contains(where: { lowered.contains($0) }) else { return nil }
        let words = lowered.split { !$0.isLetter && !$0.isNumber && $0 != "_" }
        guard !words.contains(where: { credentialWords.contains(String($0)) }) else { return nil }
        // A detached Basic credential: "Basic" followed by a base64-shaped token (padding optional).
        let tokens = lowered.split(whereSeparator: \.isWhitespace).map(String.init)
        for (index, token) in tokens.enumerated() where token == "basic" && index + 1 < tokens.count {
            let next = tokens[index + 1]
            if next.count >= 6, next.allSatisfy({ $0.isLetter || $0.isNumber || "+/=_-".contains($0) }) { return nil }
        }
        for token in trimmed.split(whereSeparator: \.isWhitespace) {
            if let url = URL(string: String(token)), url.scheme != nil || url.host() != nil { return nil }
        }
        // A secret of three or more characters matches anywhere; a one- or two-character secret matches a whole
        // word, so it cannot blank every name that merely contains that letter pair.
        let wordSet = Set(words.map(String.init))
        let leaks = knownSecrets.contains { secret in
            let folded = secret.lowercased()
            if folded.isEmpty { return false }
            return folded.count >= 3 ? lowered.contains(folded) : wordSet.contains(folded)
        }
        guard !leaks else { return nil }
        return trimmed
    }

    /// Credential-shaped pieces of a stream URL. Credential fields (user, password, query values, and any URL
    /// nested inside a query value, recursively) are kept at any length; path segments (extension stripped) are
    /// kept only from three characters so ordinary short words are not over-matched.
    public static func secrets(in url: URL) -> [String] {
        collectSecrets(in: url, depth: 0)
    }

    private static func collectSecrets(in url: URL, depth: Int) -> [String] {
        guard depth < 4 else { return [] }
        var pieces: [String] = []
        if let user = url.user(percentEncoded: false) { pieces.append(user) }
        if let password = url.password(percentEncoded: false) { pieces.append(password) }
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            guard let value = item.value, !value.isEmpty else { continue }
            pieces.append(value)
            if let nested = URL(string: value), nested.scheme != nil || nested.host() != nil {
                pieces.append(contentsOf: collectSecrets(in: nested, depth: depth + 1))
            }
        }
        for segment in url.path(percentEncoded: false).split(separator: "/") {
            let piece = String(segment.split(separator: ".").first ?? segment)
            if piece.count >= 3 { pieces.append(piece) }
        }
        return pieces.filter { !$0.isEmpty }
    }
}
