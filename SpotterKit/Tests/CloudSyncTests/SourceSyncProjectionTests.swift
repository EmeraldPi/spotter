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

    static func encoded(_ record: SourceSyncRecord) throws -> String {
        String(decoding: try SyncCoding.encode(record), as: UTF8.self)
    }

    @Test func serverIsProjectedAsOriginOnlyNeverUnprojectable() throws {
        // Userinfo is already stripped by the Source model; assert it, then check the origin-only wire form.
        let withUserinfo = Self.source(server: "http://u:p@host:8080/get.php?password=x")
        #expect(withUserinfo.xtreamServer?.user == nil && withUserinfo.xtreamServer?.password == nil)
        let cases: [(String, String?)] = [
            ("http://u:p@host:8080/get.php?password=x", "http://host:8080"),
            ("http://host:8080/get.php?username=u&password=p", "http://host:8080"),
            ("http://host/?token=abc", "http://host"),
            ("http://host/path#frag", "http://host"),
            ("https://host/token/example-password", "https://host"),
            ("https://host/users/AbC123xYz", "https://host"),
            ("https://host/live/user/example-password/42.ts", "https://host"),
            ("https://host/bob", "https://host"),
            ("https://Host.Example:9443/a/b/c", "https://Host.Example:9443"),
            ("ftp://host/", nil), ("http:///nohost", nil),
        ]
        for (input, expected) in cases {
            let record = SourceSyncProjection.record(from: Self.source(server: input, username: "alice"), stamp: Self.stamp)
            #expect(record.xtreamServer.value?.absoluteString == expected, "\(input)")
            let text = try Self.encoded(record)
            for needle in ["password", "token", "example-password", "AbC123xYz", "get.php", "42.ts", "u:p", "frag", "/live", "/users", "/bob", "/a/b"] {
                #expect(!text.contains(needle), "\(input) leaked \(needle)")
            }
        }
    }

    @Test func subpathProviderKeepsFullURLLocallyAndOriginOnTheWire() throws {
        let local = Self.source(server: "https://host.example:8080/base/sub")
        let doc = SourcesSyncDocument.seeded(from: [local], stamp: Self.stamp)
        #expect(local.xtreamServer?.absoluteString == "https://host.example:8080/base/sub")  // local value untouched
        #expect(doc.sources.first?.xtreamServer?.absoluteString == "https://host.example:8080")
        // Editing only the path restamps nothing: the wire form did not change.
        var edited = local
        edited.xtreamServer = URL(string: "https://host.example:8080/other")
        let later = SyncStamp(millis: 50, counter: 0, device: StampTests.devA)
        #expect(doc.recording(from: [local], to: [edited], stamp: later) == doc)
    }

    @Test func emailUsernameRecordPersistsWithoutUsername() throws {
        let record = SourceSyncProjection.record(from: Self.source(username: "person@example.com"), stamp: Self.stamp)
        #expect(record.xtreamUsername.value == nil)
        #expect(!(try Self.encoded(record)).contains("person@"))
    }

    @Test func urlShapedIdentifiers() throws {
        // A URL-shaped NAME is field-scoped: the name becomes empty, the rest of the record is intact.
        let named = Self.source(name: "http://user:pw@host/get.php?password=x", override: true, enabled: false)
        let record = SourceSyncProjection.record(from: named, stamp: Self.stamp)
        #expect(record.name.value == "")
        #expect(record.id == named.id && record.addedAt == named.addedAt && record.kind.value == .xtream)
        #expect(record.xtreamServer.value?.absoluteString == "https://host.example:8080")
        #expect(record.xtreamUsername.value == "alice")
        #expect(record.hasGuideOverride.value && !record.isEnabled.value)
        #expect(!(try Self.encoded(record)).contains("pw@"))
        let user = SourceSyncProjection.record(from: Self.source(username: "https://host/?u=1"), stamp: Self.stamp)
        #expect(user.xtreamUsername.value == nil)
    }

    // MARK: type-level validation (no public path builds an unvalidated record)

    static let hostileServers = [
        "http://u:p@host:8080", "http://host:8080/get.php?password=x", "http://host/?token=abc", "http://host#frag",
        "https://host/live/user/example-password/42.ts", "https://host/", "ftp://host", "http:///nohost", "file:///etc",
    ]

    static func reg<V>(_ value: V) -> LWWRegister<V> { LWWRegister(value: value, stamp: stamp) }

    @Test func publicInitWithHostileServerThrows() {
        for hostile in Self.hostileServers {
            #expect(throws: (any Error).self, "\(hostile)") {
                try SourceSyncRecord(
                    id: .new(), addedAt: Self.epoch, name: Self.reg("P"), kind: Self.reg(.xtream),
                    xtreamServer: Self.reg(URL(string: hostile)), xtreamUsername: Self.reg("alice"),
                    hasGuideOverride: Self.reg(false), isEnabled: Self.reg(true))
            }
        }
    }

    @Test func publicInitSanitizesNameAndUsernameFieldScoped() throws {
        let record = try SourceSyncRecord(
            id: .new(), addedAt: Self.epoch, name: Self.reg("https://evil/?x=1"), kind: Self.reg(.xtream),
            xtreamServer: Self.reg(URL(string: "https://ok.example:8080")), xtreamUsername: Self.reg("leak@example.com"),
            hasGuideOverride: Self.reg(true), isEnabled: Self.reg(true))
        #expect(record.name.value == "" && record.xtreamUsername.value == nil)
        #expect(record.name.stamp == Self.stamp && record.xtreamUsername.stamp == Self.stamp)
        #expect(record.xtreamServer.value?.absoluteString == "https://ok.example:8080" && record.hasGuideOverride.value)
    }

    static func recordJSON(id: String = SourceID.new().rawValue.uuidString, name: String = #""P""#, server: String, user: String = #""alice""#) -> String {
        let st = #"{"millis":1,"counter":0,"device":"\#(StampTests.devA.rawValue.uuidString)"}"#
        func reg(_ v: String) -> String { #"{"value":\#(v),"stamp":\#(st)}"# }
        return """
        {"id":"\(id)","addedAt":"2023-11-14T22:13:20.000Z","name":\(reg(name)),"kind":\(reg(#""xtream""#)),
        "xtreamServer":\(reg(server)),"xtreamUsername":\(reg(user)),"hasGuideOverride":\(reg("false")),
        "isEnabled":\(reg("true"))}
        """
    }

    @Test func standaloneRecordDecodeWithHostileServerThrows() {
        for hostile in Self.hostileServers {
            let json = Self.recordJSON(server: "\"\(hostile)\"")
            #expect(throws: (any Error).self, "\(hostile)") {
                try SyncCoding.decode(SourceSyncRecord.self, from: Data(json.utf8))
            }
        }
    }

    @Test func standaloneRecordDecodeSanitizesNameAndUsername() throws {
        let json = Self.recordJSON(name: #""http://u:p@h/?x=1""#, server: #""https://ok.example""#, user: #""a@b.com""#)
        let record = try SyncCoding.decode(SourceSyncRecord.self, from: Data(json.utf8))
        #expect(record.name.value == "" && record.xtreamUsername.value == nil)
        #expect(record.xtreamServer.value?.absoluteString == "https://ok.example")
        let text = try Self.encoded(record)
        for needle in ["u:p", "a@b.com", "http://h"] { #expect(!text.contains(needle)) }
    }

    @Test func inboundUrlShapedNameKeepsTheRecordWithAnEmptyName() throws {
        let id = SourceID.new()
        let json = """
        {"records":[\(Self.recordJSON(id: id.rawValue.uuidString, name: #""https://evil/?tvg=1""#, server: #""https://ok.example""#))],
        "tombstones":[],"order":{"value":["\(id.rawValue.uuidString)"],"stamp":{"millis":1,"counter":0,"device":"\(StampTests.devA.rawValue.uuidString)"}}}
        """
        let doc = try SyncCoding.decode(SourcesSyncDocument.self, from: Data(json.utf8))
        #expect(doc.sources.map(\.id) == [id])
        #expect(doc.sources.first?.name == "" && doc.sources.first?.xtreamUsername == "alice")
    }

    @Test func acceptsCleanSourceAndKeepsOriginOnly() throws {
        let record = SourceSyncProjection.record(from: Self.source(override: true), stamp: Self.stamp)
        #expect(record.source.xtreamServer?.absoluteString == "https://host.example:8080")
        #expect(record.source.xtreamUsername == "alice")
        #expect(record.source.hasGuideOverride)
    }

    @Test func m3uSourceWithNoServerProjects() {
        let record = SourceSyncProjection.record(from: Self.source(kind: .m3u, server: nil, username: nil), stamp: Self.stamp)
        #expect(record.kind.value == .m3u && record.xtreamServer.value == nil && record.xtreamUsername.value == nil)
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
        #expect(doc.records.count == 4)  // nothing is unprojectable; the URL-shaped name is emptied
        #expect(doc.records[hostile[2].id]?.name.value == "")
        let text = String(decoding: try SyncCoding.encode(doc), as: UTF8.self)
        for needle in ["u:p", "password", "leak@", "example.com", "evil", "token", "zzz", "secret", "get.php"] {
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
        \(record(clean, name: #""Clean""#, server: #""https://ok.example:8080""#, user: #""alice""#))],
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

    @Test func groupingConvergesOnCleanRecordsWithoutMergeTimeValidation() throws {
        // Origin-only servers and usernames are the only wire shapes, so merge is a pure join in every grouping.
        let base = Self.source(server: "https://host", username: "carol")
        let seed = SourcesSyncDocument.seeded(from: [base], stamp: Self.stamp)
        func edit(_ change: (inout Source) -> Void, _ stamp: SyncStamp) -> SourcesSyncDocument {
            var edited = base
            change(&edited)
            return seed.recording(from: [base], to: [edited], stamp: stamp)
        }
        let x = edit({ $0.xtreamServer = URL(string: "https://other:9/bob") }, SyncStamp(millis: 30, counter: 0, device: StampTests.devA))
        let y = edit({ $0.xtreamUsername = "bob" }, SyncStamp(millis: 31, counter: 0, device: StampTests.devB))
        let z = edit({ $0.xtreamUsername = "dave" }, SyncStamp(millis: 32, counter: 0, device: StampTests.devA))
        // Inputs that went over the wire (decode) are the same clean values: decode never reshapes a valid record.
        for input in [x, y, z] {
            #expect(try SyncCoding.decode(SourcesSyncDocument.self, from: try SyncCoding.encode(input)) == input)
        }
        let orders = [[x, y, z], [x, z, y], [y, x, z], [y, z, x], [z, x, y], [z, y, x]]
        let left = try orders.map { try SyncCoding.encode($0[0].merged(with: $0[1]).merged(with: $0[2])) }
        let right = try orders.map { try SyncCoding.encode($0[0].merged(with: $0[1].merged(with: $0[2]))) }
        #expect(Set(left).count == 1 && Set(right).count == 1 && left[0] == right[0])
        let source = x.merged(with: y).merged(with: z).sources.first
        #expect(source?.xtreamServer?.absoluteString == "https://other:9" && source?.xtreamUsername == "dave")
    }

    @Test func validDocumentRoundTripsByteIdentical() throws {
        let a = Self.source(name: "A", server: "https://h.example:8080/sub", username: "u", override: true)
        let b = Self.source(name: "B", kind: .m3u, server: nil, username: nil, enabled: false)
        let gone = Self.source(name: "Gone")
        let doc = SourcesSyncDocument.seeded(from: [a, b, gone], stamp: Self.stamp)
            .recording(from: [a, b, gone], to: [b, a], stamp: SyncStamp(millis: 20, counter: 1, device: StampTests.devB))
        let data = try SyncCoding.encode(doc)
        let back = try SyncCoding.decode(SourcesSyncDocument.self, from: data)
        #expect(back == doc)
        #expect(back.records.count == 2 && back.tombstones.count == 1)
        #expect(try SyncCoding.encode(back) == data)
    }
}
