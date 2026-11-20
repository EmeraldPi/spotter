import Foundation

/// The outcome of a pure add preflight. Computing it allocates no tile, controller or engine.
public enum MultiviewAdmission: Sendable, Equatable {
    case available
    /// The request's channel already occupies this tile (a `MultiviewTile.id`).
    case existing(tileID: UUID)
    case full(limit: Int)
}
