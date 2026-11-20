import SpotterModels

public struct BroadcastCandidate: Sendable, Hashable {
    public let channelIndex: Int
    public let network: NetworkRef
    public let isNational: Bool
    public let score: Int

    public init(channelIndex: Int, network: NetworkRef, isNational: Bool, score: Int) {
        self.channelIndex = channelIndex
        self.network = network
        self.isNational = isNational
        self.score = score
    }
}

public struct BroadcastMatcher: Sendable {
    private struct NamedEntry: Sendable {
        let index: Int
        let normalized: String
    }

    private static let blockedAffiliateWords: Set<String> = [
        "sports", "sport", "news", "business", "deportes", "soccer", "life", "kids", "family", "weather", "nation",
        "classic", "classics", "comedy", "cinema", "movies", "music", "plus", "now",
    ]

    private let resolver: NetworkResolver
    private let exact: [String: [Int]]
    private let bracket: [String: [Int]]
    private let compact: [String: [Int]]
    private let firstToken: [String: [NamedEntry]]

    /// Indexes each channel's name and tvgName once; `candidates(for:)` is dictionary lookups only.
    public init(channels: [Channel], resolver: NetworkResolver) {
        self.resolver = resolver
        var exact: [String: [Int]] = [:]
        var bracket: [String: [Int]] = [:]
        var compact: [String: [Int]] = [:]
        var firstToken: [String: [NamedEntry]] = [:]
        func add(_ dictionary: inout [String: [Int]], _ key: String, _ index: Int) {
            guard !key.isEmpty, dictionary[key]?.last != index else { return }
            dictionary[key, default: []].append(index)
        }
        for (index, channel) in channels.enumerated() {
            var names = [channel.name]
            if let tvg = channel.tvgName, !tvg.isEmpty, tvg != channel.name { names.append(tvg) }
            for name in names {
                let normalized = NetworkNormalizer.normalize(name)
                add(&exact, normalized, index)
                add(&compact, normalized.replacingOccurrences(of: " ", with: ""), index)
                add(&bracket, NetworkNormalizer.normalizeKeepingBrackets(name), index)
                if let first = normalized.split(separator: " ").first {
                    let token = String(first)
                    if firstToken[token]?.last?.index != index {
                        firstToken[token, default: []].append(NamedEntry(index: index, normalized: normalized))
                    }
                }
            }
        }
        self.exact = exact
        self.bracket = bracket
        self.compact = compact
        self.firstToken = firstToken
    }

    /// At most one candidate per channel: the highest score; on a tie, national beats local, then broadcast priority.
    public func candidates(for game: Game) -> [BroadcastCandidate] {
        var best: [Int: BroadcastCandidate] = [:]
        // Broadcasts are visited national first, by priority, so the first offer wins a tie.
        func offer(_ index: Int, _ network: NetworkRef, _ isNational: Bool, _ score: Int) {
            if let existing = best[index], existing.score >= score { return }
            best[index] = BroadcastCandidate(channelIndex: index, network: network, isNational: isNational, score: score)
        }

        for broadcast in game.nationalBroadcasts + game.localBroadcasts {
            guard let resolution = resolver.resolution(for: broadcast) else { continue }
            let network = resolution.network
            let national = broadcast.isNational

            if let alias = resolution.alias {
                let keys = resolver.table.channelKeys(for: alias)
                for key in keys {
                    for variant in [key] + NetworkAliasTable.feedTokens.map({ "\(key) \($0)" }) {
                        for index in exact[variant] ?? [] { offer(index, network, national, 100) }
                    }
                }
                if alias.affiliatePrefix, let first = keys.first?.split(separator: " ").first.map(String.init) {
                    for entry in firstToken[first] ?? [] where isAffiliate(entry.normalized, prefix: first) {
                        offer(entry.index, network, national, 80)
                    }
                }
            }

            var seen: Set<String> = []
            for name in [broadcast.name, broadcast.shortName] where seen.insert(name).inserted {
                for index in exact[NetworkNormalizer.normalize(name)] ?? [] { offer(index, network, national, 90) }
                for index in bracket[NetworkNormalizer.normalizeKeepingBrackets(name)] ?? [] {
                    offer(index, network, national, 90)
                }
                let compactKey = NetworkNormalizer.compact(name)
                if compactKey.count >= 3 {
                    for index in compact[compactKey] ?? [] { offer(index, network, national, 90) }
                }
            }

            if resolution.alias == nil, let sign = NetworkNormalizer.callSign(broadcast.callLetters) {
                for entry in firstToken[sign] ?? [] { offer(entry.index, network, national, 70) }
            }
        }
        return best.values.sorted { $0.channelIndex < $1.channelIndex }
    }

    private func isAffiliate(_ normalized: String, prefix: String) -> Bool {
        let tokens = normalized.split(separator: " ")
        guard tokens.count >= 2, tokens[0] == prefix else { return false }
        if Self.blockedAffiliateWords.contains(String(tokens[1])) { return false }
        return !resolver.table.isAliasChannelName(normalized)
    }
}
