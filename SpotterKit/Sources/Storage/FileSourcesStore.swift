import Foundation

/// The production store: a file on disk, written atomically with parent directories created as needed.
public struct FileSourcesStore: SourcesFileStoring {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadData() async throws -> Data? {
        do {
            return try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    public func saveData(_ data: Data) async throws {
        #if DEBUG
        // TEMPORARY device diagnostic (remove before merge): reports which half fails with the Cocoa code and the
        // resolved directory. No secrets, credentials, file contents or messages — codes and fixed paths only.
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            print(
                "spotter-save-diag: mkdir failed code=\((error as? CocoaError)?.code.rawValue ?? -1) dir=\(fileURL.deletingLastPathComponent().path(percentEncoded: false))")
            throw error
        }
        do {
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print(
                "spotter-save-diag: write failed code=\((error as? CocoaError)?.code.rawValue ?? -1) path=\(fileURL.path(percentEncoded: false))")
            throw error
        }
        #else
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        #endif
    }
}
