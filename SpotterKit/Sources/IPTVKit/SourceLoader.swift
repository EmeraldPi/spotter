import Foundation
import SpotterModels
import SpotterNetworking

/// Loads a source's channels and guide. `ChannelLoad.guideURLs` holds only provider-discovered guide addresses;
/// the user's override is applied at fetch time (`GuideURLs.candidates`), so changing it never leaves a stale copy behind.
/// Errors are fixed-copy `SourceProblem`s; URLs never appear in them.
public struct SourceLoader: Sendable {
    private let loader: any HTTPDataLoading
    private let workDirectory: URL

    public init(loader: any HTTPDataLoading, workDirectory: URL) {
        self.loader = loader
        self.workDirectory = workDirectory
        Self.sweep(workDirectory)
    }

    /// Deletes anything a crashed run left behind. Only guide bodies use this directory.
    private static func sweep(_ directory: URL) {
        let fileManager = FileManager.default
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false)) else { return }
        for name in names { try? fileManager.removeItem(at: directory.appending(path: name)) }
    }

    /// - Parameter progress: Called on the loading task between reads; must return quickly (hand the value off,
    ///   don't do work) — a slow callback slows the download.
    public func loadChannels(
        _ configuration: SourceConfiguration, sourceID: SourceID,
        progress: (@Sendable (LoadProgress) -> Void)? = nil
    ) async throws -> ChannelLoad {
        let startedAt = ContinuousClock.now
        // Every update carries the one start time, whatever the inner loader computed.
        let report: (@Sendable (LoadProgress) -> Void)? = progress.map { progress in
            { @Sendable update in
                var update = update
                update.startedAt = startedAt
                progress(update)
            }
        }
        switch configuration {
        case .m3u(let url, _):
            report?(.connecting(.m3u, startedAt: startedAt))
            let playlist = try await loadPlaylist(url: url, sourceID: sourceID, progress: report)
            guard !playlist.channels.isEmpty else { throw SourceProblem.empty }
            return ChannelLoad(
                channels: playlist.channels,
                guideURLs: GuideURLs.candidates(override: nil, discovered: playlist.guideURLs),
                account: nil
            )
        case .xtream(let credentials, _):
            report?(.connecting(.xtream, startedAt: startedAt))
            let client = XtreamClient(loader: loader)
            let account = try await client.authenticate(credentials)
            let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: account, progress: report)
            guard !channels.isEmpty else { throw SourceProblem.empty }
            return ChannelLoad(
                channels: channels,
                guideURLs: [XtreamClient.guideURL(credentials)],
                account: account
            )
        }
    }

    /// Tries each URL in order; the first that downloads and parses wins.
    public func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad {
        var downloadedAny = false
        for url in urls {
            let directory = try makeWorkDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            try Task.checkCancellation()
            let file: URL
            do {
                file = try await streamToFile(url, into: directory)
            } catch is CancellationError {
                throw CancellationError()
            } catch SourceProblem.storage {
                throw SourceProblem.storage
            } catch {
                continue
            }
            downloadedAny = true
            if let guide = try? await Self.parseGuide(file: file, directory: directory, window: window) {
                return GuideLoad(guide: guide)
            }
            try Task.checkCancellation()
        }
        throw downloadedAny ? SourceProblem.guideUnreadable : SourceProblem.guideUnavailable
    }

    // MARK: - Helpers

    /// Streams the playlist straight into the parser: a credential-bearing playlist never touches disk.
    private func loadPlaylist(url: URL, sourceID: SourceID, progress: (@Sendable (LoadProgress) -> Void)?) async throws -> M3UPlaylist {
        let stream: HTTPByteStream
        let response: HTTPURLResponse
        do {
            (stream, response) = try await loader.bytes(for: .spotter(url, timeout: 300))
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            throw SourceProblem.unreachable
        }
        guard (200..<300).contains(response.statusCode) else {
            stream.cancel()
            throw SourceProblem.unreachable
        }
        do {
            return try await M3UParser.parse(bytes: stream, sourceID: sourceID, expectedBytes: LoadProgress.expectedBytes(of: response), progress: progress)
        } catch let problem as SourceProblem {
            throw problem
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            throw SourceProblem.unreachable
        }
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    private func makeWorkDirectory() throws -> URL {
        let directory = workDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw SourceProblem.storage
        }
        return directory
    }

    /// Streams the body into `directory/download` through `bytes(for:)` (the guide URL may carry credentials; the body
    /// doesn't). Throws `.unreachable` (transport/non-2xx/mid-body drop), `.storage` (local file failure) or
    /// `CancellationError`. The stream is cancelled on every thrown exit and the handle is always closed.
    private func streamToFile(_ url: URL, into directory: URL) async throws -> URL {
        let stream: HTTPByteStream
        let response: HTTPURLResponse
        do {
            (stream, response) = try await loader.bytes(for: .spotter(url, timeout: 120))
        } catch {
            if Self.isCancellation(error) { throw CancellationError() }
            throw SourceProblem.unreachable
        }
        let destination = directory.appending(path: "download")
        var handle: FileHandle?
        defer { try? handle?.close() }
        do {
            guard (200..<300).contains(response.statusCode) else { throw SourceProblem.unreachable }
            guard FileManager.default.createFile(atPath: destination.path(percentEncoded: false), contents: nil) else {
                throw SourceProblem.storage
            }
            do { handle = try FileHandle(forWritingTo: destination) } catch { throw SourceProblem.storage }
            for try await chunk in stream {
                do { try handle?.write(contentsOf: chunk) } catch { throw SourceProblem.storage }
                try Task.checkCancellation()
            }
            return destination
        } catch {
            stream.cancel()
            if let problem = error as? SourceProblem { throw problem }
            if Self.isCancellation(error) { throw CancellationError() }
            throw SourceProblem.unreachable
        }
    }

    @concurrent
    private static func parseGuide(file: URL, directory: URL, window: GuideWindow) async throws -> XMLTVGuide {
        if try GzipInflater.isGzip(fileURL: file) {
            let inflated = directory.appending(path: "inflated.xml")
            try GzipInflater.inflate(fileURL: file, to: inflated)
            return try XMLTVParser.parse(fileURL: inflated, window: window)
        }
        return try XMLTVParser.parse(fileURL: file, window: window)
    }
}
