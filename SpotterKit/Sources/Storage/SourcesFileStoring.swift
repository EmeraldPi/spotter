import Foundation

/// The read/write seam for `sources.json`; `SourceLibrary` owns the JSON, the store owns the bytes.
public protocol SourcesFileStoring: Sendable {
    /// `nil` when the file doesn't exist; throws when it can't be read.
    func loadData() async throws -> Data?
    /// Replaces the file atomically.
    func saveData(_ data: Data) async throws
}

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
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }
}

/// The JSON configuration `JSONFileStore` uses (ISO8601 dates with milliseconds, plain ISO8601 accepted on read),
/// so files written by either load in both. Keep in sync with `JSONFileStore`.
enum SourcesFileCoding {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(string) { return date }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid ISO8601 date: \(string)"))
        }
        return decoder
    }
}
