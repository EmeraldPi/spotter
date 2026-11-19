import Foundation

public enum VODFilter {
    private static let vodExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v"]
    private static let vodSegments: Set<String> = ["movie", "series"]

    /// True for video-on-demand entries: the first path component is `movie` or `series`, or the file
    /// extension is one only VOD uses. Later components are ignored (a username may be "movie"). `group` is accepted for future use but not consulted.
    public static func isVOD(url: URL, group: String?) -> Bool {
        if vodExtensions.contains(url.pathExtension.lowercased()) { return true }
        let first = url.pathComponents.first { $0 != "/" }
        return first.map { vodSegments.contains($0.lowercased()) } ?? false
    }
}
