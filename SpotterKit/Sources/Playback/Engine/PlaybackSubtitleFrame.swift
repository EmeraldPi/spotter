/// The cues the overlay may need now, with the source time they are measured on.
public struct PlaybackSubtitleFrame {
    public let lines: [PlaybackSubtitleLine]
    public let sourceTime: Double?
    public let followsPicture: Bool

    public init(lines: [PlaybackSubtitleLine], sourceTime: Double?, followsPicture: Bool) {
        self.lines = lines
        self.sourceTime = sourceTime
        self.followsPicture = followsPicture
    }

    /// A computed value: the frame is not `Sendable` (its lines can hold images), so it cannot be a shared global.
    public static var empty: PlaybackSubtitleFrame {
        PlaybackSubtitleFrame(lines: [], sourceTime: nil, followsPicture: false)
    }
}
