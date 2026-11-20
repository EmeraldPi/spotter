import SpotterModels

/// A forward-only, memory-only snapshot of the channels to try, starting at the selected one.
/// There is no previous or wrap-around; advancing past the last candidate fails and leaves the cursor in place.
public struct PlaybackQueue: Sendable {
    private var candidates: [PlaybackCandidate]
    private var index: Int

    /// Deduplicates by channel (first occurrence wins), drops everything before `selected`,
    /// and fails when `selected` is absent.
    public init?(candidates: [PlaybackCandidate], selected: ChannelID) {
        var seen = Set<ChannelID>()
        let unique = candidates.filter { seen.insert($0.id).inserted }
        guard let start = unique.firstIndex(where: { $0.id == selected }) else { return nil }
        self.candidates = Array(unique[start...])
        self.index = 0
    }

    public var current: PlaybackCandidate { candidates[index] }

    /// The current candidate and the ones after it.
    public var remainingCandidates: [PlaybackCandidate] { Array(candidates[index...]) }

    /// The next candidate after the current one whose channel is not excluded.
    public func next(excluding: Set<ChannelID> = []) -> PlaybackCandidate? {
        nextIndex(excluding: excluding).map { candidates[$0] }
    }

    /// Moves to the next non-excluded candidate. Returns false (and does not move) when there is none.
    @discardableResult
    public mutating func advance(excluding: Set<ChannelID> = []) -> Bool {
        guard let target = nextIndex(excluding: excluding) else { return false }
        index = target
        return true
    }

    private func nextIndex(excluding: Set<ChannelID>) -> Int? {
        candidates.indices.dropFirst(index + 1).first { !excluding.contains(candidates[$0].id) }
    }
}
