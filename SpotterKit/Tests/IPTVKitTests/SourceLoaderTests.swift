import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct SourceLoaderTests {
    let sourceID = SourceID.new()
    let credentials = XtreamCredentials(server: URL(string: "http://example.com:8080")!, username: "demo", password: "s3cret")
    let window = GuideWindow(start: Date(timeIntervalSince1970: 1_700_000_000), end: Date(timeIntervalSince1970: 1_900_000_000))

    func fixture(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"))
    }

    func workDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "work-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func leftovers(_ dir: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: dir.path(percentEncoded: false))
    }

    @Test func m3uHappyPath() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([("playlist.m3u", .file(fixture("m3u-basic", "m3u"), status: 200))])
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: nil), sourceID: sourceID)
        #expect(load.channels.count == 3)
        #expect(load.guideURLs == [URL(string: "http://guide.example.com/epg.xml.gz")!])
        #expect(load.account == nil)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func m3uChannelLoadCarriesOnlyDiscoveredGuideURLs() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([("playlist.m3u", .file(fixture("m3u-basic", "m3u"), status: 200))])
        let override = URL(string: "http://mine.example.com/g.xml")!
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: override), sourceID: sourceID)
        #expect(load.guideURLs == [URL(string: "http://guide.example.com/epg.xml.gz")!])
        #expect(!load.guideURLs.contains(override))
    }

    @Test func m3u404IsUnreachable() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([("playlist.m3u", .file(fixture("m3u-basic", "m3u"), status: 404))])
        let sut = SourceLoader(loader: loader, workDirectory: work)
        await #expect(throws: SourceProblem.unreachable) {
            try await sut.loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: nil), sourceID: sourceID)
        }
        #expect(try leftovers(work).isEmpty)
    }

    @Test func transportFailureIsUnreachable() async throws {
        let work = try workDirectory()
        let sut = SourceLoader(loader: FileStubLoader([("playlist.m3u", .failure)]), workDirectory: work)
        await #expect(throws: SourceProblem.unreachable) {
            try await sut.loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: nil), sourceID: sourceID)
        }
    }

    @Test func emptyPlaylistIsEmpty() async throws {
        let work = try workDirectory()
        let loader = FileStubLoader([("playlist.m3u", .body(Data("#EXTM3U\n#EXTINF:-1,##### SPORTS #####\nhttp://tv.example.com/live/u/p/1.ts\n".utf8), status: 200))])
        let sut = SourceLoader(loader: loader, workDirectory: work)
        await #expect(throws: SourceProblem.empty) {
            try await sut.loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: nil), sourceID: sourceID)
        }
        #expect(try leftovers(work).isEmpty)
    }

    @Test func xtreamHappyPath() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([
            ("get_live_streams", .file(fixture("xtream-live-streams", "json"), status: 200)),
            ("get_live_categories", .file(fixture("xtream-live-categories", "json"), status: 200)),
            ("player_api.php", .file(fixture("xtream-auth-active", "json"), status: 200)),
        ])
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadChannels(.xtream(credentials, guideOverride: nil), sourceID: sourceID)
        #expect(!load.channels.isEmpty)
        #expect(load.account?.maxConnections == 2)
        #expect(load.guideURLs == [XtreamClient.guideURL(credentials)])
        #expect(try leftovers(work).isEmpty)
    }

    @Test func xtreamChannelLoadCarriesOnlyDiscoveredGuideURLs() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([
            ("get_live_streams", .file(fixture("xtream-live-streams", "json"), status: 200)),
            ("get_live_categories", .file(fixture("xtream-live-categories", "json"), status: 200)),
            ("player_api.php", .file(fixture("xtream-auth-active", "json"), status: 200)),
        ])
        let override = URL(string: "http://mine.example.com/g.xml")!
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadChannels(.xtream(credentials, guideOverride: override), sourceID: sourceID)
        #expect(load.guideURLs == [XtreamClient.guideURL(credentials)])
        #expect(!load.guideURLs.contains(override))
    }

    @Test func guideFirstURL404ThenSecondOK() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([
            ("bad.xml", .body(Data(), status: 404)),
            ("good.xml", .file(fixture("xmltv-basic", "xml"), status: 200)),
        ])
        let load = try await SourceLoader(loader: loader, workDirectory: work).loadGuide(
            urls: [URL(string: "http://g.example.com/bad.xml")!, URL(string: "http://g.example.com/good.xml")!], window: window
        )
        #expect(load.guide.channels.map(\.id) == ["espn.us", "cnn.us"])
        #expect(try leftovers(work).isEmpty)
    }

    @Test func gzipGuideIsInflated() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([("g.xml.gz", .file(fixture("xmltv-basic", "xml.gz"), status: 200))])
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadGuide(urls: [URL(string: "http://g.example.com/g.xml.gz")!], window: window)
        #expect(load.guide.channels.count == 2)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func garbageGuideIsUnreadable() async throws {
        let work = try workDirectory()
        let loader = FileStubLoader([("g.xml", .body(Data("not xml at all <<<".utf8), status: 200))])
        let sut = SourceLoader(loader: loader, workDirectory: work)
        await #expect(throws: SourceProblem.guideUnreadable) {
            try await sut.loadGuide(urls: [URL(string: "http://g.example.com/g.xml")!], window: window)
        }
        #expect(try leftovers(work).isEmpty)
    }

    @Test func nothingDownloadedIsUnavailable() async throws {
        let work = try workDirectory()
        let loader = FileStubLoader([("g.xml", .body(Data(), status: 500))])
        let sut = SourceLoader(loader: loader, workDirectory: work)
        await #expect(throws: SourceProblem.guideUnavailable) {
            try await sut.loadGuide(urls: [URL(string: "http://g.example.com/g.xml")!], window: window)
        }
    }

    @Test func emptyURLListIsUnavailable() async throws {
        let sut = SourceLoader(loader: FileStubLoader([]), workDirectory: try workDirectory())
        await #expect(throws: SourceProblem.guideUnavailable) { try await sut.loadGuide(urls: [], window: window) }
    }

    @Test func candidatesDeduplicateKeepingOrder() {
        let a = URL(string: "http://a.example.com")!, b = URL(string: "http://b.example.com")!
        #expect(GuideURLs.candidates(override: b, discovered: [a, b]) == [b, a])
        #expect(GuideURLs.candidates(override: nil, discovered: [a, a]) == [a])
    }

    @Test func headerOnlyPlaylistIsEmpty() async throws {
        let work = try workDirectory()
        let sut = SourceLoader(loader: FileStubLoader([("playlist.m3u", .body(Data("\n#EXTM3U\n".utf8), status: 200))]), workDirectory: work)
        await #expect(throws: SourceProblem.empty) {
            try await sut.loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: nil), sourceID: sourceID)
        }
    }

    @Test func htmlIsNotAPlaylist() async throws {
        let work = try workDirectory()
        let sut = SourceLoader(loader: FileStubLoader([("playlist.m3u", .body(Data("<html><body>Hi</body></html>".utf8), status: 200))]), workDirectory: work)
        await #expect(throws: SourceProblem.notAPlaylist) {
            try await sut.loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: nil), sourceID: sourceID)
        }
        #expect(try leftovers(work).isEmpty)
    }

    @Test func cancellationIsRethrownAndCleansUp() async throws {
        let work = try workDirectory()
        let loader = SuspendingLoader()
        let sut = SourceLoader(loader: loader, workDirectory: work)
        let urls = [URL(string: "http://g.example.com/1.xml")!, URL(string: "http://g.example.com/2.xml")!]
        let window = self.window
        let task = Task { try await sut.loadGuide(urls: urls, window: window) }
        await loader.waitUntilStarted()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await loader.callCount == 1)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func unwritableWorkFileIsStorageProblem() async throws {
        let work = try workDirectory()
        let loader = try WorkDirectoryRemovingLoader(work: work, body: Data(contentsOf: fixture("xmltv-basic", "xml")))
        let sut = SourceLoader(loader: loader, workDirectory: work)
        await #expect(throws: SourceProblem.storage) {
            try await sut.loadGuide(urls: [URL(string: "http://g.example.com/1.xml")!, URL(string: "http://g.example.com/2.xml")!], window: window)
        }
        #expect(loader.cancelCount == 1)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func guideLoadStreamsThroughBytes() async throws {
        let work = try workDirectory()
        let loader = try ProbeLoader(body: Data(contentsOf: fixture("xmltv-basic", "xml")), probing: work)
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadGuide(urls: [URL(string: "http://g.example.com/g.xml")!], window: window)
        #expect(load.guide.channels.map(\.id) == ["espn.us", "cnn.us"])
        #expect(try leftovers(work).isEmpty)
    }

    @Test func guideStreamIsWrittenByteIdenticalAcrossManyChunks() async throws {
        let work = try workDirectory()
        let programme = """
          <programme start="20261118190000 +0000" stop="20261118220000 +0000" channel="espn.us">
            <title lang="en">NBA: Lakers at Celtics</title>
            <desc lang="en">Lakers visit Boston. Tip-off at seven.</desc>
          </programme>

        """
        let count = 6_000
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<tv>\n  <channel id=\"espn.us\"><display-name>ESPN</display-name></channel>\n"
        for _ in 0..<count { xml += programme }
        xml += "</tv>\n"
        let body = Data(xml.utf8)
        #expect(body.count > 1_000_000)
        #expect(body.count / 7_000 > 150)
        let loader = FileStubLoader([("g.xml", .body(body, status: 200))])
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadGuide(urls: [URL(string: "http://g.example.com/g.xml")!], window: window)
        #expect(load.guide.programmes.count == count)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func midBodyFailureFallsThroughToNextGuideURL() async throws {
        let work = try workDirectory()
        let loader = try FileStubLoader([
            ("one.xml", .stream([Data("<tv>".utf8)], failure: URLError(.networkConnectionLost))),
            ("two.xml", .file(fixture("xmltv-basic", "xml"), status: 200)),
        ])
        let load = try await SourceLoader(loader: loader, workDirectory: work).loadGuide(
            urls: [URL(string: "http://g.example.com/one.xml")!, URL(string: "http://g.example.com/two.xml")!], window: window
        )
        #expect(load.guide.channels.map(\.id) == ["espn.us", "cnn.us"])
        #expect(try leftovers(work).isEmpty)
    }

    @Test func guideNon2xxCancelsStream() async throws {
        let work = try workDirectory()
        let loader = CancelRecordingLoader([("g.xml", [.init(chunks: [Data("x".utf8)], status: 404)])])
        let sut = SourceLoader(loader: loader, workDirectory: work)
        await #expect(throws: SourceProblem.guideUnavailable) {
            try await sut.loadGuide(urls: [URL(string: "http://g.example.com/g.xml")!], window: window)
        }
        #expect(loader.cancelCount == 1)
    }

    @Test func midBodyFailureCancelsStream() async throws {
        let work = try workDirectory()
        let loader = CancelRecordingLoader([("g.xml", [.init(chunks: [Data("<tv>".utf8)], failure: URLError(.networkConnectionLost))])])
        let sut = SourceLoader(loader: loader, workDirectory: work)
        await #expect(throws: SourceProblem.guideUnavailable) {
            try await sut.loadGuide(urls: [URL(string: "http://g.example.com/g.xml")!], window: window)
        }
        #expect(loader.cancelCount == 1)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func cancellationMidStreamCancelsStream() async throws {
        let work = try workDirectory()
        let (hung, hungSignal) = AsyncStream<Void>.makeStream()
        let loader = CancelRecordingLoader([("g.xml", [.init(
            chunks: [Data("<tv>".utf8)], hangs: true, onHang: { hungSignal.yield() }
        )])])
        let sut = SourceLoader(loader: loader, workDirectory: work)
        let window = self.window
        let task = Task { try await sut.loadGuide(urls: [URL(string: "http://g.example.com/g.xml")!], window: window) }
        // The second pull only starts after the first chunk was written.
        for await _ in hung { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(loader.cancelCount >= 1)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func m3uLoadNeverWritesAFile() async throws {
        let work = try workDirectory()
        let playlist = "#EXTM3U\n#EXTINF:-1 tvg-id=\"a\",ESPN\nhttp://tv.example.com/live/u/p/1.ts\n#EXTINF:-1,CNN\nhttp://tv.example.com/live/u/p/2.ts\n"
        let loader = ProbeLoader(body: Data(playlist.utf8), probing: work)
        let load = try await SourceLoader(loader: loader, workDirectory: work)
            .loadChannels(.m3u(url: URL(string: "http://x.example.com/playlist.m3u?token=S3cretTok")!, guideOverride: nil), sourceID: sourceID)
        #expect(load.channels.count == 2)
        let listings = await loader.listings
        #expect(listings.count > 2)
        #expect(listings.allSatisfy { $0.isEmpty })
        #expect(try leftovers(work).isEmpty)
    }

    @Test func initSweepsLeftoversFromWorkDirectory() throws {
        let work = try workDirectory()
        let stale = work.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        try Data("leftover".utf8).write(to: stale.appending(path: "download"))
        try Data("x".utf8).write(to: work.appending(path: "loose.file"))
        _ = SourceLoader(loader: FileStubLoader([]), workDirectory: work)
        #expect(try leftovers(work).isEmpty)
    }

    @Test func initCreatesNothingWhenWorkDirectoryIsMissing() {
        let work = FileManager.default.temporaryDirectory.appending(path: "absent-\(UUID().uuidString)")
        _ = SourceLoader(loader: FileStubLoader([]), workDirectory: work)
        #expect(!FileManager.default.fileExists(atPath: work.path(percentEncoded: false)))
    }

    // MARK: - Progress

    func m3uConfig() -> SourceConfiguration { .m3u(url: URL(string: "http://x.example.com/playlist.m3u")!, guideOverride: nil) }

    @Test(arguments: [SourceKind.m3u, SourceKind.xtream])
    func connectingIsFirstAndStartedAtIsShared(kind: SourceKind) async throws {
        let loader = try FileStubLoader([
            ("get_live_streams", .file(fixture("xtream-live-streams", "json"), status: 200)),
            ("get_live_categories", .file(fixture("xtream-live-categories", "json"), status: 200)),
            ("player_api.php", .file(fixture("xtream-auth-active", "json"), status: 200)),
            ("playlist.m3u", .file(fixture("m3u-basic", "m3u"), status: 200)),
        ])
        let recorder = ProgressRecorder()
        let configuration: SourceConfiguration = kind == .m3u ? m3uConfig() : .xtream(credentials, guideOverride: nil)
        _ = try await SourceLoader(loader: loader, workDirectory: workDirectory())
            .loadChannels(configuration, sourceID: sourceID, progress: recorder.callback)
        let updates = recorder.updates
        let first = try #require(updates.first)
        #expect(first.phase == .connecting && first.channels == 0 && first.bytesReceived == 0 && first.bytesExpected == nil)
        #expect(updates.allSatisfy { $0.startedAt == first.startedAt && $0.kind == kind })
        #expect(updates.dropFirst().allSatisfy { $0.phase == .downloading })
        #expect(updates.last?.channels == 3)
    }

    @Test func m3uRequestTimeoutIs300() async throws {
        let loader = try FileStubLoader([("playlist.m3u", .file(fixture("m3u-basic", "m3u"), status: 200))])
        _ = try await SourceLoader(loader: loader, workDirectory: workDirectory()).loadChannels(m3uConfig(), sourceID: sourceID)
        let requests = await loader.requests
        #expect(requests.first?.timeoutInterval == 300)
    }

    @Test func compressedResponseHasNoExpectedBytes() async throws {
        let body = Data("#EXTM3U\n#EXTINF:-1,ESPN\nhttp://tv.example.com/live/u/p/1.ts\n".utf8)
        let loader = FileStubLoader([("playlist.m3u", .bodyWithHeaders(body, status: 200, headers: ["Content-Length": "1000", "Content-Encoding": "gzip"]))])
        let recorder = ProgressRecorder()
        _ = try await SourceLoader(loader: loader, workDirectory: workDirectory())
            .loadChannels(m3uConfig(), sourceID: sourceID, progress: recorder.callback)
        #expect(recorder.updates.allSatisfy { $0.bytesExpected == nil })
    }

    @Test func identityResponseKeepsExpectedBytes() async throws {
        let body = Data("#EXTM3U\n#EXTINF:-1,ESPN\nhttp://tv.example.com/live/u/p/1.ts\n".utf8)
        let loader = FileStubLoader([("playlist.m3u", .bodyWithHeaders(body, status: 200, headers: ["Content-Length": "1000", "Content-Encoding": "identity"]))])
        let recorder = ProgressRecorder()
        _ = try await SourceLoader(loader: loader, workDirectory: workDirectory())
            .loadChannels(m3uConfig(), sourceID: sourceID, progress: recorder.callback)
        let downloading = recorder.updates.filter { $0.phase == .downloading }
        #expect(!downloading.isEmpty)
        #expect(downloading.allSatisfy { $0.bytesExpected == 1000 })
    }

    // MARK: - Stream cancellation on early exit

    @Test func m3uCancellationBetweenChunksCancelsStream() async throws {
        let line = "#EXTINF:-1,Channel\nhttp://tv.example.com/live/u/p/1.ts\n"
        let chunks = [Data("#EXTM3U\n".utf8)] + (0..<50).map { Data("#EXTINF:-1,C\($0)\nhttp://tv.example.com/live/u/p/\($0).ts\n".utf8) }
        _ = line
        let loader = CancelRecordingLoader([("playlist.m3u", [.init(chunks: chunks)])])
        let sut = SourceLoader(loader: loader, workDirectory: try workDirectory())
        let configuration = m3uConfig(), sourceID = self.sourceID
        let task = Task {
            try await sut.loadChannels(configuration, sourceID: sourceID) { update in
                // Runs on the loading task, between reads: cancel it once the first chunk was consumed.
                if update.phase == .downloading { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        // One cancel is the stream's own task-cancellation hook (fires when the cancelled task asks for the next
        // chunk); the second is the parser's cleanup after it throws.
        #expect(loader.cancelCount >= 2)
    }

    @Test func m3uNon2xxCancelsStream() async throws {
        let loader = CancelRecordingLoader([("playlist.m3u", [.init(chunks: [Data("oops".utf8)], status: 503)])])
        let sut = SourceLoader(loader: loader, workDirectory: try workDirectory())
        await #expect(throws: SourceProblem.unreachable) { try await sut.loadChannels(m3uConfig(), sourceID: sourceID) }
        #expect(loader.cancelCount >= 1)
    }

    @Test func m3uParseFailureCancelsStream() async throws {
        let loader = CancelRecordingLoader([("playlist.m3u", [.init(chunks: [Data("<html>no</html>".utf8)])])])
        let sut = SourceLoader(loader: loader, workDirectory: try workDirectory())
        await #expect(throws: SourceProblem.notAPlaylist) { try await sut.loadChannels(m3uConfig(), sourceID: sourceID) }
        #expect(loader.cancelCount >= 1)
    }
}
