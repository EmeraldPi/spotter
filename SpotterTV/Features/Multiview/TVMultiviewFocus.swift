import Foundation

/// Where the remote's focus is on the Multiview screen. Focus alone never changes a stream.
enum TVMultiviewFocus: Hashable, Sendable {
    case tile(UUID, TVTileAction)
    case add, layout, closeAll

    var tileID: UUID? {
        if case .tile(let id, _) = self { id } else { nil }
    }

    /// Where focus returns when the controls come back: the last place, if it still exists.
    static func restored(
        _ last: TVMultiviewFocus?, tileIDs: [UUID], actions: (UUID) -> [TVTileAction]
    ) -> TVMultiviewFocus? {
        switch last {
        case .tile(let id, let action) where tileIDs.contains(id):
            .tile(id, actions(id).contains(action) ? action : .replace)
        case .tile, nil:
            tileIDs.first.map { .tile($0, .replace) }
        case .add, .layout, .closeAll:
            last
        }
    }

    /// Where focus goes when a tile closes: the tile that takes its place, else the one before it.
    static func afterClosing(_ id: UUID, tileIDs: [UUID]) -> TVMultiviewFocus? {
        guard let index = tileIDs.firstIndex(of: id) else { return nil }
        let rest = tileIDs.filter { $0 != id }
        guard !rest.isEmpty else { return nil }
        return .tile(rest[min(index, rest.count - 1)], .close)
    }
}
