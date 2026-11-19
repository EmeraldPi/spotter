import Foundation

public enum VODFilter {
    private static let vodExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v"]
    private static let vodSegments: Set<String> = ["movie", "series"]

    /// Phrases (already normalized) that mark a group as video-on-demand.
    private static let vodGroupPhrases: [[Substring]] = [
        ["vod"], ["movie"], ["movies"], ["film"], ["films"], ["series"],
        ["tv", "series"], ["tv", "shows"], ["box", "set"], ["box", "sets"],
    ]

    /// True for video-on-demand entries: the first path component is `movie` or `series`, the file
    /// extension is one only VOD uses, or the group is a VOD group (see `isVODGroup`).
    /// Later path components are ignored (a username may be "movie").
    public static func isVOD(url: URL, group: String?) -> Bool {
        if vodExtensions.contains(url.pathExtension.lowercased()) { return true }
        if let group, isVODGroup(group) { return true }
        let first = url.pathComponents.first { $0 != "/" }
        return first.map { vodSegments.contains($0.lowercased()) } ?? false
    }

    /// True when the group, lowercased with punctuation read as spaces, equals or starts with a VOD phrase
    /// as whole words ("VOD | Action", "Movies 4K"; not "Moviestar").
    public static func isVODGroup(_ group: String) -> Bool {
        let words = group.lowercased()
            .map { $0.isLetter || $0.isNumber ? $0 : " " }
            .split(separator: " ")
            .map { Substring(String($0)) }
        return vodGroupPhrases.contains { words.starts(with: $0) }
    }
}
