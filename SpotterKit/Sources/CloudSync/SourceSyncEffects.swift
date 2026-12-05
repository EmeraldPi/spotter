import Foundation
import SpotterModels

/// What applying a merge changes for THIS device (computed against the local document), so the store can react:
/// refresh a changed connection, drop a deleted source's data, and so on. Statuses never appear here.
public struct SourceSyncEffects: Sendable, Equatable {
    public var added: Set<SourceID> = []
    public var deleted: Set<SourceID> = []
    /// kind, server, username or guide-override flag changed.
    public var connectionChanged: Set<SourceID> = []
    public var renamed: Set<SourceID> = []
    public var enabledChanged: Set<SourceID> = []
    /// The relative order of sources that exist on both sides changed.
    public var reordered = false

    public init() {}

    public var isEmpty: Bool {
        self == SourceSyncEffects()
    }
}
