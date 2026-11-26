import Foundation

/// Move Up / Move Down for a row, as the arguments SwiftUI's `move(fromOffsets:toOffset:)` expects. Used by favorites and league
/// order only; there is no source-priority reorder on TV.
enum TVReorderStep {
    enum Direction: Sendable { case up, down }

    struct Move: Equatable, Sendable {
        let source: IndexSet
        let destination: Int
    }

    /// The move of the row at `index` by one place, or nil at an edge or when `index` is out of range.
    static func move(_ index: Int, _ direction: Direction, count: Int) -> Move? {
        switch direction {
        case .up:
            guard index > 0, index < count else { return nil }
            return Move(source: IndexSet(integer: index), destination: index - 1)
        case .down:
            guard index >= 0, index < count - 1 else { return nil }
            return Move(source: IndexSet(integer: index), destination: index + 2)
        }
    }
}
