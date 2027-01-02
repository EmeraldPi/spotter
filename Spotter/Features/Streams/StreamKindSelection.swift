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

    /// The row that reveals or hides `shortlist.others`.
    static func othersTitle(for shortlist: StreamShortlist, isExpanded: Bool) -> String {
        let count = shortlist.others.count
        guard shortlist.isConfirmed else {
            return isExpanded ? "Show Fewer" : "Show All · \(shortlist.visible.count + count)"
        }
        if shortlist.others.allSatisfy({ $0.basis == .tournament }) { return "Other Tournament Channels · \(count)" }
        let networks = Set(shortlist.others.map { $0.network?.displayName })
        if networks.count == 1, let name = networks.first ?? nil { return "Other \(name) Stations · \(count)" }
        return "Other Stations · \(count)"
    }

    /// The row that reveals or hides tennis channels that don't say which match they show.
    static func tennisChannelsTitle(count: Int) -> String { "Other Tennis Channels · \(count)" }

    static func title(for kind: MatchKind) -> String {
        switch kind {
        case .broadcast: "Broadcast"
        case .guide: "Guide"
        case .name: "Name"
        }
    }
}
