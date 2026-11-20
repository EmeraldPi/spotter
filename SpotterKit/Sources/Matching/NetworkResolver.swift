import SpotterModels

public struct NetworkResolver: Sendable {
    struct Resolution {
        let network: NetworkRef
        let alias: NetworkAlias?
    }

    let table: NetworkAliasTable

    public init(table: NetworkAliasTable = .standard) {
        self.table = table
    }

    /// Alias match (name, shortName, callLetters, slug) → alias key + display name. Otherwise, for `.tv`/`.unknown`
    /// media: key "name:<normalized name>", display name = shortName (fallback name). `nil` for non-matchable
    /// aliases and for unknown streaming/web broadcasts.
    public func network(for broadcast: Broadcast) -> NetworkRef? {
        resolution(for: broadcast)?.network
    }

    /// The game's distinct matchable networks, deduplicated by key, in broadcast priority order (national first).
    public func networks(for game: Game) -> [NetworkRef] {
        var seen: Set<String> = []
        var result: [NetworkRef] = []
        for broadcast in game.nationalBroadcasts + game.localBroadcasts {
            guard let ref = network(for: broadcast), seen.insert(ref.key).inserted else { continue }
            result.append(ref)
        }
        return result
    }

    func resolution(for broadcast: Broadcast) -> Resolution? {
        let candidates = [broadcast.name, broadcast.shortName, broadcast.callLetters, broadcast.slug]
        for candidate in candidates {
            guard let candidate else { continue }
            let normalized = NetworkNormalizer.normalize(candidate)
            guard !normalized.isEmpty, let alias = table.alias(forESPNName: normalized) else { continue }
            guard alias.matchable else { return nil }
            return Resolution(network: NetworkRef(key: alias.key, displayName: alias.displayName), alias: alias)
        }
        guard broadcast.medium == .tv || broadcast.medium == .unknown else { return nil }
        let normalized = NetworkNormalizer.normalize(broadcast.name)
        guard !normalized.isEmpty else { return nil }
        let display = broadcast.shortName.isEmpty ? broadcast.name : broadcast.shortName
        return Resolution(network: NetworkRef(key: "name:\(normalized)", displayName: display), alias: nil)
    }
}
