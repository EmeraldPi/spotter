import SpotterModels

/// A forward-only, memory-only snapshot of the channels to try, starting at the selected one.
/// There is no previous or wrap-around; advancing past the last candidate fails and leaves the cursor in place.
public struct PlaybackQueue: Sendable {
    private var candidates: [PlaybackCandidate]
    private var index: Int
    /// Set by `reconcile`; nil until a reconciliation happened (the request's own matches are trusted until then).
    private var enabledSources: Set<SourceID>?
    private var validatedIDs: Set<ChannelID>?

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

    /// The current and following candidates that may actually be loaded: source enabled and, once a snapshot was
    /// reconciled, present in it. Candidates retained only because their source's snapshot is incomplete are
    /// excluded, so a queue rebuilt from this list can never wait on an unvalidated channel.
    public var loadableRemainingCandidates: [PlaybackCandidate] {
        candidates[index...].filter(isLoadable)
    }

    /// The next candidate after the current one whose channel is not excluded and may be loaded.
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

    /// Updates future URL inputs from `channelsByID` and prunes unavailable successors **without reordering or
    /// moving the cursor**. A candidate is removed when its source is disabled, or when its source's snapshot is
    /// complete and the channel is absent. The current candidate is never removed (it stays a display snapshot);
    /// the result says whether it is still available. Sources that are not complete (cache unreadable, empty or
    /// not yet loaded) prove nothing, so retained candidates stay, but later `next`/`advance` calls only consider
    /// candidates present in the validated snapshot.
    @discardableResult
    public mutating func reconcile(
        channelsByID: [ChannelID: Channel], enabledSources: Set<SourceID>, completeSources: Set<SourceID>
    ) -> Bool {
        self.enabledSources = enabledSources
        validatedIDs = Set(channelsByID.keys)

        func resolve(_ candidate: PlaybackCandidate) -> PlaybackCandidate? {
            let source = candidate.channel.sourceID
            guard enabledSources.contains(source) else { return nil }
            if let channel = channelsByID[candidate.id] {
                return PlaybackCandidate(channel: channel, sourceName: candidate.sourceName)
            }
            return completeSources.contains(source) ? nil : candidate
        }

        let currentAvailable: Bool
        if let updated = resolve(candidates[index]) {
            candidates[index] = updated
            currentAvailable = true
        } else {
            currentAvailable = false
        }
        let future = candidates[(index + 1)...].compactMap(resolve)
        candidates = Array(candidates[...index]) + future
        return currentAvailable
    }

    private func isLoadable(_ candidate: PlaybackCandidate) -> Bool {
        if let enabledSources, !enabledSources.contains(candidate.channel.sourceID) { return false }
        if let validatedIDs, !validatedIDs.contains(candidate.id) { return false }
        return true
    }

    private func nextIndex(excluding: Set<ChannelID>) -> Int? {
        candidates.indices.dropFirst(index + 1).first {
            !excluding.contains(candidates[$0].id) && isLoadable(candidates[$0])
        }
    }
}
