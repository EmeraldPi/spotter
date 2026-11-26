import Foundation

/// Splits a license into reading chunks so the remote can scroll it: each chunk ends after a maximal run of two or more
/// newlines (a paragraph break), and the chunks concatenate back to the exact original bytes.
enum TVLicenseParagraphs {
    static func split(_ text: String) -> [String] {
        var chunks: [String] = []
        var current = String.UnicodeScalarView()
        var newlines = 0
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                newlines += 1
            } else {
                if newlines >= 2 {
                    chunks.append(String(current))
                    current = String.UnicodeScalarView()
                }
                newlines = 0
            }
            current.append(scalar)
        }
        if !current.isEmpty { chunks.append(String(current)) }
        return chunks
    }
}
