import Foundation
import Testing
import SpotterModels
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
        let odd = XtreamCredentials(server: credentials.server, username: "a b", password: "p/w+&")
        let channels = try await channelClient().liveChannels(odd, sourceID: sourceID, account: XtreamAccount())
        #expect(channels[0].streamURL.absoluteString == "http://example.com:8080/live/a%20b/p%2Fw%2B%26/1001.ts")
        #expect(XtreamClient.guideURL(odd).absoluteString == "http://example.com:8080/xmltv.php?username=a%20b&password=p%2Fw%2B%26")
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
}
