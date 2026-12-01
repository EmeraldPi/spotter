import Foundation
import SpotterModels

/// What a sync pass changes for THIS device. Every field is nil/empty when nothing changed, so a remote change
/// that was already known yields `SyncEngineOutcome()`.
///
/// `sources` is the merged wire projection (origin-only servers, maybe empty names or no username); the source
/// store applies it under the keep-local rules (Task 8), using `sourceEffects` to tell an added source from a
/// rename, a connection change, an enable toggle or a reorder.
public struct SyncEngineOutcome: Sendable, Equatable {
    public var preferences: Preferences?
    public var sources: [Source]?
    public var sourceEffects: SourceSyncEffects
    public var overrides: MatchOverrides?
    /// Conflict rows raised (or replaced with different values) by this pass.
    public var newConflicts: [SyncConflict]

    public init(
        preferences: Preferences? = nil, sources: [Source]? = nil, sourceEffects: SourceSyncEffects = SourceSyncEffects(),
        overrides: MatchOverrides? = nil, newConflicts: [SyncConflict] = []
    ) {
        self.preferences = preferences
        self.sources = sources
        self.sourceEffects = sourceEffects
        self.overrides = overrides
        self.newConflicts = newConflicts
    }
}
