import Foundation

/// Maps a system caption request's language to one of the stream's subtitle tracks.
public enum PlaybackCaptionMatching {
    /// The first unforced track in `language` (folded across 2/3-letter codes), else the first forced one. A nil
    /// language takes the first unforced track. Nil when nothing matches.
    public static func subtitleID(for language: String?, in tracks: [PlaybackTrack]) -> Int? {
        let wanted = language.flatMap(PlaybackLanguageIdentity.folded)
        let candidates: [PlaybackTrack]
        if language == nil {
            candidates = tracks
        } else {
            guard let wanted else { return nil }
            candidates = tracks.filter { $0.language.flatMap(PlaybackLanguageIdentity.folded) == wanted }
        }
        return (candidates.first { !$0.isForced } ?? (language == nil ? nil : candidates.first))?.id
    }
}
