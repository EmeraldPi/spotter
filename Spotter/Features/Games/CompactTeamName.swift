import Foundation
import SpotterModels

/// Candidate labels for a compact card's team-name slot, in preference order: the full
/// name, then the short name, then the abbreviation. `CompactTeamLine` renders them with
/// `ViewThatFits`, so the first one that fits the actual slot at the current Dynamic Type
/// size is shown whole and a truncated long name is avoided in favor of a shorter name.
enum CompactTeamName {
    static func candidates(for competitor: Competitor) -> [String] {
        candidates(displayName: competitor.displayName, shortName: competitor.shortName, abbreviation: competitor.abbreviation)
    }

    /// Trimmed, non-empty, de-duplicated names in preference order. An all-empty chain
    /// yields one empty candidate so the caller always has a view to render.
    static func candidates(displayName: String, shortName: String, abbreviation: String) -> [String] {
        var result: [String] = []
        for name in [displayName, shortName, abbreviation].map(trimmed) where !name.isEmpty && !result.contains(name) {
            result.append(name)
        }
        return result.isEmpty ? [""] : result
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
