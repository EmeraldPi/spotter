/// One selectable row of a track picker. `id` is the engine track ID, or nil for the Off row.
struct PlayerTrackPickerRow: Equatable {
    let id: Int?
    let title: String
    let isSelected: Bool
    let isEnabled: Bool
}
