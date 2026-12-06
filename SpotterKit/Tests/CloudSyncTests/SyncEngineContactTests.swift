import Foundation
import SpotterModels
import Testing

@testable import CloudSync

/// The cloud-contact gate over the engine: cached content, signals, the settle wake, per-key authorization.
@MainActor
struct SyncEngineContactTests {
    typealias F = SyncFixtures

    private static let future = Data(#"{"schema":99,"writer":"00000000-0000-0000-0000-0000000000B2","body":{"unknown":true}}"#.utf8)

    /// A device whose cache already equals the server, with no notification owed (the field shape).
    private static func silent(
        _ cloud: InMemoryCloud, _ id: DeviceID, _ clock: ClockBox, local: SyncSnapshot = SyncSnapshot()
    ) -> SyncTestDevice {
        SyncTestDevice(cloud: cloud, id: id, clock: clock, local: local, kvs: CountingKVS(cloud.silentlyPrefilledDevice()))
    }

    // P5
    @Test func cachedContentOpensTheGateAndJoinsWithoutAnyNotification() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock,
            local: F.snapshot(favorites: [F.team("nba", "9")], sources: [F.source("Theirs")], appearance: .dark))
        await b.start()
        let a = Self.silent(
            cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("Mine")]))
        let theirsStamp = try #require(b.prefsDoc).appearance.stamp
        await a.start(awaitInitialSync: false)
        #expect(a.engine.cloudContact == .cachedContent)
        #expect(!a.engine.isAwaitingCloudContact)
        #expect(a.kvs.writes > 0)
        #expect(Set(a.local.sources.map(\.name)) == ["Mine", "Theirs"])
        #expect(a.local.preferences.appearance == .dark)  // B's value survives
        #expect(Set(a.local.preferences.favoriteTeams.map(\.key.teamID)) == ["1", "9"])  // unioned
        #expect(try #require(a.prefsDoc).appearance.stamp == theirsStamp)  // not replaced by a seed
        await SyncTestDevice.settle(cloud, [a, b])
        #expect(a.engine.documents == b.engine.documents)
    }

    // P6 (first half; the zero-stamp half lives with the seed path): an empty cache waits, the settle opens.
    @Test func anEmptyCacheWaitsThroughRefreshAndEditsUntilTheSettle() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start(awaitInitialSync: false)
        let epoch = a.engine.contactEpoch
        await a.engine.refresh(local: { a.local })
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes == 0)
        #expect(a.engine.isAwaitingCloudContact)
        #expect(a.engine.cloudContact == nil)
        let outcome = await a.engine.settleContact(epoch: epoch, local: { a.local })
        a.apply(outcome)
        #expect(a.engine.cloudContact == .settled)
        #expect(!a.engine.isAwaitingCloudContact)
        #expect(a.kvs.writes > 0)
        #expect(a.prefsDoc?.preferences.favoriteTeams.count == 2)
    }

    // P7
    @Test func aStaleEpochSettleIsInertAndTheGateStaysClosed() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start(awaitInitialSync: false)
        let epoch = a.engine.contactEpoch
        a.probe.state = .available(fingerprint: Data(repeating: 3, count: 32))  // a switch the next call detects
        await a.engine.refresh(local: { a.local })
        #expect(a.engine.contactEpoch > epoch)
        let outcome = await a.engine.settleContact(epoch: epoch, local: { a.local })
        #expect(outcome == nil)
        #expect(a.engine.isAwaitingCloudContact)
        #expect(a.kvs.writes == 0)
    }

    @Test func aSettleThatDetectsASwitchIsVoidAndTheGateStaysClosed() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start(awaitInitialSync: false)
        let epoch = a.engine.contactEpoch
        a.probe.state = .available(fingerprint: Data(repeating: 3, count: 32))
        let outcome = await a.engine.settleContact(epoch: epoch, local: { a.local })  // the switch is found HERE
        #expect(outcome == nil)
        #expect(a.engine.isAwaitingCloudContact)
        #expect(a.kvs.writes == 0)
    }

    @Test func aSettleWithoutAnAvailableAccountIsNotRecorded() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]), account: .unavailable)
        await a.start(awaitInitialSync: false)
        await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local })
        a.probe.state = .available(fingerprint: SyncTestDevice.fingerprint)
        await a.engine.refresh(local: { a.local })
        #expect(a.engine.isAwaitingCloudContact)  // the unavailable-time wake did not count
        #expect(a.kvs.writes == 0)
    }

    // P8
    @Test func seedingIsPerKeyAndASiblingWaitsForItsOwnDeliveryOrTheSettle() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let b = SyncTestDevice(
            cloud: cloud, id: F.devB, clock: clock, local: F.snapshot(favorites: [F.team("nba", "9")], sources: [F.source("Theirs")]))
        await b.start()
        let raw = cloud.device()
        raw.set(nil, forKey: SyncKeys.preferences)
        raw.set(nil, forKey: SyncKeys.overrides)
        let a = Self.silent(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("Mine")]))
        #expect(a.kvs.peek(SyncKeys.sources) != nil)
        #expect(a.kvs.peek(SyncKeys.preferences) == nil)
        await a.start(awaitInitialSync: false)
        #expect(a.engine.cloudContact == .cachedContent)
        #expect(Set(a.local.sources.map(\.name)) == ["Mine", "Theirs"])  // sources joined
        #expect(a.kvs.peek(SyncKeys.preferences) == nil)  // absent siblings are NOT written on the strength of another key
        #expect(a.kvs.peek(SyncKeys.overrides) == nil)
        // The preferences key's own delivery authorizes it; overrides still waits.
        await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.preferences]))
        #expect(a.prefsDoc != nil)
        #expect(a.kvs.peek(SyncKeys.overrides) == nil)
        // The settle fallback authorizes the rest.
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        #expect(a.overridesDoc != nil)
        #expect(a.engine.cloudContact == .cachedContent)  // latched: the reason does not flap
    }

    @Test func aSurvivingReplicaRepairsAnAbsentKeyOnRefreshWithoutANotification() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        await a.start()
        let raw = cloud.device()
        raw.set(nil, forKey: SyncKeys.preferences)
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()  // the notification is never processed
        #expect(a.kvs.peek(SyncKeys.preferences) == nil)
        await a.engine.refresh(local: { a.local })
        #expect(a.prefsDoc?.preferences.favoriteTeams.count == 1)  // stored documents run the merge path unchanged
    }

    // P9
    @Test func aNewerSchemaKeyIsNeverSeededOrWrittenEvenAfterTheSettle() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let raw = cloud.device()
        raw.set(Self.future, forKey: SyncKeys.preferences)
        let a = Self.silent(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        await a.start(awaitInitialSync: false)
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.peek(SyncKeys.preferences) == Self.future)
        #expect(a.engine.availability == .problem(.newerSchema))
        #expect(a.sourcesDoc?.sources.count == 1)  // the other keys still sync
    }

    // P10
    @Test func rawUnenvelopedBytesInEveryKeyCountAsContactAndAreReplacedBySeeds() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let raw = cloud.device()
        let device = DeviceID.new()
        let zero = SyncStamp(millis: 0, counter: 0, device: device)
        raw.set(try SyncCoding.encode(PreferencesSyncDocument.seeded(from: Preferences(), stamp: zero)), forKey: SyncKeys.preferences)
        raw.set(try SyncCoding.encode(SourcesSyncDocument.seeded(from: [], stamp: zero)), forKey: SyncKeys.sources)
        raw.set(try SyncCoding.encode(OverridesSyncDocument.seeded(from: MatchOverrides(), stamp: zero)), forKey: SyncKeys.overrides)
        let s = F.source("Mine")
        let a = Self.silent(
            cloud, F.devA, clock,
            local: F.snapshot(favorites: [F.team("nba", "1")], sources: [s], pins: [F.pin("espn", s.id, "x")], appearance: .dark))
        await a.start(awaitInitialSync: false)
        #expect(a.engine.cloudContact == .cachedContent)
        #expect(a.sourcesDoc?.sources.map(\.id) == [s.id])
        #expect(a.prefsDoc?.preferences.appearance == .dark)
        #expect(a.overridesDoc?.pins.live.count == 1)
    }

    // P13
    @Test func aSecondPassAfterTheSeedWritesNothing() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("S")]))
        await a.start(awaitInitialSync: false)
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        let before = SyncKeys.all.map { a.kvs.peek($0) }
        let writes = a.kvs.writes
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        await a.engine.refresh(local: { a.local })
        #expect(a.kvs.writes == writes)
        #expect(SyncKeys.all.map { a.kvs.peek($0) } == before)
    }

    // P14
    @Test func anAccountChangeIsContactPullOnlyAndAnEditLiftsTheHold() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let mine = F.source("AccountA")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [mine]))
        await a.start()
        cloud.switchAccount()
        a.probe.state = .available(fingerprint: Data(repeating: 5, count: 32))
        let other = SyncTestDevice(cloud: cloud, id: F.devC, clock: clock, local: F.snapshot(sources: [F.source("AccountB")]))
        await other.start()
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        let writes = a.kvs.writes
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: SyncKeys.all))
        #expect(!a.engine.isAwaitingCloudContact)
        #expect(a.engine.isPushHeld)
        #expect(a.kvs.writes == writes)  // pull-only
        #expect(a.engine.conflicts.isEmpty)
        #expect(a.local.sources.map(\.name).contains("AccountB"))  // the B-side pull is correct
        #expect(await a.store.load().state.accountFingerprint == Data(repeating: 5, count: 32))
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(!a.engine.isPushHeld)
        #expect(a.kvs.writes > writes)
    }

    // P15
    @Test func anUnavailableAccountMakesNoKeyValueCallAtAll() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]), account: .unavailable)
        await a.start()
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        await a.engine.refresh(local: { a.local })
        await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local })
        await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: []))
        #expect(a.kvs.calls == 0)
    }
}
