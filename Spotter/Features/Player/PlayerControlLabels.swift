import Playback

/// The words and symbol for the Fit/Fill button. The button names what a tap does; its value names what is showing.
enum PlayerControlLabels {
    static func gravity(_ gravity: PlaybackVideoGravity) -> (title: String, value: String, systemImage: String) {
        switch gravity {
        case .fit: ("Fill screen", "Fit", "arrow.up.left.and.arrow.down.right")
        case .fill: ("Fit to screen", "Fill", "arrow.down.right.and.arrow.up.left")
        }
    }

    /// The Rotate button names what a tap does; its value names the orientation the player is in.
    static func rotation(isLandscape: Bool) -> (title: String, value: String, systemImage: String) {
        isLandscape
            ? ("Rotate to portrait", "Landscape", "rectangle.portrait.rotate")
            : ("Rotate to landscape", "Portrait", "rectangle.landscape.rotate")
    }
}
