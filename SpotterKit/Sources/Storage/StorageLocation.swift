import Foundation
import SpotterModels

/// Well-known file locations. Directories are created by `JSONFileStore.save`, not here.
public enum StorageLocation {
    #if os(tvOS)
    /// Only creating under the pre-existing Caches directory works on the owner's Apple TV (mkdir fails 513
    /// for Application Support, direct Library children and Documents children alike). The JSON stores live in
    /// Caches/Spotter/ alongside the channel caches. Tradeoff, accepted: Caches is purgeable, so an OS storage
    /// purge drops these files and the app degrades to its empty-with-warning state (best-effort contract);
    /// Keychain secrets survive and channels re-download, but a purged source list means re-adding sources.
    /// iOS is unaffected.
    private static var persistentBase: URL {
        URL.cachesDirectory.appending(path: "Spotter/", directoryHint: .isDirectory)
    }
    #else
    private static var persistentBase: URL {
        URL.applicationSupportDirectory.appending(path: "Spotter/", directoryHint: .isDirectory)
    }
    #endif

    /// Caches/Spotter/preferences.json on tvOS (Application Support on iOS)
    public static var preferencesFile: URL {
        persistentBase.appending(path: "preferences.json")
    }

    /// Caches/Spotter/sources.json on tvOS (Application Support on iOS; [Source] + statuses; never secrets)
    public static var sourcesFile: URL {
        persistentBase.appending(path: "sources.json")
    }

    /// Caches/Spotter/sources/<uuid>/ (channels.bin and guide.bin, both encrypted)
    public static func sourceCacheDirectory(_ id: SourceID) -> URL {
        URL.cachesDirectory.appending(path: "Spotter/sources/\(id.rawValue.uuidString)")
    }

    /// Caches/Spotter/overrides.json on tvOS (Application Support on iOS; stream pins and wrong-game exclusions; no secrets)
    public static var matchOverridesFile: URL {
        persistentBase.appending(path: "overrides.json")
    }

    /// Caches/Spotter/sync.json on tvOS (Application Support on iOS; per-device sync state, a mirror of the
    /// Keychain `sync-enabled` flag plus merge bookkeeping; never secrets)
    public static var syncStateFile: URL {
        persistentBase.appending(path: "sync.json")
    }

    /// Caches/Spotter/schedule.json
    public static var scheduleCacheFile: URL {
        URL.cachesDirectory.appending(path: "Spotter/schedule.json")
    }
}
