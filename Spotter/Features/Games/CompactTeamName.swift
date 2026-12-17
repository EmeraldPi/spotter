import Foundation
import SpotterModels

/// Label for a compact card's team-name slot: the full name when it fits or truncates
/// readably, otherwise the shortest usable fallback. Pure and character-based, so the
/// choice is the same at every Dynamic Type size on the compact surface (card width and
/// font scale together) and both surfaces sharing `CompactGameCard` (Games feed and
/// league page) differ only by the `Surface` budgets below.
enum CompactTeamName {
    /// Name-slot budgets per surface, in characters at default Dynamic Type. The ladder
    /// shows the full name while at least half of it stays visible after tail truncation;
    /// the visible prefix carries the city/school.
    enum Surface {
        /// Games feed card (220pt base width): ~18 visible, readable to 34.
        case compact
        /// League-page full-width list row (~362pt): ~36 visible, readable to 72.
        case wide

        var slotCharacterBudget: Int {
            switch self {
            case .compact: 18
            case .wide: 36
            }
        }

        var readableTruncationMaximumLength: Int {
            switch self {
            case .compact: 34
            case .wide: 72
            }
        }
    }

    static func label(for competitor: Competitor, surface: Surface = .compact) -> String {
        label(displayName: competitor.displayName, shortName: competitor.shortName, abbreviation: competitor.abbreviation, surface: surface)
    }

    static func label(displayName: String, shortName: String, abbreviation: String, surface: Surface = .compact) -> String {
        let display = trimmed(displayName)
        let short = trimmed(shortName)
        let code = trimmed(abbreviation)

        guard !display.isEmpty else { return short.isEmpty ? code : short }
        guard display.count > surface.readableTruncationMaximumLength else { return display }
        if isUsable(short, displayName: display, abbreviation: code, surface: surface) { return short }
        if isUsable(code, displayName: display, abbreviation: short, surface: surface) { return code }
        return display
    }

    /// A fallback only counts when it is genuinely shorter than showing the full name
    /// truncated: non-empty, different from both names it would replace, and within budget.
    /// This rejects the tennis-doubles abbreviation, which is the full pair string.
    private static func isUsable(_ candidate: String, displayName: String, abbreviation: String, surface: Surface) -> Bool {
        !candidate.isEmpty && candidate != displayName && candidate != abbreviation
            && candidate.count <= surface.slotCharacterBudget
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
