import Foundation
import Testing
import SpotterModels
import SpotterNetworking
@testable import IPTVKit

@Suite struct XtreamClientTests {
    let sourceID = SourceID.new()
    let credentials = XtreamCredentials(server: URL(string: "http://example.com:8080")!, username: "demo", password: "s3cret")

    func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")))
    }

    func authClient(_ body: Data, status: Int = 200) -> XtreamClient {
        XtreamClient(loader: StubLoader([("player_api.php", .ok(body, status: status))]))
    }

    @Test func authActiveParsesAccount() async throws {
        let account = try await authClient(fixture("xtream-auth-active")).authenticate(credentials)
        #expect(account.expiresAt == Date(timeIntervalSince1970: 4102444800))
        #expect(account.maxConnections == 2)
        #expect(account.activeConnections == 1)
        #expect(account.allowedFormats == ["m3u8", "ts"])
    }

    @Test func authRejected() async throws {
        let client = try authClient(fixture("xtream-auth-rejected"))
        await #expect(throws: SourceProblem.unauthorized) { try await client.authenticate(credentials) }
    }

    @Test func authExpired() async throws {
        let client = try authClient(fixture("xtream-auth-expired"))
        await #expect(throws: SourceProblem.accountExpired(Date(timeIntervalSince1970: 1577836800))) {
            try await client.authenticate(credentials)
        }
    }

    @Test func bannedIsDisabled() async {
        let client = authClient(Data(#"{"user_info":{"auth":1,"status":"Banned"}}"#.utf8))
        await #expect(throws: SourceProblem.accountDisabled) { try await client.authenticate(credentials) }
    }

    @Test(arguments: [#"null"#, #""""#, #""0""#, #"0"#, #"-5"#])
    func unlimitedAccountHasNoExpiry(exp: String) async throws {
        let body = Data(#"{"user_info":{"auth":"1","status":"Active","exp_date":\#(exp)}}"#.utf8)
        let account = try await authClient(body).authenticate(credentials)
        #expect(account.expiresAt == nil)
        #expect(account.allowedFormats.isEmpty)
    }

    @Test func connectionLimitTextBody() async {
        let client = authClient(Data("Maximum connections reached".utf8))
        await #expect(throws: SourceProblem.connectionLimit) { try await client.authenticate(credentials) }
    }

    @Test func unreachableOnHTTP500() async {
        let client = authClient(Data(), status: 500)
        await #expect(throws: SourceProblem.unreachable) { try await client.authenticate(credentials) }
    }

    @Test func unreachableOnTransportFailure() async {
        let client = XtreamClient(loader: StubLoader([("player_api.php", .failure)]))
        await #expect(throws: SourceProblem.unreachable) { try await client.authenticate(credentials) }
    }

    func channelClient(_ loader: StubLoader? = nil) throws -> XtreamClient {
        XtreamClient(loader: try loader ?? StubLoader([
            ("get_live_categories", .ok(fixture("xtream-live-categories"), status: 200)),
            ("get_live_streams", .ok(fixture("xtream-live-streams"), status: 200)),
        ]))
    }

    @Test func liveChannelsMapping() async throws {
        let account = XtreamAccount(allowedFormats: ["ts"])
        let channels = try await channelClient().liveChannels(credentials, sourceID: sourceID, account: account)
        #expect(channels.map(\.name) == ["US: ESPN HD", "ESPN2 FHD Backup", "CNN"])
        #expect(channels.map(\.group) == ["Sports", "Sports", "News"])
        #expect(channels.map(\.number) == [1, 2, 5])
        #expect(channels.map(\.tvgID) == ["ESPN.us", nil, nil])
        #expect(channels[0].logoURL == URL(string: "http://logo.example.com/espn.png"))
        #expect(channels[1].logoURL == nil)
        #expect(channels[0].id == ChannelID(sourceID: sourceID, key: "1001"))
        #expect(channels[0].normalizedName == "espn")
        #expect(channels[1].isBackup)
        #expect(channels[1].quality == .fhd)
        #expect(channels[0].streamURL.absoluteString == "http://example.com:8080/live/demo/s3cret/1001.ts")
    }

    @Test func m3u8WhenTSNotAllowed() async throws {
        let account = XtreamAccount(allowedFormats: ["m3u8"])
        let channels = try await channelClient().liveChannels(credentials, sourceID: sourceID, account: account)
        #expect(channels.allSatisfy { $0.streamURL.pathExtension == "m3u8" })
    }

    @Test func credentialsArePercentEncoded() async throws {
        let odd = XtreamCredentials(server: credentials.server, username: "a b?#@%", password: "p/w+&?#@%")
        let channels = try await channelClient().liveChannels(odd, sourceID: sourceID, account: XtreamAccount())
        let streamURL = channels[0].streamURL
        #expect(streamURL.absoluteString == "http://example.com:8080/live/a%20b%3F%23%40%25/p%2Fw%2B%26%3F%23%40%25/1001.ts")
        let parts = streamURL.absoluteString.split(separator: "/")
        #expect(parts[3].removingPercentEncoding == "a b?#@%")
        #expect(parts[4].removingPercentEncoding == "p/w+&?#@%")

        let guide = XtreamClient.guideURL(odd)
        #expect(guide.absoluteString == "http://example.com:8080/xmltv.php?username=a%20b%3F%23%40%25&password=p%2Fw%2B%26%3F%23%40%25")
        let items = URLComponents(url: guide, resolvingAgainstBaseURL: false)?.queryItems
        #expect(items?.first { $0.name == "username" }?.value == "a b?#@%")
        #expect(items?.first { $0.name == "password" }?.value == "p/w+&?#@%")
    }

    @Test func oversizedNumbersDoNotTrap() async throws {
        let body = Data(#"{"user_info":{"auth":1,"max_connections":1e300,"active_cons":"99999999999999999999999","exp_date":1e300}}"#.utf8)
        let account = try await authClient(body).authenticate(credentials)
        #expect(account.maxConnections == nil)
        #expect(account.activeConnections == nil)
        // Decision: an absurdly large expiry is treated as "no expiry".
        #expect(account.expiresAt == nil)

        let stringExpiry = Data(#"{"user_info":{"auth":1,"exp_date":"99999999999999999999999"}}"#.utf8)
        #expect(try await authClient(stringExpiry).authenticate(credentials).expiresAt == nil)
    }

    @Test func streamsWithOversizedIDsAreSkipped() async throws {
        let streams = Data(#"""
        [{"num":1e300,"name":"Huge","stream_id":"99999999999999999999999","category_id":"1"},
         {"num":2,"name":"Float","stream_id":1e300},
         {"num":3,"name":"Ok","stream_id":7}]
        """#.utf8)
        let client = XtreamClient(loader: StubLoader([
            ("get_live_categories", .ok(Data("[]".utf8), status: 200)),
            ("get_live_streams", .ok(streams, status: 200)),
        ]))
        let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        #expect(channels.map(\.name) == ["Ok"])
    }

    @Test(arguments: ["[]", "{}", "null", "42"])
    func validJSONOfWrongShapeIsUnreachable(body: String) async {
        let client = authClient(Data(body.utf8))
        await #expect(throws: SourceProblem.unreachable) { try await client.authenticate(credentials) }
    }

    @Test func streamsWrongShapeIsUnreachable() async {
        let client = XtreamClient(loader: StubLoader([
            ("get_live_categories", .ok(Data("[]".utf8), status: 200)),
            ("get_live_streams", .ok(Data("{}".utf8), status: 200)),
        ]))
        await #expect(throws: SourceProblem.unreachable) {
            try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        }
    }

    @Test func neverRequestsVOD() async throws {
        let loader = try StubLoader([
            ("get_live_streams", .ok(fixture("xtream-live-streams"), status: 200)),
            ("get_live_categories", .ok(fixture("xtream-live-categories"), status: 200)),
            ("player_api.php", .ok(fixture("xtream-auth-active"), status: 200)),
        ])
        let client = XtreamClient(loader: loader)
        let account = try await client.authenticate(credentials)
        _ = try await client.liveChannels(credentials, sourceID: sourceID, account: account)
        let urls = await loader.requested.map { $0.absoluteString.lowercased() }
        #expect(urls.count == 3)
        #expect(urls.allSatisfy { !$0.contains("vod") && !$0.contains("series") })
    }

    @Test func errorsDoNotLeakPassword() async {
        let client = XtreamClient(loader: StubLoader([("player_api.php", .failure)]))
        do { _ = try await client.authenticate(credentials) } catch {
            #expect(!"\(error)".contains("s3cret"))
            #expect(!"\(credentials)".contains("s3cret"))
        }
    }

    @Test func liveChannelsPropagatesCancellationDuringCategories() async throws {
        let loader = CategoriesSuspendingLoader()
        let client = XtreamClient(loader: loader)
        let credentials = self.credentials, sourceID = self.sourceID
        let task = Task { try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount()) }
        await loader.waitUntilStarted()
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        let requested = await loader.requested.map(\.absoluteString)
        #expect(!requested.contains { $0.contains("get_live_streams") })
    }

    // MARK: - Progress and retry

    func streamsFixtureObjectCount() throws -> Int {
        var counter = XtreamJSONCounter()
        counter.feed(try fixture("xtream-live-streams"))
        return counter.objects
    }

    func loaderWith(streams: StubLoader.Reply, categories: StubLoader.Reply? = nil) throws -> StubLoader {
        try StubLoader([
            ("get_live_categories", categories ?? .ok(fixture("xtream-live-categories"), status: 200)),
            ("get_live_streams", streams),
        ], chunkSize: 7)
    }

    static let throttled = Data(#"{"user_info":{}}"#.utf8) + Data(repeating: 0x20, count: 483 - 16)

    @Test func liveStreamsReportProgressFromStream() async throws {
        // Nothing here is filtered out, so the last update equals the number of JSON objects streamed.
        let entries = (1...12).map { #"{"num":\#($0),"name":"Channel \#($0)","stream_type":"live","stream_id":\#(1000 + $0),"category_id":"1"}"# }
        let body = Data("[\(entries.joined(separator: ",\n"))]".utf8)
        var counter = XtreamJSONCounter()
        counter.feed(body)
        let client = XtreamClient(loader: try loaderWith(streams: .ok(body, status: 200)), retryDelay: .zero, progressInterval: .zero)
        let recorder = ProgressRecorder()
        _ = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount(), progress: recorder.callback)
        let counts = recorder.updates.map(\.channels)
        #expect(counts.count > 12)  // 7-byte chunks: many updates
        #expect(zip(counts, counts.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(counts.last == counter.objects)
        #expect(counter.objects == 12)
        #expect(recorder.updates.allSatisfy { $0.kind == .xtream && $0.phase == .downloading })
    }

    @Test func throttledStreamsReplyIsRetriedOnce() async throws {
        let loader = try loaderWith(streams: .queue([.ok(Self.throttled, status: 200), .ok(fixture("xtream-live-streams"), status: 200)]))
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        #expect(channels.count == 3)
        let urls = await loader.requested.map(\.absoluteString)
        #expect(urls.filter { $0.contains("get_live_streams") }.count == 2)
    }

    @Test func secondBadReplyKeepsTodaysError() async throws {
        let loader = try loaderWith(streams: .queue([.ok(Self.throttled, status: 200), .ok(Data("Maximum connections reached".utf8), status: 200)]))
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        await #expect(throws: SourceProblem.connectionLimit) {
            try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        }
    }

    @Test func categoriesFailureAfterRetryStillLoadsStreamsWithoutGroups() async throws {
        let loader = try loaderWith(
            streams: .ok(fixture("xtream-live-streams"), status: 200),
            categories: .queue([.ok(Self.throttled, status: 200), .ok(Self.throttled, status: 200)])
        )
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        #expect(channels.count == 3)
        #expect(channels.allSatisfy { $0.group == nil })
        let urls = await loader.requested.map(\.absoluteString)
        #expect(urls.filter { $0.contains("get_live_categories") }.count == 2)
    }

    @Test func categoriesRetrySucceeds() async throws {
        let loader = try loaderWith(
            streams: .ok(fixture("xtream-live-streams"), status: 200),
            categories: .queue([.ok(Self.throttled, status: 200), .ok(fixture("xtream-live-categories"), status: 200)])
        )
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        #expect(channels.map(\.group) == ["Sports", "Sports", "News"])
    }

    @Test func retriedStreamsCountRestartsFromZero() async throws {
        let first = Data(#"[{"stream_id":1,"name":"A"},{"stream_id":2,"name":"B"},{"stream_id":3,"name":"C"}"#.utf8)  // truncated: not valid JSON
        let loader = try loaderWith(streams: .queue([.ok(first, status: 200), .ok(fixture("xtream-live-streams"), status: 200)]))
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        let recorder = ProgressRecorder()
        _ = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount(), progress: recorder.callback)
        let counts = recorder.updates.map(\.channels)
        #expect(counts.contains(3))
        let peak = counts.firstIndex(of: 3)!
        #expect(counts[(peak + 1)...].contains { $0 < 3 })
        #expect(counts.last == 3)  // fixture returns 3 channels after filtering
    }

    @Test func finalCountIsReturnedChannelsAfterFiltering() async throws {
        let client = XtreamClient(loader: try loaderWith(streams: .ok(fixture("xtream-live-streams"), status: 200)), retryDelay: .zero, progressInterval: .zero)
        let recorder = ProgressRecorder()
        let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount(), progress: recorder.callback)
        let counts = recorder.updates.map(\.channels)
        #expect(counts.last == channels.count)
        #expect(channels.count < counts.max()!)
        #expect(counts.last! <= counts.max()!)
    }

    @Test func authIsNeverRetried() async throws {
        let loader = StubLoader([("player_api.php", .queue([.ok(Self.throttled, status: 200), .ok(try fixture("xtream-auth-active"), status: 200)]))])
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        // The throttled body has no auth flag: unauthorized, and the second (good) reply is never fetched.
        await #expect(throws: SourceProblem.unauthorized) { try await client.authenticate(credentials) }
        #expect(await loader.requested.count == 1)
    }

    @Test func nonSuccessStatusIsNotRetried() async throws {
        let loader = try loaderWith(streams: .queue([.ok(Data(), status: 500), .ok(fixture("xtream-live-streams"), status: 200)]))
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        await #expect(throws: SourceProblem.unreachable) {
            try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        }
        let urls = await loader.requested.map(\.absoluteString)
        #expect(urls.filter { $0.contains("get_live_streams") }.count == 1)
    }

    @Test func cancellationDuringRetryDelayStops() async throws {
        let loader = try loaderWith(
            streams: .queue([.ok(Self.throttled, status: 200), .ok(fixture("xtream-live-streams"), status: 200)]),
            categories: .ok(Data("[]".utf8), status: 200)
        )
        let client = XtreamClient(loader: loader, retryDelay: .seconds(10))
        let credentials = self.credentials, sourceID = self.sourceID
        let task = Task { try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount()) }
        for _ in 0..<500 {
            if await loader.requested.contains(where: { $0.absoluteString.contains("get_live_streams") }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()
        let clock = ContinuousClock()
        let started = clock.now
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(clock.now - started < .seconds(2))
        let urls = await loader.requested.map(\.absoluteString)
        #expect(urls.filter { $0.contains("get_live_streams") }.count == 1)
    }

    @Test func xtreamRetryCancelsFirstStream() async throws {
        let good = try fixture("xtream-live-streams")
        let loader = CancelRecordingLoader([("get_live_streams", [.init(chunks: [Self.throttled]), .init(chunks: [good])])])
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        #expect(channels.count == 3)
        #expect(loader.cancelCount == 1)  // the abandoned first reply
    }

    @Test func xtreamSecondBadReplyCancelsBothStreams() async throws {
        let loader = CancelRecordingLoader([("get_live_streams", [.init(chunks: [Self.throttled]), .init(chunks: [Self.throttled])])])
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        await #expect(throws: SourceProblem.unreachable) {
            try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        }
        #expect(loader.cancelCount == 2)
    }

    @Test(arguments: [StubLoader.Reply.ok(Data(), status: 500), StubLoader.Reply.failure])
    func categoriesTransportOrStatusFailureIsNotRetried(first: StubLoader.Reply) async throws {
        let loader = try loaderWith(
            streams: .ok(fixture("xtream-live-streams"), status: 200),
            categories: .queue([first, .ok(fixture("xtream-live-categories"), status: 200)])
        )
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        let channels = try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount())
        #expect(channels.count == 3)
        #expect(channels.allSatisfy { $0.group == nil })
        let urls = await loader.requested.map(\.absoluteString)
        #expect(urls.filter { $0.contains("get_live_categories") }.count == 1)
    }

    @Test func downloadingStartsOnTheFirstBodyChunk() async throws {
        let loader = HeldBodyLoader()
        let client = XtreamClient(loader: loader, retryDelay: .zero, progressInterval: .zero)
        let recorder = ProgressRecorder()
        let fixtureData = try fixture("xtream-live-streams")
        let credentials = self.credentials, sourceID = self.sourceID
        let task = Task {
            try await client.liveChannels(credentials, sourceID: sourceID, account: XtreamAccount(), progress: recorder.callback)
        }
        while await loader.byteCalls == 0 { await Task.yield() }
        for _ in 0..<200 { await Task.yield() }
        #expect(recorder.updates.isEmpty)   // headers are in, no body yet: still "connecting"

        await loader.feed(fixtureData)
        await loader.finish()
        _ = try await task.value
        #expect(!recorder.updates.isEmpty)
        #expect(recorder.updates.allSatisfy { $0.phase == .downloading })
    }
}
