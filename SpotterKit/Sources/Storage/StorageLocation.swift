import Foundation
import SpotterModels

/// Well-known file locations. Directories are created by `JSONFileStore.save`, not here.
public enum StorageLocation {
    #if os(tvOS)
    /// tvOS refuses to create Library/Application Support (mkdir fails 513 on device, so no JSON store ever
    /// persists there), while Library itself is writable (Preferences and Caches prove it). The JSON stores live
    /// directly under Library on tvOS instead. iOS is unaffected.
    private static var persistentBase: URL {
        URL.libraryDirectory.appending(path: "Spotter/", directoryHint: .isDirectory)
    }
    #else
    private static var persistentBase: URL {
        URL.applicationSupportDirectory.appending(path: "Spotter/", directoryHint: .isDirectory)
    }
    #endif

    /// Library/Spotter/preferences.json (Application Support on iOS)
    public static var preferencesFile: URL {
        persistentBase.appending(path: "preferences.json")
    }

    /// Library/Spotter/sources.json (Application Support on iOS; [Source] + statuses; never secrets)
    public static var sourcesFile: URL {
        persistentBase.appending(path: "sources.json")
    }

    /// Caches/Spotter/sources/<uuid>/ (channels.bin and guide.bin, both encrypted)
    public static func sourceCacheDirectory(_ id: SourceID) -> URL {
        URL.cachesDirectory.appending(path: "Spotter/sources/\(id.rawValue.uuidString)")
    }

    /// Library/Spotter/overrides.json (Application Support on iOS; stream pins and wrong-game exclusions; no secrets)
    public static var matchOverridesFile: URL {
        persistentBase.appending(path: "overrides.json")
    }

    /// Caches/Spotter/schedule.json
    public static var scheduleCacheFile: URL {
        URL.cachesDirectory.appending(path: "Spotter/schedule.json")
    }
}
