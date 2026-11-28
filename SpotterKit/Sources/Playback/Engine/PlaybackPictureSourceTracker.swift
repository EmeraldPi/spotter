/// Adapter-only: internal to the Playback module, used by `AetherPlaybackEngine`. Not an app-facing API.
/// Detects replacement of the engine's picture source. The native layer is not a published property, so the
/// adapter asks again at every moment it could have changed; this says whether the answer is a different object.
struct PlaybackPictureSourceTracker {
    private weak var current: AnyObject?
    private var hadSource = false

    /// Prefers `native` over `software`. True only when the chosen object (or its absence) changed identity.
    mutating func update(native: AnyObject?, software: AnyObject?) -> Bool {
        let chosen = native ?? software
        let changed: Bool
        if let chosen {
            changed = !hadSource || chosen !== current
        } else {
            changed = hadSource
        }
        current = chosen
        hadSource = chosen != nil
        return changed
    }
}
