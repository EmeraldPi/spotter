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
        a.set(Data("one".utf8), forKey: SyncKeys.preferences)
        a.set(Data("two".utf8), forKey: SyncKeys.sources)
        #expect(b.data(forKey: SyncKeys.preferences) == nil)
        cloud.deliverPending()
        #expect(b.data(forKey: SyncKeys.preferences) == Data("one".utf8))
        #expect(b.data(forKey: SyncKeys.sources) == Data("two".utf8))
        let changes = Self.drain(b)
        #expect(changes == [KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.preferences, SyncKeys.sources])])
    }

    @Test func theWritingDeviceNeverSeesAnEchoOfItsOwnWrite() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        _ = cloud.device()
        a.set(Data("one".utf8), forKey: SyncKeys.preferences)
        #expect(a.data(forKey: SyncKeys.preferences) == Data("one".utf8))  // read-your-writes
        cloud.deliverPending()
        cloud.deliverPending()
        #expect(Self.drain(a).isEmpty)
    }

    @Test func nothingIsDeliveredBeforeDeliverPending() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("x".utf8), forKey: SyncKeys.preferences)
        #expect(Self.drain(b).isEmpty)
    }

    @Test func removalPropagatesAsAChangeNotSilently() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("x".utf8), forKey: SyncKeys.preferences)
        cloud.deliverPending()
        _ = Self.drain(b)
        a.set(nil, forKey: SyncKeys.preferences)
        cloud.deliverPending()
        #expect(b.data(forKey: SyncKeys.preferences) == nil)
        #expect(Self.drain(b) == [KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.preferences])])
    }

    @Test func aDeviceThatJoinsLaterGetsAnInitialSyncOfEveryKey() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        a.set(Data("1".utf8), forKey: SyncKeys.preferences)
        a.set(Data("2".utf8), forKey: SyncKeys.overrides)
        let late = cloud.device()
        #expect(late.data(forKey: SyncKeys.overrides) == nil)
        cloud.deliverPending()
        #expect(late.data(forKey: SyncKeys.overrides) == Data("2".utf8))
        #expect(Self.drain(late) == [KeyValueSyncChange(reason: .initialSync, keys: [SyncKeys.overrides, SyncKeys.preferences])])
        #expect(Self.drain(a).isEmpty)
    }

    @Test func aSilentlyPrefilledDeviceHoldsTheServerBytesEmitsNothingAndStillReceivesLaterChanges() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        a.set(Data("1".utf8), forKey: SyncKeys.preferences)
        a.set(Data("2".utf8), forKey: SyncKeys.overrides)
        let silent = cloud.silentlyPrefilledDevice()
        #expect(silent.data(forKey: SyncKeys.preferences) == Data("1".utf8))
        #expect(silent.data(forKey: SyncKeys.overrides) == Data("2".utf8))
        cloud.deliverPending()
        #expect(Self.drain(silent).isEmpty)  // no initial sync is owed
        a.set(Data("3".utf8), forKey: SyncKeys.preferences)
        cloud.deliverPending()
        #expect(silent.data(forKey: SyncKeys.preferences) == Data("3".utf8))
        #expect(Self.drain(silent) == [KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.preferences])])
    }

    @Test func lastWriterWinsPerKeyOnTheServer() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        let c = cloud.device()
        a.set(Data("fromA".utf8), forKey: SyncKeys.preferences)
        b.set(Data("fromB".utf8), forKey: SyncKeys.preferences)
        cloud.deliverPending()
        #expect(c.data(forKey: SyncKeys.preferences) == Data("fromB".utf8))
        #expect(a.data(forKey: SyncKeys.preferences) == Data("fromB".utf8))  // A is told B's value won
        #expect(b.data(forKey: SyncKeys.preferences) == Data("fromB".utf8))
    }

    @Test func switchAccountEmptiesEveryStoreAndReportsAccountChange() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("x".utf8), forKey: SyncKeys.preferences)
        cloud.deliverPending()
        _ = Self.drain(b)
        cloud.switchAccount()
        #expect(a.data(forKey: SyncKeys.preferences) == nil)
        #expect(b.data(forKey: SyncKeys.preferences) == nil)
        cloud.deliverPending()
        #expect(Self.drain(a) == [KeyValueSyncChange(reason: .accountChange, keys: [SyncKeys.preferences])])
        #expect(Self.drain(b) == [KeyValueSyncChange(reason: .accountChange, keys: [SyncKeys.preferences])])
    }

    @Test func quotaRejectsWritesAndReportsAViolationToTheWriterOnly() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("kept".utf8), forKey: SyncKeys.preferences)
        cloud.deliverPending()
        _ = Self.drain(a)
        _ = Self.drain(b)
        cloud.quotaExceeded = true
        a.set(Data("rejected".utf8), forKey: SyncKeys.preferences)
        #expect(a.data(forKey: SyncKeys.preferences) == Data("kept".utf8))  // bytes untouched
        cloud.deliverPending()
        #expect(b.data(forKey: SyncKeys.preferences) == Data("kept".utf8))
        #expect(Self.drain(a) == [KeyValueSyncChange(reason: .quotaViolation, keys: [SyncKeys.preferences])])
        #expect(Self.drain(b).isEmpty)
    }

    @Test func removalIsStillAllowedWhileOverQuota() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        a.set(Data("x".utf8), forKey: SyncKeys.preferences)
        cloud.quotaExceeded = true
        a.set(nil, forKey: SyncKeys.preferences)
        #expect(a.data(forKey: SyncKeys.preferences) == nil)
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
        a.set(Data("x".utf8), forKey: SyncKeys.preferences)
        cloud.deliverPending()
        var iterator = b.changes.makeAsyncIterator()
        let first = await iterator.next()
        #expect(first == KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.preferences]))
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

    @Test func inMemoryProbeReportsWhatItWasGiven() async {
        let probe = await InMemoryAccountProbe(.unavailable)
        #expect(await probe.current() == .unavailable)
        await MainActor.run { probe.state = .available(fingerprint: Data([1])) }
        #expect(await probe.current() == .available(fingerprint: Data([1])))
    }

    @Test func quotaFailuresDoNotSurviveAnAccountSwitch() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        cloud.quotaExceeded = true
        a.set(Data("rejected".utf8), forKey: SyncKeys.preferences)
        cloud.switchAccount()
        #expect(Self.drain(a).isEmpty && Self.drain(b).isEmpty)  // nothing arrives before deliverPending()
        cloud.deliverPending()
        #expect(Self.drain(a) == [KeyValueSyncChange(reason: .accountChange, keys: [])])
        #expect(Self.drain(b) == [KeyValueSyncChange(reason: .accountChange, keys: [])])  // no quotaViolation
        cloud.quotaExceeded = false
        a.set(Data("fresh".utf8), forKey: SyncKeys.preferences)
        cloud.deliverPending()
        #expect(b.data(forKey: SyncKeys.preferences) == Data("fresh".utf8))
        #expect(Self.drain(b) == [KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.preferences])])
        #expect(Self.drain(a).isEmpty)
    }

    @Test func readingADisallowedKeyIsRecorded() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        #expect(a.data(forKey: "source.password") == nil)
        #expect(a.rejectedKeys == ["source.password"])
    }

    @Test func keysOutsideTheAllowlistAreIgnoredAndReported() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device()
        a.set(Data("secret".utf8), forKey: "source.password")
        cloud.deliverPending()
        #expect(a.data(forKey: "source.password") == nil)
        #expect(b.data(forKey: "source.password") == nil)
        #expect(Self.drain(b).isEmpty)
        #expect(a.rejectedKeys == ["source.password"])
        #expect(b.rejectedKeys == ["source.password"])  // reads are recorded too
        a.set(Data("ok".utf8), forKey: SyncKeys.overrides)
        #expect(a.data(forKey: SyncKeys.overrides) == Data("ok".utf8))
    }

    @Test func changeFilteringKeepsOnlyAllowlistedKeys() {
        let mixed = KeyValueSyncChange(reason: .serverChange, keys: ["evil", SyncKeys.sources])
        #expect(mixed.allowlisted() == KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.sources]))
        #expect(KeyValueSyncChange(reason: .serverChange, keys: ["evil"]).allowlisted() == nil)
        #expect(KeyValueSyncChange(reason: .accountChange, keys: ["evil"]).allowlisted()
                == KeyValueSyncChange(reason: .accountChange, keys: []))
        #expect(SyncKeys.all.allSatisfy(SyncKeys.isAllowed))
        #expect(!SyncKeys.isAllowed("spotter.v1.other"))
        // Quota notifications are store-wide: they survive with no keys and with foreign keys.
        #expect(KeyValueSyncChange(reason: .quotaViolation, keys: []).allowlisted()
                == KeyValueSyncChange(reason: .quotaViolation, keys: []))
        #expect(KeyValueSyncChange(reason: .quotaViolation, keys: ["evil"]).allowlisted()
                == KeyValueSyncChange(reason: .quotaViolation, keys: ["evil"]))
        #expect(KeyValueSyncChange(reasonCode: 2, keys: [])?.allowlisted()?.reason == .quotaViolation)
    }

    @Test func aKeylessInitialSyncIsAReadinessSignalAndPassesTheAllowlist() {
        let keyless = KeyValueSyncChange(reason: .initialSync, keys: [])
        #expect(keyless.allowlisted() == keyless)
        #expect(KeyValueSyncChange(reasonCode: 1, keys: [])?.allowlisted() == keyless)
        // Foreign keys are still stripped from an initial sync, but the event itself survives.
        #expect(KeyValueSyncChange(reason: .initialSync, keys: ["evil"]).allowlisted() == keyless)
        #expect(KeyValueSyncChange(reason: .initialSync, keys: ["evil", SyncKeys.sources]).allowlisted()
                == KeyValueSyncChange(reason: .initialSync, keys: [SyncKeys.sources]))
        // A keyless server change is still data-less noise and is dropped.
        #expect(KeyValueSyncChange(reason: .serverChange, keys: []).allowlisted() == nil)
    }

    @Test func anEmptyAccountStillDeliversAKeylessInitialSyncOnce() {
        let cloud = InMemoryCloud()
        let a = cloud.device(startsWithInitialSync: true)
        cloud.deliverPending()
        #expect(Self.drain(a) == [KeyValueSyncChange(reason: .initialSync, keys: [])])
        cloud.deliverPending()
        #expect(Self.drain(a).isEmpty)
    }

    @Test func anEmptyAccountInitialSyncStillCarriesLaterWritesAsOneEvent() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        let b = cloud.device(startsWithInitialSync: true)
        a.set(Data("x".utf8), forKey: SyncKeys.sources)
        cloud.deliverPending()
        #expect(Self.drain(b) == [KeyValueSyncChange(reason: .initialSync, keys: [SyncKeys.sources])])
        #expect(b.data(forKey: SyncKeys.sources) == Data("x".utf8))
    }

    @Test func aDeviceOnAnEmptyCloudGetsNoInitialSyncUnlessAsked() {
        let cloud = InMemoryCloud()
        let a = cloud.device()
        cloud.deliverPending()
        #expect(Self.drain(a).isEmpty)
    }
}
