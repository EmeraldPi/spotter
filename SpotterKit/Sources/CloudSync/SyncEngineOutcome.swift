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
    /// The engine epoch (`SyncEngine.generation`) this outcome was computed in. An applier must discard an
    /// outcome whose generation no longer equals the engine's: an account switch, consent change or restart
    /// happened since.
    public var generation: Int

    /// Nothing to apply (the generation is not content).
    public var isEmpty: Bool {
        preferences == nil && sources == nil && sourceEffects.isEmpty && overrides == nil && newConflicts.isEmpty
    }

    public init(
        preferences: Preferences? = nil, sources: [Source]? = nil, sourceEffects: SourceSyncEffects = SourceSyncEffects(),
        overrides: MatchOverrides? = nil, newConflicts: [SyncConflict] = [], generation: Int = 0
    ) {
        self.preferences = preferences
        self.sources = sources
        self.sourceEffects = sourceEffects
        self.overrides = overrides
        self.newConflicts = newConflicts
        self.generation = generation
    }
}
