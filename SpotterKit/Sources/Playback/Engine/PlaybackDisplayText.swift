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
        guard !carriesBasicCredential(trimmed) else { return nil }
        for token in trimmed.split(whereSeparator: \.isWhitespace) {
            if let url = URL(string: String(token)), url.scheme != nil || url.host() != nil { return nil }
        }
        // A secret of three or more characters matches anywhere. A one- or two-character secret matches only at
        // text boundaries (see `occurs`), so it cannot blank every name that merely contains that letter pair.
        let leaks = knownSecrets.contains { secret in
            let folded = secret.lowercased()
            if folded.isEmpty { return false }
            return folded.count >= 3 ? lowered.contains(folded) : occurs(folded, in: lowered)
        }
        guard !leaks else { return nil }
        return trimmed
    }

    /// True when `secret` appears in `text` as a unit: an edge that is a letter or digit must not touch another
    /// letter or digit, and an edge that is punctuation (`a-`) needs no boundary, so the credential is never
    /// split ("al" is not found inside "alaska", "a-" is found inside "a-team").
    private static func occurs(_ secret: String, in text: String) -> Bool {
        guard let first = secret.first, let last = secret.last else { return false }
        var searchStart = text.startIndex
        while let range = text.range(of: secret, range: searchStart..<text.endIndex) {
            let leftOK = !(first.isLetter || first.isNumber)
                || range.lowerBound == text.startIndex
                || !(text[text.index(before: range.lowerBound)].isLetter
                    || text[text.index(before: range.lowerBound)].isNumber)
            let rightOK = !(last.isLetter || last.isNumber)
                || range.upperBound == text.endIndex
                || !(text[range.upperBound].isLetter || text[range.upperBound].isNumber)
            if leftOK && rightOK { return true }
            searchStart = text.index(after: range.lowerBound)
        }
        return false
    }

    /// "Basic" followed, across spaces, brackets or other punctuation, by a base64 payload that decodes to
    /// `user:password` (a 0x3A byte). A name like "Basic Sports" decodes to no colon and stays a name.
    private static func carriesBasicCredential(_ text: String) -> Bool {
        let payloadChars: (Character) -> Bool = { $0.isLetter || $0.isNumber || "+=_-".contains($0) }
        var searchStart = text.startIndex
        // The scheme word is found at word boundaries on its own, independent of the payload alphabet, so
        // punctuation around it ("[-Basic dTpw]") cannot hide it.
        while let range = text.range(of: "basic", options: .caseInsensitive, range: searchStart..<text.endIndex) {
            searchStart = range.upperBound
            let leftOK = range.lowerBound == text.startIndex
                || !(text[text.index(before: range.lowerBound)].isLetter
                    || text[text.index(before: range.lowerBound)].isNumber)
            let rightOK = range.upperBound == text.endIndex
                || !(text[range.upperBound].isLetter || text[range.upperBound].isNumber)
            guard leftOK, rightOK else { continue }
            // The payload is the next run of base64 characters. Base64 is case-sensitive. The intact run is tried
            // first (a leading `+` or `-` can belong to the payload); only then are ambiguous leading
            // separators dropped and the remainder tried again ("Basic-dTpw").
            let afterScheme = text[range.upperBound...]
            let intact = String(afterScheme.drop { !payloadChars($0) }.prefix(while: payloadChars))
            let trimmed = String(afterScheme.drop { !($0.isLetter || $0.isNumber) }.prefix(while: payloadChars))
            if decodesToCredential(intact) || (trimmed != intact && decodesToCredential(trimmed)) { return true }
        }
        return false
    }

    /// True when `token` is base64 (url-safe or standard, padding optional) whose bytes contain `:`.
    private static func decodesToCredential(_ token: String) -> Bool {
        guard !token.isEmpty else { return false }
        var payload = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload) else { return false }
        return data.contains(0x3A)
    }

    /// Credential-shaped pieces of a stream URL. Credential fields (user, password, query values, and any URL
    /// nested inside a query value, recursively) are kept at any length; path segments (extension stripped) are
    /// kept only from three characters so ordinary short words are not over-matched. Xtream user/password path
    /// slots are kept at any length.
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
        // Split the ENCODED path first, then decode each segment, so a `%2F` inside a username cannot shift the
        // password out of its slot.
        let segments = url.path(percentEncoded: true).split(separator: "/").map {
            String($0).removingPercentEncoding ?? String($0)
        }
        // Xtream slots (`/live|movie|series/<user>/<password>/<id>`) are credentials at ANY length.
        for (index, segment) in segments.enumerated()
        where ["live", "movie", "series"].contains(segment.lowercased()) && index + 2 < segments.count {
            pieces.append(segments[index + 1])
            pieces.append(segments[index + 2])
        }
        for segment in segments {
            let piece = String(segment.split(separator: ".").first ?? Substring(segment))
            if piece.count >= 3 { pieces.append(piece) }
        }
        return pieces.filter { !$0.isEmpty }
    }
}
