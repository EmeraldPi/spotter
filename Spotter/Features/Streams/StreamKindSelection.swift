import SpotterModels

enum StreamKindSelection {
    /// The tab to show: the user's choice, else the first non-empty list, else Broadcast.
    static func displayed(chosen: MatchKind?, matches: GameMatches?) -> MatchKind {
        chosen ?? matches?.firstNonEmptyKind ?? .broadcast
    }
}

extension StreamKindSelection {
    static func emptyMessage(for kind: MatchKind) -> String {
        switch kind {
        case .broadcast: "No channels match this game's networks."
        case .guide: "No guide listings mention both teams."
        case .name: "No channel names mention both teams."
        }
    }

    static func title(for kind: MatchKind) -> String {
        switch kind {
        case .broadcast: "Broadcast"
        case .guide: "Guide"
        case .name: "Name"
        }
    }
}
