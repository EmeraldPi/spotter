import Foundation
import SpotterModels

public enum ChannelNameNormalizer {
    private static let dropTokens: Set<String> = [
        "hd", "fhd", "uhd", "4k", "2160p", "1080p", "720p", "sd", "hevc", "h265", "h264", "backup", "bkp",
    ]
    private static let backupTokens: Set<String> = ["backup", "bkp", "alt", "alternate"]

    public static func normalize(_ name: String) -> String {
        var scalars = Array(foldedLowercase(name).unicodeScalars)
        scalars = removingBracketed(scalars)
        scalars = removingPrefix(scalars)
        var tokens: [String] = []
        for token in tokenize(scalars) where !dropTokens.contains(token) {
            tokens.append(token)
        }
        return tokens.joined(separator: " ")
    }

    public static func quality(of name: String) -> StreamQuality {
        var best: StreamQuality?
        for token in tokenize(Array(name.lowercased().unicodeScalars)) {
            let found: StreamQuality? = switch token {
            case "uhd", "4k", "2160", "2160p": .uhd
            case "fhd", "1080", "1080p": .fhd
            case "hd", "720", "720p": .hd
            case "sd": .sd
            default: nil
            }
            if let found, found > (best ?? .sd) || best == nil { best = found }
        }
        return best ?? .unknown
    }

    public static func isBackup(_ name: String) -> Bool {
        tokenize(Array(name.lowercased().unicodeScalars)).contains { backupTokens.contains($0) }
    }

    private static func foldedLowercase(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    private static func isWordScalar(_ s: Unicode.Scalar) -> Bool {
        if s.isASCII {
            return (s.value >= 97 && s.value <= 122) || (s.value >= 48 && s.value <= 57) || (s.value >= 65 && s.value <= 90)
        }
        return s.properties.isAlphabetic || s.properties.numericType != nil
    }

    private static func tokenize(_ scalars: [Unicode.Scalar]) -> [String] {
        var tokens: [String] = []
        var current = String.UnicodeScalarView()
        for s in scalars {
            if isWordScalar(s) {
                current.append(s)
            } else if !current.isEmpty {
                tokens.append(String(current))
                current = String.UnicodeScalarView()
            }
        }
        if !current.isEmpty { tokens.append(String(current)) }
        return tokens
    }

    /// Removes `(...)` and `[...]` runs (an unmatched opener is left as punctuation).
    private static func removingBracketed(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        out.reserveCapacity(scalars.count)
        var closer: Unicode.Scalar?
        for (i, s) in scalars.enumerated() {
            if let c = closer {
                if s == c { closer = nil }
                continue
            }
            if s == "(" || s == "[" {
                let want: Unicode.Scalar = s == "(" ? ")" : "]"
                if scalars[(i + 1)...].contains(want) {
                    closer = want
                    continue
                }
            }
            out.append(s)
        }
        return out
    }

    private static let countryPrefixes: Set<String> = [
        "us", "uk", "ca", "au", "nz", "ie", "de", "fr", "es", "it", "nl", "be", "pt", "br", "mx", "ar", "in",
        "za", "se", "no", "dk", "fi", "pl", "tr", "gr", "ro", "ch", "at", "lat", "usa",
    ]

    /// Drops a leading country/provider code (from an allowlist) plus its `:`, `|` or `-` separator.
    private static func removingPrefix(_ scalars: [Unicode.Scalar]) -> [Unicode.Scalar] {
        var i = 0
        while i < scalars.count, i < 4, scalars[i].isASCII, scalars[i].value >= 97, scalars[i].value <= 122 { i += 1 }
        guard i >= 2, countryPrefixes.contains(String(String.UnicodeScalarView(scalars[0..<i]))) else { return scalars }
        var j = i
        while j < scalars.count, scalars[j].properties.isWhitespace { j += 1 }
        guard j < scalars.count, scalars[j] == ":" || scalars[j] == "|" || scalars[j] == "-" else { return scalars }
        j += 1
        while j < scalars.count, scalars[j].properties.isWhitespace { j += 1 }
        return Array(scalars[j...])
    }
}
