import Foundation
import Playback

/// Where the remote's focus is on the Multiview screen. Focus alone never changes a stream.
enum TVMultiviewFocus: Hashable, Sendable {
    case tile(UUID, TVTileAction)
    case layout, closeAll
    /// An invisible strip between two diagonal button rows, which the remote can't cross by itself. Landing on it
    /// passes focus straight on to this tile's button.
    case crossing(UUID, TVTileAction)

    var tileID: UUID? {
        switch self {
        case .tile(let id, _), .crossing(let id, _): id
        case .layout, .closeAll: nil
        }
    }

    /// Where focus returns when the controls come back: the last place, if it still exists.
    static func restored(
        _ last: TVMultiviewFocus?, tileIDs: [UUID], actions: (UUID) -> [TVTileAction]
    ) -> TVMultiviewFocus? {
        switch last {
        case .tile(let id, let action) where tileIDs.contains(id):
            .tile(id, actions(id).contains(action) ? action : .replace)
        case .tile, .crossing, nil:
            tileIDs.first.map { .tile($0, .replace) }
        case .layout, .closeAll:
            last
        }
    }

    /// With one small tile over the big one's corner, the two button rows are diagonal and need the strips. More small
    /// tiles line up with the big one's buttons by themselves.
    static func needsCrossing(layout: MultiviewLayout, tileCount: Int) -> Bool {
        layout != .grid && tileCount == 2
    }

    /// Whether losing focus starts the quiet window. Yes on the tab bar, so it hides too; not behind a sheet or dialog,
    /// and not when the controls just hid, which would bring them straight back.
    static func startsQuietWindow(isPresenting: Bool, chromeVisible: Bool) -> Bool {
        !isPresenting && chromeVisible
    }

    /// Where the strip beside `id` leads when a small tile sits over the big one's corner: the near end of the other
    /// tile's buttons (Right from the big tile, Left from the small one).
    static func acrossCorner(
        from id: UUID, pinned: UUID, tileIDs: [UUID], actions: (UUID) -> [TVTileAction]
    ) -> TVMultiviewFocus? {
        guard let other = tileIDs.first(where: { $0 != id }) else { return nil }
        let action = id == pinned ? actions(other).first : actions(other).last
        return action.map { .crossing(other, $0) }
    }

    /// Where focus goes when a tile closes: the tile that takes its place, else the one before it.
    static func afterClosing(_ id: UUID, tileIDs: [UUID]) -> TVMultiviewFocus? {
        guard let index = tileIDs.firstIndex(of: id) else { return nil }
        let rest = tileIDs.filter { $0 != id }
        guard !rest.isEmpty else { return nil }
        return .tile(rest[min(index, rest.count - 1)], .close)
    }
}
