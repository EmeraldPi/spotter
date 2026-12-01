import Foundation
import Testing

@testable import CloudSync

struct EnvelopeTests {
    struct Body: Codable, Equatable, Sendable { var name: String; var when: Date }

    @Test func keysArePinned() {
        #expect(SyncKeys.preferences == "spotter.v1.preferences")
        #expect(SyncKeys.sources == "spotter.v1.sources")
        #expect(SyncKeys.overrides == "spotter.v1.overrides")
        #expect(SyncKeys.all == [SyncKeys.preferences, SyncKeys.sources, SyncKeys.overrides])
        #expect(SyncKeys.all.allSatisfy { $0.utf16.count <= 128 })
    }

    @Test func budgetValues() {
        #expect(SyncBudget.perKeyBytes == 256 * 1024)
        #expect(SyncBudget.totalBytes == 900 * 1024)
        #expect(SyncBudget.tombstoneRetention == 90 * 24 * 3600)
        #expect(SyncBudget.fits(perKey: [10, 20]))
        #expect(!SyncBudget.fits(perKey: [SyncBudget.perKeyBytes + 1]))
        #expect(!SyncBudget.fits(perKey: [SyncBudget.perKeyBytes, SyncBudget.perKeyBytes, SyncBudget.perKeyBytes, SyncBudget.perKeyBytes]))
    }

    @Test func canonicalEncodingIsStableWithMillisecondDates() throws {
        let env = SyncEnvelope(
            schema: SyncSchema.current, writer: StampTests.devA,
            body: Body(name: "n", when: Date(timeIntervalSince1970: 1_700_000_000.123)))
        let d1 = try SyncCoding.encode(env)
        #expect(
            String(decoding: d1, as: UTF8.self)
                == "{\"body\":{\"name\":\"n\",\"when\":\"2023-11-14T22:13:20.123Z\"},\"schema\":1,\"writer\":\"00000000-0000-0000-0000-00000000000A\"}")
        let back = try SyncCoding.decode(SyncEnvelope<Body>.self, from: d1)
        #expect(try SyncCoding.encode(back) == d1)
    }

    @Test func readClassifiesSchemas() throws {
        let env = SyncEnvelope(schema: 1, writer: StampTests.devA, body: Body(name: "n", when: .init(timeIntervalSince1970: 0)))
        let data = try SyncCoding.encode(env)
        guard case .readable(let e) = SyncEnvelope<Body>.read(data) else { Issue.record("not readable"); return }
        #expect(e.body.name == "n")

        // Newer schema with a body this build cannot decode: read-only, not malformed.
        let future = Data("{\"body\":{\"zzz\":[1,2]},\"schema\":2,\"writer\":\"00000000-0000-0000-0000-00000000000A\"}".utf8)
        #expect(SyncEnvelope<Body>.read(future) == .newerSchema(2))

        #expect(SyncEnvelope<Body>.read(Data("garbage".utf8)) == .malformed)
        let bad = Data("{\"body\":{\"x\":1},\"schema\":1,\"writer\":\"00000000-0000-0000-0000-00000000000A\"}".utf8)
        #expect(SyncEnvelope<Body>.read(bad) == .malformed)
    }
}
