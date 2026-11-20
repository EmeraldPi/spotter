import Foundation

/// The result of adding a stream. Every UUID is a `MultiviewTile.id`, never a request or controller ID.
public enum MultiviewAddResult: Sendable, Equatable {
    case added(UUID)
    case existing(UUID)
    case full(limit: Int)
}
