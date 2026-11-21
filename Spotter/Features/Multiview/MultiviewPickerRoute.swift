import Foundation

/// Identifies which tile a swap picker is for. Holds only the stable tile ID, never an engine or URL.
struct MultiviewPickerRoute: Identifiable, Equatable {
    let tileID: UUID
    var id: UUID { tileID }
}
