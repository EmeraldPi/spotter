import Foundation
import IPTVKit

public enum NetworkNormalizer {
    private static let dropTokens: Set<String> = [
        "hd", "fhd", "uhd", "4k", "2160p", "1080p", "720p", "sd", "hevc", "h265", "h264", "backup", "bkp", "alt",
        "alternate",
    ]
    private static let countryPrefixes: Set<String> = [
        "us", "uk", "ca", "au", "nz", "ie", "de", "fr", "es", "it", "nl", "be", "pt", "br", "mx", "ar", "in",
        "za", "se", "no", "dk", "fi", "pl", "tr", "gr", "ro", "ch", "at", "lat", "usa",
    ]

    /// "+" → " plus ", "&" → " and ", then `ChannelNameNormalizer.normalize`. If that leaves nothing (e.g. "USA | HD",
    /// where "usa" was taken for a country prefix), falls back to the tokens minus quality/backup tokens.
    /// Feed words are NOT dropped here (that would merge "Bally Sports West" with "… East").
    public static func normalize(_ name: String) -> String {
        let spaced = name.replacingOccurrences(of: "+", with: " plus ").replacingOccurrences(of: "&", with: " and ")
        let result = ChannelNameNormalizer.normalize(spaced)
        if !result.isEmpty { return result }
        return MatchText.tokens(name).filter { !dropTokens.contains($0) }.joined(separator: " ")
    }

    /// Bracket-keeping variant ("NBC Sports [Bay Area]" → "nbc sports bay area").
    public static func normalizeKeepingBrackets(_ name: String) -> String {
        MatchText.tokens(String(removingLeadingCountryCode(name))).filter { !dropTokens.contains($0) }.joined(separator: " ")
    }

    /// Strips a leading allowlisted country code only when followed by `:`, `|` or `-`, or when bracketed ("[US]").
    private static func removingLeadingCountryCode(_ name: String) -> Substring {
        var rest = name.drop(while: \.isWhitespace)
        if let open = rest.first, open == "[" || open == "(" {
            let closer: Character = open == "[" ? "]" : ")"
            if let end = rest.firstIndex(of: closer),
                countryPrefixes.contains(rest[rest.index(after: rest.startIndex)..<end].lowercased())
            {
                return rest[rest.index(after: end)...]
            }
            return rest
        }
        let code = rest.prefix { $0.isASCII && $0.isLetter }
        guard (2...4).contains(code.count), countryPrefixes.contains(code.lowercased()) else { return rest }
        rest = rest.dropFirst(code.count).drop(while: \.isWhitespace)
        guard let separator = rest.first, ":|-".contains(separator) else { return name[...] }
        return rest.dropFirst()
    }

    /// `normalize` with spaces removed.
    public static func compact(_ name: String) -> String {
        normalize(name).replacingOccurrences(of: " ", with: "")
    }

    /// "KJZZ-TV" → "kjzz"; nil unless the result is a four-letter call sign starting with k or w.
    public static func callSign(_ callLetters: String?) -> String? {
        guard var value = callLetters?.lowercased().trimmingCharacters(in: .whitespaces) else { return nil }
        for suffix in ["-tv", "-dt", "-cd", "-ld"] where value.hasSuffix(suffix) {
            value.removeLast(suffix.count)
            break
        }
        guard value.count == 4, value.first == "k" || value.first == "w",
            value.unicodeScalars.allSatisfy({ $0.value >= 97 && $0.value <= 122 })
        else { return nil }
        return value
    }
}
