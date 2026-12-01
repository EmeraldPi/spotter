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
        #expect(!SourceSyncProjection.isSafeServer(URL(string: "http://u:p@host:8080/"), username: nil))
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
        let one = Self.source(override: true)
        let two = Self.source(name: "Two", kind: .m3u, server: nil, username: nil)
        let gone = Self.source(name: "Gone")
        let later = SyncStamp(millis: 20, counter: 0, device: StampTests.devA)
        let doc = SourcesSyncDocument.seeded(from: [one, two, gone], stamp: Self.stamp)
            .recording(from: [one, two, gone], to: [one, two], stamp: later)
        #expect(doc.tombstones[gone.id] == later)  // a REAL tombstone is on the wire
        let data = try SyncCoding.encode(doc)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let tombs = try #require(root["tombstones"] as? [[String: Any]])
        #expect(tombs.count == 1)
        let tomb = try #require(tombs.first)
        #expect(tomb["id"] as? String == gone.id.rawValue.uuidString)
        let stamp = try #require(tomb["stamp"] as? [String: Any])
        #expect(stamp["millis"] as? Int == 20 && stamp["counter"] as? Int == 0)
        #expect(stamp["device"] as? String == StampTests.devA.rawValue.uuidString)
        // The deleted source's content is gone from the records; only the ordered list and the tombstone name it.
        let records = try #require(root["records"] as? [[String: Any]])
        #expect(!records.contains { $0["id"] as? String == gone.id.rawValue.uuidString })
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

    @Test func hostileInboundRecordIsDroppedOnDecodeNotRewritten() throws {
        let id = SourceID.new().rawValue.uuidString
        let clean = SourceID.new().rawValue.uuidString
        let st = #"{"millis":1,"counter":0,"device":"\#(StampTests.devA.rawValue.uuidString)"}"#
        func reg(_ v: String) -> String { #"{"value":\#(v),"stamp":\#(st)}"# }
        func record(_ id: String, name: String, server: String, user: String) -> String {
            """
            {"id":"\(id)","addedAt":"2023-11-14T22:13:20.000Z","name":\(reg(name)),"kind":\(reg(#""xtream""#)),
            "xtreamServer":\(reg(server)),"xtreamUsername":\(reg(user)),"hasGuideOverride":\(reg("false")),
            "isEnabled":\(reg("true"))}
            """
        }
        let json = """
        {"records":[\(record(id, name: #""http://u:p@h/?x=1""#, server: #""http://u:p@host:8080/get.php?password=x#f""#, user: #""a@b.com""#)),
        \(record(clean, name: #""Clean""#, server: #""https://ok.example:8080/base""#, user: #""alice""#))],
        "tombstones":[],"order":{"value":["\(id)","\(clean)"],"stamp":\(st)}}
        """
        let doc = try SyncCoding.decode(SourcesSyncDocument.self, from: Data(json.utf8))
        #expect(doc.sources.map(\.name) == ["Clean"])  // whole hostile record skipped, never rewritten
        #expect(doc.records.count == 1)
        let text = String(decoding: try SyncCoding.encode(doc), as: UTF8.self)
        for needle in ["u:p", "password", "a@b.com", "get.php"] { #expect(!text.contains(needle)) }
    }

    @Test func conflictDisplayServerIsHostOnly() {
        let hostile = URL(string: "http://u:p@host:8080/get.php?password=x")
        #expect(SyncConflict.displayServer(hostile) == "host")
        #expect(SyncConflict.displayServer(nil) == "None")
        #expect(SyncConflict.displayText("a@b.com") == SyncConflict.redacted)
        #expect(SyncConflict.displayText("https://h/?q=1") == SyncConflict.redacted)
        #expect(SyncConflict.displayText("Provider") == "Provider")
    }

    // MARK: credential-bearing paths

    static let hostilePaths = [
        "https://host/live/user/example-password/42.ts",  // reviewer's example
        "https://host/a/b/c",  // more than two segments
        "https://host/player_api.php",  // dot segment
        "https://host/v1.2/api",
        "https://host/Alice/next",  // equals the username, case-insensitively
        "https://host/x/alice",
        "https://host/ALICE",
        "https://host/ali%63e",  // percent-encoded username
        "https://host/token/example-password",  // two segments with the password-looking one
    ]

    @Test func rejectsCredentialBearingPaths() {
        for hostile in Self.hostilePaths {
            #expect(
                SourceSyncProjection.record(from: Self.source(server: hostile, username: "alice"), stamp: Self.stamp) == nil,
                "\(hostile)")
        }
        // Whole source unprojected, never stripped to a wrong endpoint.
        #expect(SourceSyncProjection.record(from: Self.source(server: "https://host/token/example-password", username: "alice"), stamp: Self.stamp) == nil)
        #expect(SourceSyncProjection.record(from: Self.source(server: "https://host/bob", username: "bob"), stamp: Self.stamp) == nil)
        for clean in ["https://host", "https://host/", "https://host:8080/base", "https://host/a/b", "http://h/xtream"] {
            #expect(
                SourceSyncProjection.record(from: Self.source(server: clean, username: "alice"), stamp: Self.stamp) != nil,
                "\(clean)")
        }
    }

    @Test func hostilePathsNeverAppearInEncodedDocumentFromWire() throws {
        let id = SourceID.new().rawValue.uuidString
        let st = #"{"millis":1,"counter":0,"device":"\#(StampTests.devA.rawValue.uuidString)"}"#
        func reg(_ v: String) -> String { #"{"value":\#(v),"stamp":\#(st)}"# }
        for hostile in Self.hostilePaths {
            let json = """
            {"records":[{"id":"\(id)","addedAt":"2023-11-14T22:13:20.000Z","name":\(reg(#""P""#)),
            "kind":\(reg(#""xtream""#)),"xtreamServer":\(reg("\"\(hostile)\"")),"xtreamUsername":\(reg(#""alice""#)),
            "hasGuideOverride":\(reg("false")),"isEnabled":\(reg("true"))}],
            "tombstones":[],"order":{"value":["\(id)"],"stamp":\(st)}}
            """
            let doc = try SyncCoding.decode(SourcesSyncDocument.self, from: Data(json.utf8))
            let text = String(decoding: try SyncCoding.encode(doc), as: UTF8.self)
            for needle in ["example-password", "42.ts", "player_api", "/a/b/c", "v1.2", "/next", "/x/", "ali%63e"] {
                #expect(!text.contains(needle), "\(hostile) leaked \(needle)")
            }
            #expect(doc.sources.isEmpty && doc.records.isEmpty)  // whole record dropped, never rewritten
        }
    }

    @Test func pathVersusUsernameGroupingConvergesInEveryMergeOrder() {
        // Reviewer's grouping case: `/bob` server vs `bob` username vs `dave` username. Merge must be a pure
        // join of validated records, so every grouping and order yields the identical document.
        let base = Self.source(server: "https://host/api", username: "carol")
        let seed = SourcesSyncDocument.seeded(from: [base], stamp: Self.stamp)
        func edit(_ change: (inout Source) -> Void, _ stamp: SyncStamp) -> SourcesSyncDocument {
            var edited = base
            change(&edited)
            return seed.recording(from: [base], to: [edited], stamp: stamp)
        }
        let x = edit({ $0.xtreamServer = URL(string: "https://host/bob") }, SyncStamp(millis: 30, counter: 0, device: StampTests.devA))
        let y = edit({ $0.xtreamUsername = "bob" }, SyncStamp(millis: 31, counter: 0, device: StampTests.devB))
        let z = edit({ $0.xtreamUsername = "dave" }, SyncStamp(millis: 32, counter: 0, device: StampTests.devA))
        let orders = [[x, y, z], [x, z, y], [y, x, z], [y, z, x], [z, x, y], [z, y, x]]
        let left = orders.map { $0[0].merged(with: $0[1]).merged(with: $0[2]) }
        let right = orders.map { $0[0].merged(with: $0[1].merged(with: $0[2])) }
        #expect(Set(left.map { try? SyncCoding.encode($0) }).count == 1)
        #expect(Set(right.map { try? SyncCoding.encode($0) }).count == 1)
        #expect(left[0] == right[0])
        let source = left[0].sources.first
        #expect(source?.xtreamServer?.absoluteString == "https://host/bob" && source?.xtreamUsername == "dave")
    }
}
