import Foundation

public enum GuideURLs {
    /// Order: override (if any), then discovered URLs (M3U header or Xtream xmltv.php), deduplicated.
    public static func candidates(override: URL?, discovered: [URL]) -> [URL] {
        var seen = Set<URL>()
        return ((override.map { [$0] } ?? []) + discovered).filter { seen.insert($0).inserted }
    }
}
