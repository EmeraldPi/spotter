import Foundation
import Testing

@testable import CloudSync
@testable import SpotterModels

struct SourceSyncProjectionTests {
    static let stamp = SyncStamp(millis: 10, counter: 0, device: StampTests.devA)
    static let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    static func source(
        name: String = "Provider", kind: SourceKind = .xtream, server: String? = "https://host.example:8080/base",
        username: String? = "alice", override: Bool = false, enabled: Bool = true, id: SourceID = .new()
    ) -> Source {
        Source(
            id: id, name: name, kind: kind, xtreamServer: server.flatMap(URL.init(string:)), xtreamUsername: username,
            hasGuideOverride: override, isEnabled: enabled, addedAt: epoch)
    }

    // MARK: hostile fixtures (each pinned)

    @Test func rejectsUserinfoURL() {
        // Source strips userinfo itself; the projection must still refuse a raw userinfo URL.
        #expect(!SourceSyncProjection.isSafeServer(URL(string: "http://u:p@host:8080/")))
        #expect(SourceSyncProjection.record(from: Self.source(server: "http://u:p@host:8080/get.php?password=x"), stamp: Self.stamp) == nil)
    }

    @Test func rejectsPasswordAndQueryURLs() {
        for hostile in [
            "http://host:8080/get.php?username=u&password=p", "http://host/?token=abc", "http://host/path#frag",
            "http://host/player_api.php?password=secret", "ftp://host/", "http:///nohost",
        ] {
            #expect(SourceSyncProjection.record(from: Self.source(server: hostile), stamp: Self.stamp) == nil, "\(hostile)")
        }
    }

    @Test func rejectsEmailUsernames() {
        #expect(SourceSyncProjection.record(from: Self.source(username: "person@example.com"), stamp: Self.stamp) == nil)
    }

    @Test func rejectsURLShapedIdentifiers() {
        #expect(SourceSyncProjection.record(from: Self.source(name: "http://user:pw@host/get.php?password=x"), stamp: Self.stamp) == nil)
        #expect(SourceSyncProjection.record(from: Self.source(username: "https://host/?u=1"), stamp: Self.stamp) == nil)
    }

    @Test func acceptsCleanSourceAndKeepsHostPortAndBasePath() throws {
        let record = try #require(SourceSyncProjection.record(from: Self.source(override: true), stamp: Self.stamp))
        #expect(record.source.xtreamServer?.absoluteString == "https://host.example:8080/base")
        #expect(record.source.xtreamUsername == "alice")
        #expect(record.source.hasGuideOverride)
    }

    @Test func m3uSourceWithNoServerProjects() {
        #expect(SourceSyncProjection.record(from: Self.source(kind: .m3u, server: nil, username: nil), stamp: Self.stamp) != nil)
    }

    // MARK: wire bytes

    static func keys(in json: Any) -> Set<String> {
        if let dict = json as? [String: Any] { return Set(dict.keys).union(dict.values.flatMap { keys(in: $0) }) }
        if let array = json as? [Any] { return Set(array.flatMap { keys(in: $0) }) }
        return []
    }

    @Test func encodedDocumentContainsOnlyAllowlistedAndStructuralKeys() throws {
        let doc = SourcesSyncDocument.seeded(
            from: [Self.source(override: true), Self.source(name: "Two", kind: .m3u, server: nil, username: nil)],
            stamp: Self.stamp
        ).recording(from: [Self.source()], to: [], stamp: Self.stamp)
        let data = try SyncCoding.encode(doc)
        let found = Self.keys(in: try JSONSerialization.jsonObject(with: data))
        let structural: Set<String> = ["records", "tombstones", "order", "value", "stamp", "millis", "counter", "device"]
        #expect(found.subtracting(SourceSyncProjection.allowedKeys).subtracting(structural).isEmpty)
        #expect(SourceSyncProjection.allowedKeys.isSubset(of: found))
        for forbidden in ["status", "password", "secret", "problem", "lastRefresh", "guideURL", "url"] {
            #expect(!found.contains(forbidden))
        }
    }

    @Test func hostileValuesNeverAppearInEncodedBytes() throws {
        let hostile = [
            Self.source(name: "ok1", server: "http://u:p@host:8080/get.php?password=x", username: "bob"),
            Self.source(name: "ok2", username: "leak@example.com"),
            Self.source(name: "https://evil/?tvg-id=secret"),
            Self.source(name: "ok4", server: "http://host/?token=zzz"),
        ]
        let doc = SourcesSyncDocument.seeded(from: hostile, stamp: Self.stamp)
        #expect(doc.records.isEmpty)
        let text = String(decoding: try SyncCoding.encode(doc), as: UTF8.self)
        for needle in ["u:p", "password", "leak@", "example.com", "evil", "token", "zzz", "secret"] {
            #expect(!text.contains(needle), "\(needle)")
        }
    }

    @Test func hostileInboundWireIsSanitizedOnDecode() throws {
        let id = SourceID.new().rawValue.uuidString
        let st = #"{"millis":1,"counter":0,"device":"\#(StampTests.devA.rawValue.uuidString)"}"#
        func reg(_ v: String) -> String { #"{"value":\#(v),"stamp":\#(st)}"# }
        let json = """
        {"records":[{"id":"\(id)","addedAt":"2023-11-14T22:13:20.000Z",
        "name":\(reg(#""http://u:p@h/?x=1""#)),"kind":\(reg(#""xtream""#)),
        "xtreamServer":\(reg(#""http://u:p@host:8080/get.php?password=x#f""#)),
        "xtreamUsername":\(reg(#""a@b.com""#)),"hasGuideOverride":\(reg("false")),"isEnabled":\(reg("true"))}],
        "tombstones":[],"order":{"value":["\(id)"],"stamp":\(st)}}
        """
        let doc = try SyncCoding.decode(SourcesSyncDocument.self, from: Data(json.utf8))
        let source = try #require(doc.sources.first)
        #expect(source.xtreamServer?.absoluteString == "http://host:8080/get.php")
        #expect(source.xtreamUsername == nil)
        #expect(!source.name.contains("://"))
        let text = String(decoding: try SyncCoding.encode(doc), as: UTF8.self)
        #expect(!text.contains("u:p") && !text.contains("password") && !text.contains("a@b.com"))
    }

    @Test func conflictDisplayServerIsHostOnly() {
        let hostile = URL(string: "http://u:p@host:8080/get.php?password=x")
        #expect(SyncConflict.displayServer(hostile) == "host")
        #expect(SyncConflict.displayServer(nil) == "None")
        #expect(SyncConflict.displayText("a@b.com") == SyncConflict.redacted)
        #expect(SyncConflict.displayText("https://h/?q=1") == SyncConflict.redacted)
        #expect(SyncConflict.displayText("Provider") == "Provider")
    }
}
