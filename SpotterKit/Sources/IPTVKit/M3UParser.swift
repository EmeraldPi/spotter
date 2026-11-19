import Foundation
import SpotterModels
import SpotterNetworking

public enum M3UParser {
    static let chunkSize = 64 * 1024

    /// Reads `fileURL` in 64 KB chunks and parses it line by line. Invalid UTF-8 never fails the parse.
    public static func parse(fileURL: URL, sourceID: SourceID) throws -> M3UPlaylist {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: fileURL)
        } catch {
            throw SourceProblem.storage
        }
        defer { try? handle.close() }

        var splitter = M3ULineSplitter(sourceID: sourceID)
        while true {
            let chunk: Data
            do {
                chunk = try handle.read(upToCount: chunkSize) ?? Data()
            } catch {
                throw SourceProblem.storage
            }
            if chunk.isEmpty { break }
            splitter.feed(chunk)
        }
        return try splitter.finish()
    }

    /// Parses a streamed body without it ever touching disk or becoming one big string.
    /// Errors thrown by the stream propagate unchanged.
    @concurrent
    public static func parse(bytes: HTTPByteStream, sourceID: SourceID) async throws -> M3UPlaylist {
        var splitter = M3ULineSplitter(sourceID: sourceID)
        for try await chunk in bytes {
            try Task.checkCancellation()
            splitter.feed(chunk)
        }
        return try splitter.finish()
    }
}
