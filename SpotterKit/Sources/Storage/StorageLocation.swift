import Foundation
import SpotterModels

/// Well-known file locations. Directories are created by `JSONFileStore.save`, not here.
public enum StorageLocation {
    #if os(tvOS)
    /// tvOS refuses to create anything directly under Library on device (mkdir fails 513 for both
    /// Library/Application Support and Library/Spotter), while creating under the pre-existing Caches directory
    /// works. The JSON stores live under the pre-existing Documents directory instead: persistent (unlike
    /// Caches, which the OS may purge) and the same create-under-pre-existing shape that works. iOS is unaffected.
    private static var persistentBase: URL {
        URL.documentsDirectory.appending(path: "Spotter/", directoryHint: .isDirectory)
    }
    #else
    private static var persistentBase: URL {
        URL.applicationSupportDirectory.appending(path: "Spotter/", directoryHint: .isDirectory)
    }
    #endif

    /// Documents/Spotter/preferences.json on tvOS (Application Support on iOS)
    public static var preferencesFile: URL {
        persistentBase.appending(path: "preferences.json")
    }

    /// Documents/Spotter/sources.json on tvOS (Application Support on iOS; [Source] + statuses; never secrets)
    public static var sourcesFile: URL {
        persistentBase.appending(path: "sources.json")
    }

    /// Caches/Spotter/sources/<uuid>/ (channels.bin and guide.bin, both encrypted)
    public static func sourceCacheDirectory(_ id: SourceID) -> URL {
        URL.cachesDirectory.appending(path: "Spotter/sources/\(id.rawValue.uuidString)")
    }

    /// Documents/Spotter/overrides.json on tvOS (Application Support on iOS; stream pins and wrong-game exclusions; no secrets)
    public static var matchOverridesFile: URL {
        persistentBase.appending(path: "overrides.json")
    }

    /// Caches/Spotter/schedule.json
    public static var scheduleCacheFile: URL {
        URL.cachesDirectory.appending(path: "Spotter/schedule.json")
    }
}
