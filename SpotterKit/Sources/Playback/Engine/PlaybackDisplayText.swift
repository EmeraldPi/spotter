import Foundation

/// The positive filter for untrusted display names (channel or game names) before they reach Now Playing.
/// Anything URL- or credential-shaped is dropped, never redacted piecemeal.
public enum PlaybackDisplayText {
    private static let forbidden = ["://", "@", "?", "=", "%", "\\", "www."]

    public static func safe(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
            trimmed.count <= 120
        else { return nil }
        guard !trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
            return nil
        }
        let lowered = trimmed.lowercased()
        guard !forbidden.contains(where: { lowered.contains($0) }) else { return nil }
        for token in trimmed.split(whereSeparator: \.isWhitespace) {
            if let url = URL(string: String(token)), url.scheme != nil || url.host() != nil { return nil }
        }
        return trimmed
    }
}
