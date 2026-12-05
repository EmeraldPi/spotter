import Foundation
import SpotterModels

/// What this device's local stores hold, as the coordinator reports it to the engine.
public struct SyncSnapshot: Sendable, Equatable {
    public var preferences: Preferences
    public var sources: [Source]
    /// Sources the user explicitly deleted since the last report. Only these (and sources that disappear from
    /// `sources` between two reports) ever become tombstones; a source that is merely ABSENT, as after a purge,
    /// is never read as a deletion.
    public var deletedSources: Set<SourceID>
    public var overrides: MatchOverrides

    public init(
        preferences: Preferences = Preferences(), sources: [Source] = [], deletedSources: Set<SourceID> = [],
        overrides: MatchOverrides = MatchOverrides()
    ) {
        self.preferences = preferences
        self.sources = sources
        self.deletedSources = deletedSources
        self.overrides = overrides
    }
}

/// Evaluated by the engine UNDER its serial gate, so a queued call never diffs a stale, pre-captured snapshot.
public typealias SyncSnapshotProvider = @MainActor () -> SyncSnapshot
