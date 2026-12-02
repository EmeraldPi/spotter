import Foundation

/// Where a loaded sources list came from. An unreadable file is not an origin: `SourceLibrary.load()` throws.
public enum SourcesLoadOrigin: Sendable, Equatable {
    /// `sources.json` existed and decoded (it may hold zero sources).
    case file
    /// There was no `sources.json` at all (first launch, or the OS purged the file).
    case missing
}
