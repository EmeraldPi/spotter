/// The words and symbol for the player's Rotate button.
enum PlayerControlLabels {
    /// The Rotate button names what a tap does; its value names the orientation the player is in.
    static func rotation(isLandscape: Bool) -> (title: String, value: String, systemImage: String) {
        isLandscape
            ? ("Rotate to portrait", "Landscape", "rectangle.portrait.rotate")
            : ("Rotate to landscape", "Portrait", "rectangle.landscape.rotate")
    }
}
