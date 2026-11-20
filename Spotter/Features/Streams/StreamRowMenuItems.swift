import SpotterModels

enum StreamRowMenuItems {
    /// One item per network the row can be pinned to. Broadcast rows offer only their own network; Guide and Name
    /// rows offer every network of the game. Pin state comes from `overrides`, never from `match.isPinned`.
    static func items(
        for match: StreamMatch, network: NetworkRef?, networks: [NetworkRef], overrides: MatchOverrides
    ) -> [(network: NetworkRef, isPinned: Bool)] {
        let offered = network.map { [$0] } ?? networks
        var seen = Set<String>()
        return offered.filter { seen.insert($0.key).inserted }.map { network in
            let pinned = overrides.pinnedChannel(networkKey: network.key, sourceID: match.channel.sourceID)
            return (network, pinned == match.channel.id)
        }
    }
}
