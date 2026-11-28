import Foundation

/// Positive grammars for engine-supplied strings. A value that is not in the grammar is nil, never trimmed or
/// masked, so nothing hostile can reach a row, an accessibility value or Now Playing.
public enum PlaybackFactSanitizer {
    private static let decoderVocabulary: Set<String> = [
        "stream-copy", "stream", "copy", "bridge", "bridged", "decoded", "decoder", "libavcodec", "coreaudio",
        "audiotoolbox", "passthrough", "atmos", "joc", "avplayer", "native", "software", "hardware",
    ]
    private static let knownCodecs: Set<String> = [
        "aac", "ac3", "eac3", "truehd", "mlp", "flac", "opus", "mp2", "mp3", "dts", "dtshd", "pcm", "alac", "vorbis",
    ]

    private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
    }

    private static func isASCIIAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
        isASCIILetter(scalar) || (scalar.value >= 48 && scalar.value <= 57)
    }

    /// Lowercased libavcodec spelling: `^[a-z0-9_]{1,16}$`.
    public static func codec(_ raw: String?) -> String? {
        guard let lowered = raw?.lowercased(), (1...16).contains(lowered.unicodeScalars.count) else { return nil }
        let allowed = lowered.unicodeScalars.allSatisfy { isASCIIAlphanumeric($0) || $0 == "_" }
        return allowed ? lowered : nil
    }

    /// `^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,2}$`.
    public static func languageTag(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        let primary = parts[0].unicodeScalars
        guard (2...3).contains(primary.count), primary.allSatisfy(isASCIILetter) else { return nil }
        for part in parts.dropFirst() {
            let scalars = part.unicodeScalars
            guard (2...8).contains(scalars.count), scalars.allSatisfy(isASCIIAlphanumeric) else { return nil }
        }
        return raw
    }

    /// The positive decoder-label grammar: 1-64 characters from `[A-Za-z0-9 +().→-]`, every word a known
    /// vocabulary or codec word. There is no shape-based allowance, so an unknown token is rejected.
    public static func decoderLabel(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), (1...64).contains(trimmed.count)
        else { return nil }
        let allowed = trimmed.unicodeScalars.allSatisfy {
            isASCIIAlphanumeric($0) || " +().→-".unicodeScalars.contains($0)
        }
        guard allowed else { return nil }
        let separators = CharacterSet(charactersIn: " +()→")
        let words = trimmed.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !words.isEmpty else { return nil }
        for word in words {
            let key = word.lowercased()
            guard decoderVocabulary.contains(key) || knownCodecs.contains(key) else { return nil }
        }
        return trimmed
    }

    /// A fixed word naming only the delivery, for a track or decoder with no safe label.
    public static func audioFallback(_ delivery: PlaybackAudioDelivery) -> String {
        switch delivery {
        case .streamCopy: "Stream copy"
        case .bridged: "Bridged"
        case .decoded: "Decoded"
        case .playerManaged: "Player managed"
        case .none, .noAudioInSource, .droppedNoPipeline: "Unknown"
        }
    }
}
