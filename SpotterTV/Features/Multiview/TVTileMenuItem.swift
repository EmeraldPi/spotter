import Playback

/// The items of a Multiview tile's long-press menu (mirrored as accessibility actions). There is deliberately no "Play
/// audio": clicking the tile IS that action on TV (owner decision, click-to-select).
enum TVTileMenuItem: Hashable, Sendable {
    case retry, tryNextStream, swapStream, remove

    var title: String {
        switch self {
        case .retry: "Retry"
        case .tryNextStream: "Try next stream"
        case .swapStream: "Swap Stream"
        case .remove: "Remove"
        }
    }

    var systemImage: String {
        switch self {
        case .retry: "arrow.clockwise"
        case .tryNextStream: "forward.end"
        case .swapStream: "arrow.left.arrow.right"
        case .remove: "xmark"
        }
    }

    var isDestructive: Bool { self == .remove }

    /// Retry and Try next only appear for a failed tile (and only when they can act); Swap and Remove always do.
    static func items(status: PlaybackStatus, canStartCurrentCandidate: Bool, hasNextStream: Bool) -> [TVTileMenuItem] {
        var items: [TVTileMenuItem] = []
        if status == .failed {
            if canStartCurrentCandidate { items.append(.retry) }
            if hasNextStream { items.append(.tryNextStream) }
        }
        items.append(contentsOf: [.swapStream, .remove])
        return items
    }
}
