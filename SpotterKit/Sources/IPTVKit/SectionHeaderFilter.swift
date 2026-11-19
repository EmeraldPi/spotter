import Foundation

public enum SectionHeaderFilter {
    /// Playlists use fake channels such as `##### SPORTS #####` as visual dividers.
    public static func isSectionHeader(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") && trimmed.hasSuffix("#") { return true }
        return !trimmed.unicodeScalars.contains { $0.properties.isAlphabetic || $0.properties.numericType != nil }
    }
}
