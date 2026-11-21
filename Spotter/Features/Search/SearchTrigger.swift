import Foundation
import SpotterModels

/// Everything that should (re)start a search, as a cheap `Equatable` value for `.task(id:)`. It carries scalars
/// only: the schedule enters as `gamesRevision` and content as `contentRevision`, so typing never compares or
/// hashes `[Game]` or channel arrays. Enabled source IDs are part of it so a disable takes effect before the
/// content revision catches up.
struct SearchTrigger: Equatable {
    let query: String
    let requestID: UUID
    let gamesRevision: Int
    let contentRevision: Int
    let enabledSourceIDs: Set<SourceID>
    let isReady: Bool
    let isSelected: Bool
    let isRoot: Bool
    let isForeground: Bool

    /// Search only while the tab is selected, showing its root (not a pushed game page) and in the foreground.
    var shouldSearch: Bool { isSelected && isRoot && isForeground }
}
