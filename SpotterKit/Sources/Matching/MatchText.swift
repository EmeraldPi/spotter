import Foundation

public enum MatchText {
    /// Folds diacritics and case, maps "&" → "and" and "+" → "plus", splits on anything that isn't a letter or digit.
    public static func tokens(_ text: String) -> [String] {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        var result: [String] = []
        var current = String.UnicodeScalarView()
        func flush() {
            if !current.isEmpty {
                result.append(String(current))
                current = String.UnicodeScalarView()
            }
        }
        for scalar in folded.unicodeScalars {
            if scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
                current.append(scalar)
            } else if scalar == "&" {
                flush()
                result.append("and")
            } else if scalar == "+" {
                flush()
                result.append("plus")
            } else {
                flush()
            }
        }
        flush()
        return result
    }

    private static let abbreviationWords: Set<String> = ["vs", "v", "st", "mt", "ft", "no", "jr", "sr", "dr"]

    /// Text up to the first sentence end: ". ", "! ", "? " or a newline (whole text if none). A period does NOT end a
    /// sentence after a single letter ("J. ") or after vs, v, st, mt, ft, no, jr, sr, dr (case-insensitive).
    public static func firstSentence(_ text: String) -> String {
        let characters = Array(text)
        for index in characters.indices {
            let character = characters[index]
            if character == "\n" || character == "\r\n" {
                return String(characters[..<index])
            }
            guard character == "." || character == "!" || character == "?",
                index + 1 < characters.count, characters[index + 1] == " "
            else { continue }
            if character == "." {
                var start = index
                while start > 0, characters[start - 1].isLetter { start -= 1 }
                let word = String(characters[start..<index]).lowercased()
                if word.count == 1 || abbreviationWords.contains(word) { continue }
            }
            return String(characters[...index])
        }
        return text
    }

    private static let stopwords: Set<String> = [
        "at", "vs", "v", "in", "on", "no", "of", "the", "and", "or", "la", "le", "el", "de", "da", "di", "du", "us",
        "uk", "ca", "es", "fr", "it", "pt", "mx", "br", "ar", "au", "tv", "hd", "sd", "fhd", "uhd", "am", "pm", "et",
        "est", "pst", "ct", "cst", "mt", "mst", "live", "game", "match", "sport", "sports", "net", "network", "ch",
        "channel", "ppv",
    ]

    /// Tokens never indexed or used as abbreviations: 1-character tokens plus a fixed stoplist.
    public static func isStopword(_ token: String) -> Bool {
        token.count <= 1 || stopwords.contains(token)
    }
}
