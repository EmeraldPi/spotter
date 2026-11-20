import Foundation

/// The read/write seam for `sources.json`; `SourceLibrary` owns the JSON, the store owns the bytes.
public protocol SourcesFileStoring: Sendable {
    /// `nil` when the file doesn't exist; throws when it can't be read.
    func loadData() async throws -> Data?
    /// Replaces the file atomically.
    func saveData(_ data: Data) async throws
}
