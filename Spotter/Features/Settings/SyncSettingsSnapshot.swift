import CloudSync

/// What the iCloud section shows, as plain values: the live coordinator state, or a DEBUG demo scenario.
struct SyncSettingsSnapshot: Equatable {
    var isEnabled: Bool
    var availability: SyncAvailability
    var conflicts: [SyncConflict]
}
