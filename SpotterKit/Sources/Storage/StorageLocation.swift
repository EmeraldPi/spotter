import Foundation

/// Well-known file locations. Directories are created by `JSONFileStore.save`, not here.
public enum StorageLocation {
    /// Application Support/Spotter/preferences.json
    public static var preferencesFile: URL {
        URL.applicationSupportDirectory.appending(path: "Spotter/preferences.json")
    }

    /// Caches/Spotter/schedule.json
    public static var scheduleCacheFile: URL {
        URL.cachesDirectory.appending(path: "Spotter/schedule.json")
    }
}
