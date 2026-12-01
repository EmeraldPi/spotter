import Foundation

extension OverridesSyncDocument {
    /// Commutative, associative and idempotent join of two replicas: pins by element-set merge, exclusions by
    /// union keeping the earliest `createdAt`. It never prunes (it has no clock); `OverridesSyncMerge.merge`
    /// applies the 7-day window to the merged result.
    public func merged(with other: OverridesSyncDocument) -> OverridesSyncDocument {
        var exclusions = self.exclusions
        for (key, date) in other.exclusions { exclusions[key] = min(exclusions[key] ?? date, date) }
        return OverridesSyncDocument(pins: pins.merged(with: other.pins), exclusions: exclusions)
    }
}

public enum OverridesSyncMerge {
    /// The merge a device applies on a remote change: join, then drop exclusions older than the 7-day window
    /// (`now - 7d`, cutoff exclusive). Pruning the MERGED result keeps each exclusion's earliest `createdAt`, so
    /// an exclusion one replica already pruned cannot return with a later date from another.
    public static func merge(local: OverridesSyncDocument, remote: OverridesSyncDocument, now: Date)
        -> OverridesSyncDocument
    {
        local.merged(with: remote)
            .pruningExclusions(before: now.addingTimeInterval(-OverridesSyncDocument.exclusionRetention))
    }
}
