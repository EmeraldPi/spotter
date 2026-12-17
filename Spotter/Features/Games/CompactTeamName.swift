import Foundation
import SpotterModels

/// Label for a compact card's team-name slot: the full name when it fits or truncates
/// readably, otherwise the shortest usable fallback. Pure and character-based, so the
/// choice is the same at every Dynamic Type size (card width and font scale together)
/// and on both surfaces that share `CompactGameCard` (Games feed and league page).
enum CompactTeamName {
    /// Characters the name slot shows at the compact card's base width, ellipsis included.
    static let slotCharacterBudget = 18
    /// Longest display name whose tail truncation still shows at least half the name
    /// (17 of 34 characters) at that budget. The visible prefix carries the city/school.
    static let readableTruncationMaximumLength = 34

    static func label(for competitor: Competitor) -> String {
        label(displayName: competitor.displayName, shortName: competitor.shortName, abbreviation: competitor.abbreviation)
    }

    static func label(displayName: String, shortName: String, abbreviation: String) -> String {
        let display = trimmed(displayName)
        let short = trimmed(shortName)
        let code = trimmed(abbreviation)

        guard !display.isEmpty else { return short.isEmpty ? code : short }
        guard display.count > readableTruncationMaximumLength else { return display }
        if isUsable(short, displayName: display, abbreviation: code) { return short }
        if isUsable(code, displayName: display, abbreviation: short) { return code }
        return display
    }

    /// A fallback only counts when it is genuinely shorter than showing the full name
    /// truncated: non-empty, different from both names it would replace, and within budget.
    /// This rejects the tennis-doubles abbreviation, which is the full pair string.
    private static func isUsable(_ candidate: String, displayName: String, abbreviation: String) -> Bool {
        !candidate.isEmpty && candidate != displayName && candidate != abbreviation
            && candidate.count <= slotCharacterBudget
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
