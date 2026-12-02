import Foundation
import SpotterModels

/// What a synced source list changes for THIS device, as `SourcesStore.applySynced` consumes it. It mirrors the
/// sync engine's effects field for field (the coordinator converts); it lives here so the store and its tests
/// need no CloudSync dependency. Statuses never appear here.
public struct SourcesApplyEffects: Sendable, Equatable {
    public var added: Set<SourceID>
    public var deleted: Set<SourceID>
    /// kind, server, username or guide-override flag changed.
    public var connectionChanged: Set<SourceID>
    public var renamed: Set<SourceID>
    public var enabledChanged: Set<SourceID>
    /// The relative order of sources that exist on both sides changed.
    public var reordered: Bool

    public init(
        added: Set<SourceID> = [], deleted: Set<SourceID> = [], connectionChanged: Set<SourceID> = [],
        renamed: Set<SourceID> = [], enabledChanged: Set<SourceID> = [], reordered: Bool = false
    ) {
        self.added = added
        self.deleted = deleted
        self.connectionChanged = connectionChanged
        self.renamed = renamed
        self.enabledChanged = enabledChanged
        self.reordered = reordered
    }

    public var isEmpty: Bool { self == SourcesApplyEffects() }

    /// Both sets of effects, for a snapshot that superseded an unapplied one.
    public func union(_ other: SourcesApplyEffects) -> SourcesApplyEffects {
        SourcesApplyEffects(
            added: added.union(other.added), deleted: deleted.union(other.deleted),
            connectionChanged: connectionChanged.union(other.connectionChanged),
            renamed: renamed.union(other.renamed), enabledChanged: enabledChanged.union(other.enabledChanged),
            reordered: reordered || other.reordered)
    }
}
