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
        for token in trimmed.split(whereSeparator: \.isWhitespace) {
            if let url = URL(string: String(token)), url.scheme != nil || url.host() != nil { return nil }
        }
        guard !knownSecrets.contains(where: { !$0.isEmpty && lowered.contains($0.lowercased()) }) else { return nil }
        return trimmed
    }

    /// Credential-shaped pieces of a stream URL: user, password, query values and path segments (extension
    /// stripped). Pieces shorter than three characters are ignored so ordinary words are not over-matched.
    public static func secrets(in url: URL) -> [String] {
        var pieces: [String] = []
        if let user = url.user(percentEncoded: false) { pieces.append(user) }
        if let password = url.password(percentEncoded: false) { pieces.append(password) }
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            pieces.append(contentsOf: items.compactMap(\.value))
        }
        for segment in url.path(percentEncoded: false).split(separator: "/") {
            pieces.append(String(segment.split(separator: ".").first ?? segment))
        }
        return pieces.filter { $0.count >= 3 }
    }
}
