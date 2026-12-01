import Foundation
import Testing

@testable import CloudSync

@MainActor
struct KeyValueFakeTests {
    /// Reads whatever is queued without waiting: the fake only yields on `deliverPending`.
    private static func drain(_ store: InMemoryKeyValueSyncStore) -> [KeyValueSyncChange] {
        store.takeDeliveredChanges()
    }

    @Test func writeOnAReachesBOnlyAfterDeliverPending() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("one".utf8), forKey: "k1")
        a.set(Data("two".utf8), forKey: "k2")
        #expect(b.data(forKey: "k1") == nil)
        cloud.deliverPending()
        #expect(b.data(forKey: "k1") == Data("one".utf8))
        #expect(b.data(forKey: "k2") == Data("two".utf8))
        let changes = Self.drain(b)
        #expect(changes == [KeyValueSyncChange(reason: .serverChange, keys: ["k1", "k2"])])
    }

    @Test func theWritingDeviceNeverSeesAnEchoOfItsOwnWrite() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        _ = cloud.device()
        a.set(Data("one".utf8), forKey: "k1")
        #expect(a.data(forKey: "k1") == Data("one".utf8))  // read-your-writes
        cloud.deliverPending()
        cloud.deliverPending()
        #expect(Self.drain(a).isEmpty)
    }

    @Test func nothingIsDeliveredBeforeDeliverPending() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("x".utf8), forKey: "k")
        #expect(Self.drain(b).isEmpty)
    }

    @Test func removalPropagatesAsAChangeNotSilently() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("x".utf8), forKey: "k")
        cloud.deliverPending()
        _ = Self.drain(b)
        a.set(nil, forKey: "k")
        cloud.deliverPending()
        #expect(b.data(forKey: "k") == nil)
        #expect(Self.drain(b) == [KeyValueSyncChange(reason: .serverChange, keys: ["k"])])
    }

    @Test func aDeviceThatJoinsLaterGetsAnInitialSyncOfEveryKey() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        a.set(Data("1".utf8), forKey: "b")
        a.set(Data("2".utf8), forKey: "a")
        let late = cloud.device()
        #expect(late.data(forKey: "a") == nil)
        cloud.deliverPending()
        #expect(late.data(forKey: "a") == Data("2".utf8))
        #expect(Self.drain(late) == [KeyValueSyncChange(reason: .initialSync, keys: ["a", "b"])])
        #expect(Self.drain(a).isEmpty)
    }

    @Test func lastWriterWinsPerKeyOnTheServer() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        let c = cloud.device()
        a.set(Data("fromA".utf8), forKey: "k")
        b.set(Data("fromB".utf8), forKey: "k")
        cloud.deliverPending()
        #expect(c.data(forKey: "k") == Data("fromB".utf8))
        #expect(a.data(forKey: "k") == Data("fromB".utf8))  // A is told B's value won
        #expect(b.data(forKey: "k") == Data("fromB".utf8))
    }

    @Test func switchAccountEmptiesEveryStoreAndReportsAccountChange() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("x".utf8), forKey: "k")
        cloud.deliverPending()
        _ = Self.drain(b)
        cloud.switchAccount()
        #expect(a.data(forKey: "k") == nil)
        #expect(b.data(forKey: "k") == nil)
        cloud.deliverPending()
        #expect(Self.drain(a) == [KeyValueSyncChange(reason: .accountChange, keys: ["k"])])
        #expect(Self.drain(b) == [KeyValueSyncChange(reason: .accountChange, keys: ["k"])])
    }

    @Test func quotaRejectsWritesAndReportsAViolationToTheWriterOnly() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("kept".utf8), forKey: "k")
        cloud.deliverPending()
        _ = Self.drain(a)
        _ = Self.drain(b)
        cloud.quotaExceeded = true
        a.set(Data("rejected".utf8), forKey: "k")
        #expect(a.data(forKey: "k") == Data("kept".utf8))  // bytes untouched
        cloud.deliverPending()
        #expect(b.data(forKey: "k") == Data("kept".utf8))
        #expect(Self.drain(a) == [KeyValueSyncChange(reason: .quotaViolation, keys: ["k"])])
        #expect(Self.drain(b).isEmpty)
    }

    @Test func removalIsStillAllowedWhileOverQuota() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        a.set(Data("x".utf8), forKey: "k")
        cloud.quotaExceeded = true
        a.set(nil, forKey: "k")
        #expect(a.data(forKey: "k") == nil)
    }

    @Test func synchronizeIsCountedAndSucceeds() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        #expect(a.synchronize())
        #expect(a.synchronizeCount == 1)
    }

    @Test func changesStreamYieldsDeliveredChanges() async {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("x".utf8), forKey: "k")
        cloud.deliverPending()
        var iterator = b.changes.makeAsyncIterator()
        let first = await iterator.next()
        #expect(first == KeyValueSyncChange(reason: .serverChange, keys: ["k"]))
    }

    @Test func reasonCodesMapZeroToThree() {
        #expect(KeyValueSyncChange(reasonCode: 0, keys: ["a"])?.reason == .serverChange)
        #expect(KeyValueSyncChange(reasonCode: 1, keys: ["a"])?.reason == .initialSync)
        #expect(KeyValueSyncChange(reasonCode: 2, keys: ["a"])?.reason == .quotaViolation)
        #expect(KeyValueSyncChange(reasonCode: 3, keys: ["a"])?.reason == .accountChange)
        #expect(KeyValueSyncChange(reasonCode: 4, keys: ["a"]) == nil)
        #expect(KeyValueSyncChange(reasonCode: -1, keys: ["a"]) == nil)
    }

    @Test func accountFingerprintIsASha256OfTheArchivedToken() {
        let digest = CloudAccountState.identityDigest(ofArchivedToken: Data("token".utf8))
        #expect(digest.count == 32)
        #expect(digest == CloudAccountState.identityDigest(ofArchivedToken: Data("token".utf8)))
        #expect(digest != CloudAccountState.identityDigest(ofArchivedToken: Data("other".utf8)))
    }

    @Test func inMemoryProbeReportsWhatItWasGiven() {
        let probe = InMemoryAccountProbe(.unavailable)
        #expect(probe.current() == .unavailable)
        probe.state = .available(fingerprint: Data([1]))
        #expect(probe.current() == .available(fingerprint: Data([1])))
    }
}
