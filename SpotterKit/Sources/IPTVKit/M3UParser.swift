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
    /// Errors thrown by the stream propagate unchanged. `progress` gets a throttled `.downloading` update per chunk
    /// and a final one whose count is the number of channels returned. On every early exit (cancellation, stream
    /// error, not a playlist) the stream's transfer is cancelled.
    ///
    /// - Parameter progress: Called on the loading task between reads; must return quickly (hand the value off,
    ///   don't do work) — a slow callback slows the download.
    public static func parse(
        bytes: HTTPByteStream, sourceID: SourceID, expectedBytes: Int64? = nil,
        progress: (@Sendable (LoadProgress) -> Void)? = nil
    ) async throws -> M3UPlaylist {
        try await parse(bytes: bytes, sourceID: sourceID, expectedBytes: expectedBytes, progress: progress, progressInterval: .milliseconds(100))
    }

    /// Test seam: `progressInterval` is not public; callers always get the 100 ms limit.
    @concurrent
    static func parse(
        bytes: HTTPByteStream, sourceID: SourceID, expectedBytes: Int64?,
        progress: (@Sendable (LoadProgress) -> Void)?, progressInterval: Duration
    ) async throws -> M3UPlaylist {
        var succeeded = false
        defer { if !succeeded { bytes.cancel() } }
        var splitter = M3ULineSplitter(sourceID: sourceID)
        var throttle = ProgressThrottle(minimumInterval: progressInterval)
        let startedAt = ContinuousClock.now
        var received: Int64 = 0
        for try await chunk in bytes {
            try Task.checkCancellation()
            splitter.feed(chunk)
            received += Int64(chunk.count)
            if let progress, throttle.shouldEmit(at: .now) {
                progress(LoadProgress(phase: .downloading, kind: .m3u, channels: splitter.channelCount, bytesReceived: received, bytesExpected: expectedBytes, startedAt: startedAt))
            }
        }
        let playlist = try splitter.finish()
        progress?(LoadProgress(phase: .downloading, kind: .m3u, channels: playlist.channels.count, bytesReceived: received, bytesExpected: expectedBytes, startedAt: startedAt))
        succeeded = true
        return playlist
    }
}
