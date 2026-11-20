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

    /// Caches/Spotter/sources/<uuid>/ (channels.bin and guide.bin, both encrypted)
    public static func sourceCacheDirectory(_ id: SourceID) -> URL {
        URL.cachesDirectory.appending(path: "Spotter/sources/\(id.rawValue.uuidString)")
    }

    /// Application Support/Spotter/overrides.json (stream pins and wrong-game exclusions; no secrets)
    public static var matchOverridesFile: URL {
        URL.applicationSupportDirectory.appending(path: "Spotter/overrides.json")
    }

    /// Caches/Spotter/schedule.json
    public static var scheduleCacheFile: URL {
        URL.cachesDirectory.appending(path: "Spotter/schedule.json")
    }
}
