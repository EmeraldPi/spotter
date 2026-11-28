/// Whether an AirPlay receiver holds the audio while the picture stays on this device, and whether it could move.
public struct PlaybackAirPlayState: Equatable, Sendable {
    public let pictureStaysLocal: Bool
    public let pictureCanMoveToReceiver: Bool

    public init(pictureStaysLocal: Bool, pictureCanMoveToReceiver: Bool) {
        self.pictureStaysLocal = pictureStaysLocal
        self.pictureCanMoveToReceiver = pictureCanMoveToReceiver
    }

    public static let none = PlaybackAirPlayState(pictureStaysLocal: false, pictureCanMoveToReceiver: false)
}
