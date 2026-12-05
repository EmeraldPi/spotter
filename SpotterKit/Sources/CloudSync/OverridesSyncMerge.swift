import Foundation

extension OverridesSyncDocument {
    /// Commutative, associative and idempotent join of two replicas: pins by element-set merge, exclusions by
    /// union keeping the earliest `createdAt`. It never prunes (it has no clock); `OverridesSyncMerge.merge`
    /// applies the 7-day window to BOTH INPUTS before joining (not to the result), so an expired earliest date can
    /// never erase a live later one. Consequence: a merge of already-pruned inputs is not the same as pruning after
    /// the join; callers needing the pruned form of an unmerged document use `pruningExclusions(before:)`.
    public func merged(with other: OverridesSyncDocument) -> OverridesSyncDocument {
        var exclusions = self.exclusions
        for (key, date) in other.exclusions { exclusions[key] = min(exclusions[key] ?? date, date) }
        return OverridesSyncDocument(pins: pins.merged(with: other.pins), exclusions: exclusions)
    }
}

public enum OverridesSyncMerge {
    /// The merge a device applies on a remote change: prune BOTH inputs at `now - 7d` (cutoff exclusive), then
    /// join. Expired entries never enter the merge domain, so the earliest LIVE date wins and replaying or
    /// regrouping the same inputs at the same `now` gives the same result (pruning after the join would let an
    /// expired earliest date erase a live later one, order-dependently).
    public static func merge(local: OverridesSyncDocument, remote: OverridesSyncDocument, now: Date)
        -> OverridesSyncDocument
    {
        let cutoff = now.addingTimeInterval(-OverridesSyncDocument.exclusionRetention)
        return local.pruningExclusions(before: cutoff).merged(with: remote.pruningExclusions(before: cutoff))
    }
}
