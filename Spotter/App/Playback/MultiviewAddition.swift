import Foundation
import Playback

/// A request to add a stream to a full Multiview, waiting for the user to choose a tile to replace.
/// Memory-only; the request carries a secret-bearing stream URL.
struct MultiviewAddition: Identifiable {
    let id = UUID()
    let request: PlaybackRequest
    /// The controller ID of the full-screen player the request came from, if any.
    let fromSingleID: UUID?
}
