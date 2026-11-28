/// Chooses which cues the host overlay draws now.
public enum PlaybackSubtitleTimeline {
    /// `[]` when the source time is unknown or does not follow the picture; otherwise the lines with
    /// `start <= t < end`, ordered by `(start, id)`.
    public static func visible(_ frame: PlaybackSubtitleFrame) -> [PlaybackSubtitleLine] {
        guard let time = frame.sourceTime, frame.followsPicture else { return [] }
        return frame.lines
            .filter { $0.start <= time && time < $0.end }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}
