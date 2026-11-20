import SpotterModels

public struct NameCandidate: Sendable, Hashable {
    public let sourceIndex: Int
    /// Local to `sources[sourceIndex].channels`.
    public let channelIndex: Int
    public let score: Int

    public init(sourceIndex: Int, channelIndex: Int, score: Int) {
        self.sourceIndex = sourceIndex
        self.channelIndex = channelIndex
        self.score = score
    }
}

public struct NameIndex: Sendable {
    /// ref → position of the channel (parallel arrays; refs are assigned in source, then channel order).
    let refSources: [UInt32]
    let refChannels: [UInt32]
    let channels: [[Channel]]
    /// token → strictly ascending channel refs.
    let postings: [String: [UInt32]]

    /// Postings (UInt32 refs, stopwords skipped) over MatchText.tokens(channel.name) — the RAW name, so bracketed text
    /// like "ESPN+ 05 (Lakers vs Celtics)" stays. No per-channel token sets are kept: a candidate is re-tokenized only
    /// after the posting intersection.
    public init(sources: [SourceContent]) {
        var refSources: [UInt32] = []
        var refChannels: [UInt32] = []
        var postings: [String: [UInt32]] = [:]
        for (sourceIndex, source) in sources.enumerated() {
            for (channelIndex, channel) in source.channels.enumerated() {
                let ref = UInt32(refSources.count)
                refSources.append(UInt32(sourceIndex))
                refChannels.append(UInt32(channelIndex))
                var seen = Set<String>()
                for token in MatchText.tokens(channel.name) where !MatchText.isStopword(token) && seen.insert(token).inserted {
                    postings[token, default: []].append(ref)
                }
            }
        }
        self.refSources = refSources
        self.refChannels = refChannels
        self.channels = sources.map(\.channels)
        self.postings = postings
    }

    func channel(_ ref: UInt32) -> Channel {
        channels[Int(refSources[Int(ref)])][Int(refChannels[Int(ref)])]
    }

    /// Upper bound on the number of channels carrying any of `tokens`.
    func count(for tokens: Set<String>) -> Int {
        tokens.reduce(0) { $0 + (postings[$1]?.count ?? 0) }
    }

    func refs(for tokens: Set<String>) -> Set<UInt32> {
        var result = Set<UInt32>()
        for token in tokens { result.formUnion(postings[token] ?? []) }
        return result
    }

    func carries(_ ref: UInt32, anyOf tokens: Set<String>) -> Bool {
        for token in tokens {
            guard let list = postings[token] else { continue }
            var low = 0
            var high = list.count
            while low < high {
                let mid = (low + high) / 2
                if list[mid] < ref { low = mid + 1 } else { high = mid }
            }
            if low < list.count, list[low] == ref { return true }
        }
        return false
    }
}
