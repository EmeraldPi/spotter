import Foundation

public enum VODFilter {
    private static let vodExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v"]
    private static let vodSegments: Set<String> = ["movie", "series"]

    /// True for video-on-demand entries: a `/movie/` or `/series/` path segment, or a file extension
    /// that only VOD uses. `group` is accepted for future use but not consulted.
    public static func isVOD(url: URL, group: String?) -> Bool {
        if vodExtensions.contains(url.pathExtension.lowercased()) { return true }
        return url.pathComponents.contains { vodSegments.contains($0.lowercased()) }
    }
}
