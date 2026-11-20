import Foundation
import SpotterModels

public struct GuideIndex: Sendable {
    struct ChannelKey: Hashable, Sendable {
        let sourceIndex: Int
        let guideChannelID: String
    }

    /// Indexed programmes sorted by start; a programme ref is its position here. Only programmes whose guide channel
    /// has at least one linked channel are kept.
    let programmes: [Programme]
    let programmeSources: [Int]
    let starts: [TimeInterval]
    /// token → ascending programme refs (so also ascending by start).
    let postings: [String: [UInt32]]
    let channelsByGuide: [ChannelKey: [Int]]

    /// Tokens per programme = MatchText.tokens(title + " " + subtitle + " " + firstSentence(summary)) + categories.
    /// Builds token → [UInt32 programme ref] postings (skipping MatchText.isStopword tokens and duplicates within one
    /// programme) and (sourceIndex, guideChannelID) → [channelIndex], skipping channels whose guideChannelID isn't in
    /// that source's guideChannelIDs. No per-programme token sets are kept: a candidate is re-tokenized only after it
    /// passes the time filter and the posting intersection.
    public init(sources: [SourceContent]) {
        var channelsByGuide: [ChannelKey: [Int]] = [:]
        for (sourceIndex, source) in sources.enumerated() {
            for (channelIndex, channel) in source.channels.enumerated() {
                guard let guideID = channel.guideChannelID, source.guideChannelIDs.contains(guideID) else { continue }
                channelsByGuide[ChannelKey(sourceIndex: sourceIndex, guideChannelID: guideID), default: []]
                    .append(channelIndex)
            }
        }

        var entries: [(sourceIndex: Int, programme: Programme)] = []
        for (sourceIndex, source) in sources.enumerated() {
            for programme in source.programmes
            where channelsByGuide[ChannelKey(sourceIndex: sourceIndex, guideChannelID: programme.guideChannelID)] != nil {
                entries.append((sourceIndex, programme))
            }
        }
        // Refs are assigned after this sort, so ref order == start order; ties break on source, guide channel and
        // title (then stable input order) to keep the index deterministic.
        entries = entries.enumerated().sorted { lhs, rhs in
            let (a, b) = (lhs.element, rhs.element)
            if a.programme.start != b.programme.start { return a.programme.start < b.programme.start }
            if a.sourceIndex != b.sourceIndex { return a.sourceIndex < b.sourceIndex }
            if a.programme.guideChannelID != b.programme.guideChannelID {
                return a.programme.guideChannelID < b.programme.guideChannelID
            }
            if a.programme.title != b.programme.title { return a.programme.title < b.programme.title }
            return lhs.offset < rhs.offset
        }.map(\.element)

        var postings: [String: [UInt32]] = [:]
        for (ref, entry) in entries.enumerated() {
            var seen = Set<String>()
            for token in Self.indexedTokens(entry.programme) where !MatchText.isStopword(token) && seen.insert(token).inserted {
                postings[token, default: []].append(UInt32(ref))
            }
        }

        #if DEBUG
            for list in postings.values {
                assert(zip(list, list.dropFirst()).allSatisfy { $0 < $1 }, "posting lists must be strictly increasing")
            }
        #endif

        self.programmes = entries.map(\.programme)
        self.programmeSources = entries.map(\.sourceIndex)
        self.starts = entries.map { $0.programme.start.timeIntervalSinceReferenceDate }
        self.postings = postings
        self.channelsByGuide = channelsByGuide
    }

    static func indexedTokens(_ programme: Programme) -> [String] {
        let text = [programme.title, programme.subtitle ?? "", MatchText.firstSentence(programme.summary ?? "")]
            .joined(separator: " ")
        return MatchText.tokens(text) + programme.categories.flatMap(MatchText.tokens)
    }

    /// First position in `list` whose programme starts at or after `lower`.
    private func lowerBound(_ list: [UInt32], _ lower: TimeInterval) -> Int {
        var low = 0
        var high = list.count
        while low < high {
            let mid = (low + high) / 2
            if starts[Int(list[mid])] < lower { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// Upper bound on the number of in-window hits for `tokens` (a programme with several tokens counts once per
    /// token). O(tokens × log n).
    func windowCount(for tokens: Set<String>, from lower: TimeInterval, through upper: TimeInterval) -> Int {
        var total = 0
        for token in tokens {
            guard let list = postings[token] else { continue }
            var low = lowerBound(list, lower)
            var high = list.count
            let first = low
            while low < high {
                let mid = (low + high) / 2
                if starts[Int(list[mid])] <= upper { low = mid + 1 } else { high = mid }
            }
            total += low - first
        }
        return total
    }

    /// Refs of programmes carrying any of `tokens` whose start lies in `[lower, upper]`.
    func refs(for tokens: Set<String>, from lower: TimeInterval, through upper: TimeInterval) -> Set<UInt32> {
        var result = Set<UInt32>()
        for token in tokens {
            guard let list = postings[token] else { continue }
            var position = lowerBound(list, lower)
            while position < list.count, starts[Int(list[position])] <= upper {
                result.insert(list[position])
                position += 1
            }
        }
        return result
    }

    /// Whether the programme `ref` carries any of `tokens` (binary search; no materialization).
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
