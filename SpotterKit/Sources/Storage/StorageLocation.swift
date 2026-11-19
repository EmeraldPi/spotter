import Foundation
import SpotterModels

/// Well-known file locations. Directories are created by `JSONFileStore.save`, not here.
public enum StorageLocation {
    /// Application Support/Spotter/preferences.json
    public static var preferencesFile: URL {
        URL.applicationSupportDirectory.appending(path: "Spotter/preferences.json")
    }

    /// Application Support/Spotter/sources.json ([Source] + statuses; never secrets)
    public static var sourcesFile: URL {
        URL.applicationSupportDirectory.appending(path: "Spotter/sources.json")
    }

    /// Caches/Spotter/sources/<uuid>/ (channels.bin encrypted, guide.json plain)
    public static func sourceCacheDirectory(_ id: SourceID) -> URL {
        URL.cachesDirectory.appending(path: "Spotter/sources/\(id.rawValue.uuidString)")
    }

    /// Caches/Spotter/schedule.json
    public static var scheduleCacheFile: URL {
        URL.cachesDirectory.appending(path: "Spotter/schedule.json")
    }
}
