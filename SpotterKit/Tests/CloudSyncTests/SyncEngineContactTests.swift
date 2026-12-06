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
        #expect(a.engine.contactEpoch > epoch)
        // The replacement epoch's fingerprint and hold are on disk even though the settle was void.
        let disk = await a.store.load().state
        #expect(disk.accountFingerprint == Data(repeating: 3, count: 32))
        #expect(disk.bases["engine.pushHold"] != nil)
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

    @Test func aSettleTheCallerVetoesRecordsNothing() async {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start(awaitInitialSync: false)
        let epoch = a.engine.contactEpoch
        // Vetoed on entry (a cancelled or superseded wake that finally got the engine).
        #expect(await a.engine.settleContact(epoch: epoch, local: { a.local }, isCurrent: { false }) == nil)
        // Vetoed after the account check (cancelled while suspended): still nothing is recorded as settled.
        var asks = 0
        let outcome = await a.engine.settleContact(epoch: epoch, local: { a.local }, isCurrent: {
            asks += 1
            return asks < 2
        })
        #expect(outcome == nil)
        #expect(asks == 2)
        #expect(!a.engine.hasSettledContact)
        #expect(a.engine.isAwaitingCloudContact)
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

    // P16: the wake stays useful through a partial cache
    @Test func aPartialCacheKeepsTheWakeNeededUntilEveryVirginKeyIsAuthorized() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let raw = cloud.device()
        let seeded = SourcesSyncDocument.seeded(from: [], stamp: SyncStamp(millis: 0, counter: 0, device: F.devB))
        raw.set(try SyncCoding.encode(SyncEnvelope(writer: F.devB, body: seeded)), forKey: SyncKeys.sources)
        let a = Self.silent(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        #expect(!a.engine.needsContactWake)  // not started
        await a.start(awaitInitialSync: false)
        #expect(a.engine.cloudContact == .cachedContent)
        #expect(a.engine.hasDeferredKeys)  // preferences and overrides have nothing of their own yet
        #expect(a.engine.needsContactWake)
        #expect(a.kvs.peek(SyncKeys.preferences) == nil && a.kvs.peek(SyncKeys.overrides) == nil)
        // One sibling's own delivery is not enough for the other.
        await a.deliver(KeyValueSyncChange(reason: .serverChange, keys: [SyncKeys.preferences]))
        #expect(a.kvs.peek(SyncKeys.preferences) != nil)
        #expect(a.engine.needsContactWake)
        #expect(a.kvs.peek(SyncKeys.overrides) == nil)
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        #expect(a.kvs.peek(SyncKeys.overrides) != nil)
        #expect(!a.engine.needsContactWake)
        #expect(a.engine.hasSettledContact)
        #expect(a.engine.cloudContact == .cachedContent)

        // A full cache never needs one; neither does a full download.
        let b = SyncTestDevice(cloud: cloud, id: F.devC, clock: clock, local: F.snapshot())
        await b.start()
        #expect(!b.engine.needsContactWake)
    }

    // P16b: eligibility is what a completed pass PROCESSED, not byte presence
    @Test func aSiblingThatFillsTheCacheSilentlyIsStillReadAndJoinedByTheWake() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let raw = cloud.device()
        let writer = F.devB
        raw.set(
            try SyncCoding.encode(SyncEnvelope(
                writer: writer, body: SourcesSyncDocument.seeded(from: [], stamp: SyncStamp(millis: 0, counter: 0, device: writer)))),
            forKey: SyncKeys.sources)
        raw.set(
            try SyncCoding.encode(SyncEnvelope(
                writer: writer, body: OverridesSyncDocument.seeded(from: MatchOverrides(), stamp: SyncStamp(millis: 0, counter: 0, device: writer)))),
            forKey: SyncKeys.overrides)
        let a = Self.silent(cloud, F.devA, clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start(awaitInitialSync: false)
        #expect(a.engine.needsContactWake)  // preferences is the LAST missing sibling
        // The preferences key appears on the server and reaches the cache with NO signal at all.
        let theirs = PreferencesSyncDocument.seeded(
            from: Preferences(favoriteTeams: [F.team("nba", "9")], appearance: .light),
            stamp: SyncStamp(millis: 5, counter: 0, device: writer))
        raw.set(try SyncCoding.encode(SyncEnvelope(writer: writer, body: theirs)), forKey: SyncKeys.preferences)
        cloud.silentlyRefill(a.kvs.inner)
        #expect(a.kvs.peek(SyncKeys.preferences) != nil)  // bytes are present...
        #expect(a.engine.hasDeferredKeys)  // ...but no pass has processed them
        #expect(a.engine.needsContactWake)
        // The wake still runs: it joins the silent sibling (never overwrites it) and seeds what is truly absent.
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        #expect(Set(try #require(a.prefsDoc).preferences.favoriteTeams.map(\.key.teamID)) == ["1", "9"])
        #expect(try #require(a.prefsDoc).preferences.appearance == .light)
        #expect(!a.engine.needsContactWake)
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

    // P6 (second half): the settle seeds ZERO-stamped documents, written by this device.
    @Test func theSettleSeedsZeroStampedDocumentsWrittenByThisDevice() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S")
        let a = SyncTestDevice(
            cloud: cloud, id: F.devA, clock: clock,
            local: F.snapshot(favorites: [F.team("nba", "1")], sources: [s], pins: [F.pin("espn", s.id, "x")], appearance: .dark),
            presaveDevice: true)
        await a.start(awaitInitialSync: false)
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        var stamps: [SyncStamp] = []
        stamps += SyncStampScan.stamps(in: try #require(a.prefsDoc))
        stamps += SyncStampScan.stamps(in: try #require(a.sourcesDoc))
        stamps += SyncStampScan.stamps(in: try #require(a.overridesDoc))
        #expect(!stamps.isEmpty)
        #expect(stamps.allSatisfy { $0.millis == 0 && $0.counter == 0 && $0.device == F.devA })
        for key in SyncKeys.all {
            let data = try #require(a.kvs.peek(key))
            switch key {
            case SyncKeys.sources:
                guard case .readable(let e) = SyncEnvelope<SourcesSyncDocument>.read(data) else { Issue.record("unreadable"); continue }
                #expect(e.writer == F.devA)
            case SyncKeys.preferences:
                guard case .readable(let e) = SyncEnvelope<PreferencesSyncDocument>.read(data) else { Issue.record("unreadable"); continue }
                #expect(e.writer == F.devA)
            default:
                guard case .readable(let e) = SyncEnvelope<OverridesSyncDocument>.read(data) else { Issue.record("unreadable"); continue }
                #expect(e.writer == F.devA)
            }
        }
    }

    // P11
    @Test func aPreJoinDeletionSurvivesTheSeedAtARealStampAndBeatsAStaleDevice() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let s = F.source("S"), keep = F.source("Keep")
        let pin = F.pin("espn", s.id, "x")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [s, keep], pins: [pin]))
        let c = SyncTestDevice(cloud: cloud, id: F.devC, clock: clock, local: F.snapshot(sources: [s, keep], pins: [pin]))
        await a.start(awaitInitialSync: false)
        await c.start(awaitInitialSync: false)
        clock.advance(5)
        await a.edit {
            $0.sources.removeAll { $0.id == s.id }
            $0.deletedSources = [s.id]
        }
        #expect(a.kvs.writes == 0)  // waiting
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }))
        let sources = try #require(a.sourcesDoc)
        let tombstone = try #require(sources.tombstones[s.id])
        #expect(tombstone.millis > 0)  // a REAL stamp over the zero seed
        #expect(sources.records[keep.id]?.latestStamp.millis == 0)
        #expect(try #require(a.overridesDoc).pins.tombstones.allSatisfy { $0.stamp.millis > 0 })
        #expect(a.local.sources.map(\.id) == [keep.id])
        // The stale device zero-seeds its own copy blindly; the union heals to deleted.
        c.apply(await c.engine.settleContact(epoch: c.engine.contactEpoch, local: { c.local }))
        await SyncTestDevice.settle(cloud, [a, c])
        #expect(a.local.sources.map(\.id) == [keep.id])
        #expect(c.local.sources.map(\.id) == [keep.id])
        #expect(c.local.overrides.pins.isEmpty)
        #expect(a.engine.documents == c.engine.documents)
    }

    // P12 (sets and sources; the scalar rule is pinned with P4)
    @Test func twoVirginDevicesThatBothSettleConvergeToIdenticalDocuments() async throws {
        for aFirst in [true, false] {
            let cloud = InMemoryCloud(), clock = ClockBox()
            let a = SyncTestDevice(
                cloud: cloud, id: F.devA, clock: clock,
                local: F.snapshot(favorites: [F.team("nba", "1")], sources: [F.source("FromA")]))
            let c = SyncTestDevice(
                cloud: cloud, id: F.devC, clock: clock,
                local: F.snapshot(favorites: [F.team("nba", "3")], sources: [F.source("FromC")]))
            await a.start(awaitInitialSync: false)
            await c.start(awaitInitialSync: false)
            let order = aFirst ? [a, c] : [c, a]
            for d in order { d.apply(await d.engine.settleContact(epoch: d.engine.contactEpoch, local: { d.local })) }
            await SyncTestDevice.settle(cloud, [a, c])
            #expect(a.engine.documents == c.engine.documents, "aFirst=\(aFirst)")
            #expect(Set(a.local.sources.map(\.name)) == ["FromA", "FromC"], "aFirst=\(aFirst)")
            #expect(Set(c.local.sources.map(\.name)) == ["FromA", "FromC"], "aFirst=\(aFirst)")
            #expect(Set(a.local.preferences.favoriteTeams.map(\.key.teamID)) == ["1", "3"], "aFirst=\(aFirst)")
            #expect(a.local == c.local, "aFirst=\(aFirst)")
            for key in SyncKeys.all { #expect(a.kvs.peek(key) == c.kvs.peek(key)) }
        }
    }

    @Test func twoVirginDevicesKeepEachOthersNonDefaultScalarsInBothArrivalOrders() async throws {
        for aFirst in [true, false] {
            let cloud = InMemoryCloud(), clock = ClockBox()
            var prefsA = Preferences(appearance: .dark)
            prefsA.refreshIntervals = SourceRefreshIntervals(channelsHours: 12)
            var prefsC = Preferences()
            prefsC.refreshIntervals = SourceRefreshIntervals(guideHours: 2)
            let a = SyncTestDevice(
                cloud: cloud, id: F.devA, clock: clock, local: SyncSnapshot(preferences: prefsA), presaveDevice: true)
            let c = SyncTestDevice(
                cloud: cloud, id: F.devC, clock: clock, local: SyncSnapshot(preferences: prefsC), presaveDevice: true)
            await a.start(awaitInitialSync: false)
            await c.start(awaitInitialSync: false)
            for d in (aFirst ? [a, c] : [c, a]) {
                d.apply(await d.engine.settleContact(epoch: d.engine.contactEpoch, local: { d.local }))
            }
            await SyncTestDevice.settle(cloud, [a, c])
            #expect(a.engine.documents == c.engine.documents, "aFirst=\(aFirst)")
            for d in [a, c] {
                #expect(d.local.preferences.appearance == .dark, "aFirst=\(aFirst)")
                #expect(d.local.preferences.refreshIntervals.channelsHours == 12, "aFirst=\(aFirst)")
                #expect(d.local.preferences.refreshIntervals.guideHours == 2, "aFirst=\(aFirst)")
            }
        }
    }

    // P4
    @Test func joiningAZeroStampDefaultSeedAdoptsLocalNonDefaultScalarsAtTheJoinStamp() {
        let zero = SyncStamp(millis: 0, counter: 0, device: F.devB)
        let join = SyncStamp(millis: 50, counter: 0, device: F.devA)
        var local = Preferences(appearance: .dark)
        local.refreshIntervals = SourceRefreshIntervals(channelsHours: 12, guideHours: 2)
        let seed = PreferencesSyncDocument.seeded(from: Preferences(), stamp: zero)
        let joined = seed.joining(local, stamp: join)
        #expect(joined.preferences.appearance == .dark)
        #expect(joined.preferences.refreshIntervals.channelsHours == 12)
        #expect(joined.preferences.refreshIntervals.guideHours == 2)
        #expect(joined.appearance.stamp == join && joined.channelsHours.stamp == join && joined.guideHours.stamp == join)
        // A zero-stamp NON-default seed keeps the cloud value.
        var cloudPrefs = Preferences(appearance: .light)
        cloudPrefs.refreshIntervals = SourceRefreshIntervals(channelsHours: 6, guideHours: 3)
        let keep = PreferencesSyncDocument.seeded(from: cloudPrefs, stamp: zero).joining(local, stamp: join)
        #expect(keep.preferences.appearance == .light)
        #expect(keep.preferences.refreshIntervals == cloudPrefs.refreshIntervals)
        // A REAL-stamped default stays established.
        let real = PreferencesSyncDocument.seeded(from: Preferences(), stamp: SyncStamp(millis: 5, counter: 0, device: F.devB))
            .joining(local, stamp: join)
        #expect(real.preferences.appearance == .system)
        #expect(real.preferences.refreshIntervals == SourceRefreshIntervals())
        // A local default never overrides.
        let nothing = PreferencesSyncDocument.seeded(from: cloudPrefs, stamp: zero).joining(Preferences(), stamp: join)
        #expect(nothing.preferences.appearance == .light)
    }

    @Test func seedVersusSeedMergeKeepsTheNonDefaultInBothDirectionsAndIsCommutative() {
        let zeroA = SyncStamp(millis: 0, counter: 0, device: F.devA)
        let zeroB = SyncStamp(millis: 0, counter: 0, device: F.devB)
        var dark = Preferences(appearance: .dark)
        dark.refreshIntervals = SourceRefreshIntervals(channelsHours: 12)
        let seedDark = PreferencesSyncDocument.seeded(from: dark, stamp: zeroA)
        let seedDefault = PreferencesSyncDocument.seeded(from: Preferences(), stamp: zeroB)
        for (x, y) in [(seedDark, seedDefault), (seedDefault, seedDark)] {
            let merged = x.merged(with: y)
            #expect(merged.preferences.appearance == .dark)
            #expect(merged.preferences.refreshIntervals.channelsHours == 12)
            #expect(merged == y.merged(with: x))
        }
        // Two different non-defaults: deterministic, order-independent.
        let seedLight = PreferencesSyncDocument.seeded(from: Preferences(appearance: .light), stamp: zeroB)
        #expect(seedDark.merged(with: seedLight) == seedLight.merged(with: seedDark))
        // A real stamp still beats any seed.
        let real = PreferencesSyncDocument.seeded(
            from: Preferences(), stamp: SyncStamp(millis: 9, counter: 0, device: F.devB))
        #expect(seedDark.merged(with: real).preferences.appearance == .system)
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

    // P14: the old account's merge base is never reused. SAME source ID, divergent A and B names, and an A-side
    // edit that was never pushed, so A's base differs from A's stored document: supplying A's base to the merge
    // would see both sides change the name relative to it and raise a conflict row.
    @Test func anAccountChangeIsContactPullOnlyAndNeverReusesTheOldAccountsBase() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let shared = F.source("orig")
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [shared]))
        await a.start()
        let oldBase = await a.store.load().state.bases[SyncKeys.sources]
        #expect(oldBase != nil)
        clock.advance(5)
        cloud.quotaExceeded = true  // A's rename never reaches account A's cloud: stored document ahead of the base
        await a.edit { $0.sources[0].name = "A-edit" }
        cloud.quotaExceeded = false
        #expect(await a.store.load().state.bases[SyncKeys.sources] == oldBase)

        cloud.switchAccount()  // account B: the same source exists there under a newer, different name
        let newFingerprint = Data(repeating: 5, count: 32)
        a.probe.state = .available(fingerprint: newFingerprint)
        var theirs = shared
        theirs.name = "B-initial"
        let other = SyncTestDevice(cloud: cloud, id: F.devC, clock: clock, local: F.snapshot(sources: [theirs]))
        await other.start()
        clock.advance(20)
        await other.edit { $0.sources[0].name = "B-final" }
        cloud.deliverPending()
        _ = a.kvs.inner.takeDeliveredChanges()
        let writes = a.kvs.writes
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: SyncKeys.all))

        #expect(a.local.sources.first?.name == "B-final")  // the B-side value, not A's
        #expect(a.engine.conflicts.isEmpty)  // no inherited conflict row
        #expect(a.lastOutcome.newConflicts.isEmpty)
        #expect(!a.engine.isAwaitingCloudContact)  // the account change is contact
        #expect(a.engine.isPushHeld)
        #expect(a.kvs.writes == writes)  // pull-only
        let disk = await a.store.load().state
        #expect(disk.accountFingerprint == newFingerprint)
        #expect(disk.bases["engine.pushHold"] != nil)
        #expect(disk.conflicts.isEmpty)
        // An explicit edit afterwards lifts the hold and pushes.
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(!a.engine.isPushHeld)
        #expect(a.kvs.writes > writes)
    }

    // An announced account change fences every push, even with an unchanged fingerprint.
    @Test func anAnnouncedAccountChangeFencesAPassInFlightAndQueuedEvenWithTheSameFingerprint() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("S")]))
        await a.start()
        let writes = a.kvs.writes
        // In flight: announced while the pass is about to write.
        a.engine.beforePushForTesting = { a.engine.accountChangeAnnounced(id: 1) }
        clock.advance(5)
        let outcome = await a.engine.localChanged({
            var snapshot = a.local
            snapshot.preferences.favoriteTeams.append(F.team("nba", "1"))
            return snapshot
        })
        #expect(outcome == nil)  // the pass was fenced (the epoch moved)
        #expect(a.kvs.writes == writes)
        #expect(a.engine.isPushHeld)
        a.engine.beforePushForTesting = nil
        // Queued: announced before the pass starts.
        a.engine.accountChangeAnnounced(id: 2)
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "2")) }
        #expect(a.kvs.writes == writes)
        // The switch itself clears the announcement; a later explicit edit pushes again.
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))
        #expect(a.kvs.writes == writes)
        clock.advance(5)
        await a.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        #expect(a.kvs.writes > writes)
        #expect(!a.engine.isPushHeld)
    }

    // The pre-switch edit is recorded durably without a pass and without lifting the hold.
    @Test func aRecordedPreSwitchEditSurvivesARelaunchAndTheHoldStays() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start()
        await a.deliver(KeyValueSyncChange(reason: .accountChange, keys: []))
        #expect(a.engine.isPushHeld)
        let writes = a.kvs.writes
        clock.advance(5)
        a.local.preferences.favoriteTeams.append(F.team("nba", "2"))  // unreported edit
        #expect(await a.engine.recordLocalEdit({ a.local }))
        #expect(a.engine.isPushHeld)
        #expect(a.kvs.writes == writes)
        // Durable: the stored preferences document already holds it.
        let stored = try #require(await a.store.load().state.documents[SyncKeys.preferences])
        let doc = try SyncCoding.decode(PreferencesSyncDocument.self, from: stored)
        #expect(doc.preferences.favoriteTeams.map(\.key.teamID).sorted() == ["1", "2"])
        // A relaunch keeps the edit (the older document cannot replace it) and the hold, and still writes nothing.
        let restarted = a.restarted()
        await restarted.start(awaitInitialSync: false)
        await restarted.engine.refresh(local: { restarted.local })
        #expect(Set(restarted.local.preferences.favoriteTeams.map(\.key.teamID)) == ["1", "2"])
        #expect(restarted.engine.isPushHeld)
        #expect(restarted.kvs.writes == writes)
        // Only a NEW explicit edit releases the hold, and reports both.
        clock.advance(5)
        await restarted.edit { $0.preferences.favoriteTeams.append(F.team("nba", "3")) }
        #expect(!restarted.engine.isPushHeld)
        #expect(Set(try #require(restarted.prefsDoc).preferences.favoriteTeams.map(\.key.teamID)) == ["1", "2", "3"])
    }

    // An announcement is consumed ONCE, even when a pass was already in flight: the fenced push applies the switch, and
    // the later request to apply the same announcement is a no-op (one epoch bump).
    @Test func anInFlightPassConsumesTheAnnouncementAndTheLaterForcedSwitchIsNotRepeated() async throws {
        for pass in ["identity", "control: no identity"] {
            let cloud = InMemoryCloud(), clock = ClockBox()
            let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("S")]))
            await a.start()
            let epoch = a.engine.contactEpoch
            a.engine.beforePushForTesting = { a.engine.accountChangeAnnounced(id: 1) }
            clock.advance(5)
            _ = await a.engine.localChanged({
                var snapshot = a.local
                snapshot.preferences.favoriteTeams.append(F.team("nba", "1"))
                return snapshot
            })
            a.engine.beforePushForTesting = nil
            #expect(a.engine.contactEpoch == epoch + 1, Comment(rawValue: pass))  // the fenced in-flight push applied the switch
            let writes = a.kvs.writes
            let identity: Int? = pass == "identity" ? 1 : nil
            await a.engine.remoteChanged(
                KeyValueSyncChange(reason: .accountChange, keys: []), local: { a.local }, announcement: identity)
            if identity != nil {
                #expect(a.engine.contactEpoch == epoch + 1, Comment(rawValue: pass))  // exactly ONE bump for ONE announcement
            } else {
                #expect(a.engine.contactEpoch == epoch + 2, Comment(rawValue: pass))  // the control shows what the identity prevents
            }
            #expect(a.engine.isPushHeld)
            #expect(a.engine.cloudContact == .signal)  // the event is still contact for the new epoch
            #expect(a.kvs.writes == writes)
        }
    }

    // Identity is carried through consumption: a switch consumes every announcement known at that moment, so a stale
    // persisted marker is never resurrected and a repeat of a consumed announcement does nothing.
    @Test func aSwitchConsumesEveryKnownAnnouncementAndNeverResurrectsAConsumedMarker() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("S")]))
        await a.start()
        let epoch = a.engine.contactEpoch
        a.engine.accountChangeAnnounced(id: 1)
        await a.engine.persistAnnouncedSwitch(id: 1)
        a.engine.accountChangeAnnounced(id: 2)
        await a.engine.persistAnnouncedSwitch(id: 2)
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] != nil)
        let change = KeyValueSyncChange(reason: .accountChange, keys: [])
        await a.engine.remoteChanged(change, local: { a.local }, announcement: 1)  // the older announcement's pass
        #expect(a.engine.contactEpoch == epoch + 1)
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] == nil)  // one switch consumed both markers
        await a.engine.remoteChanged(change, local: { a.local }, announcement: 2)  // the newer one: already consumed
        #expect(a.engine.contactEpoch == epoch + 1)
        await a.engine.persistAnnouncedSwitch(id: 2)  // a late persist of a consumed announcement writes nothing
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] == nil)
        // A genuinely NEWER announcement still applies and persists.
        a.engine.accountChangeAnnounced(id: 3)
        await a.engine.persistAnnouncedSwitch(id: 3)
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] != nil)
        await a.engine.remoteChanged(change, local: { a.local }, announcement: 3)
        #expect(a.engine.contactEpoch == epoch + 2)
    }

    // The sync-off branch honors announcement identity too: a consumed switch received while off must not be
    // re-applied by re-enabling, and a genuinely new one must survive.
    @Test func aSwitchReceivedWhileSyncIsOffFollowsTheSameConsumptionRule() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("S")]))
        await a.start()
        let epoch = a.engine.contactEpoch
        let change = KeyValueSyncChange(reason: .accountChange, keys: [])
        // Two announcements; the older one's pass consumes BOTH (the newer arrived while it was draining).
        a.engine.accountChangeAnnounced(id: 1)
        a.engine.accountChangeAnnounced(id: 2)
        await a.engine.remoteChanged(change, local: { a.local }, announcement: 1)
        #expect(a.engine.contactEpoch == epoch + 1)
        // Sync is turned off before the newer announcement's own handler runs.
        try await a.engine.setEnabled(false, local: { a.local })
        await a.engine.remoteChanged(change, local: { a.local }, announcement: 2)  // already consumed: NOT remembered
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] == nil)
        try await a.engine.setEnabled(true, local: { a.local })
        #expect(a.engine.contactEpoch == epoch + 1)  // no second bump for the same fingerprint
        // A genuinely NEW switch received while off is remembered, and re-enabling applies it exactly once.
        try await a.engine.setEnabled(false, local: { a.local })
        a.engine.accountChangeAnnounced(id: 3)
        await a.engine.remoteChanged(change, local: { a.local }, announcement: 3)
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] != nil)
        try await a.engine.setEnabled(true, local: { a.local })
        #expect(a.engine.contactEpoch == epoch + 2)
        #expect(a.engine.isPushHeld)
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] == nil)
        // An announcement-less change while off is still remembered (the legacy rule).
        try await a.engine.setEnabled(false, local: { a.local })
        await a.engine.remoteChanged(change, local: { a.local })
        #expect(await a.store.load().state.bases["engine.pendingSwitch"] != nil)
    }

    // A durable announcement makes a restart pull-only even though the fingerprint is unchanged and the replaced cache has content.
    @Test func aPersistedAnnouncementMakesARestartPullOnlyAgainstAReplacedCache() async throws {
        for announced in [true, false] {
            let cloud = InMemoryCloud(), clock = ClockBox()
            let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(sources: [F.source("AccountA")]))
            await a.start()
            cloud.switchAccount()  // same fingerprint: the probe cannot tell
            let other = SyncTestDevice(cloud: cloud, id: F.devC, clock: clock, local: F.snapshot(sources: [F.source("AccountB")]))
            await other.start()
            cloud.deliverPending()
            _ = a.kvs.inner.takeDeliveredChanges()  // the notification never reaches the process before it ends
            if announced { await a.engine.persistAnnouncedSwitch(id: 1) }
            let writes = a.kvs.writes
            let restarted = a.restarted()
            await restarted.start(awaitInitialSync: false)
            await restarted.engine.refresh(local: { restarted.local })
            if announced {
                #expect(restarted.engine.isPushHeld, "announced")
                #expect(restarted.kvs.writes == writes, "announced")  // pull-only: nothing of A reaches B
                #expect(await restarted.store.load().state.bases["engine.pendingSwitch"] == nil)  // consumed once
            } else {
                #expect(restarted.kvs.writes > writes, "control: without the marker the restart trusts the cache")
            }
        }
    }

    // Ownership is the LAST check before the first write: a wake that loses it in that window records nothing.
    @Test func aSettleThatLosesOwnershipRightBeforeTheFirstWriteWritesAndRecordsNothing() async throws {
        let cloud = InMemoryCloud(), clock = ClockBox()
        let a = SyncTestDevice(cloud: cloud, id: F.devA, clock: clock, local: F.snapshot(favorites: [F.team("nba", "1")]))
        await a.start(awaitInitialSync: false)
        var owned = true
        a.engine.beforePushForTesting = { owned = false }  // cancelled while the pass is past every earlier guard
        let outcome = await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }, isCurrent: { owned })
        #expect(a.kvs.writes == 0)
        #expect(a.kvs.peek(SyncKeys.preferences) == nil)
        #expect(!a.engine.hasSettledContact)
        #expect(a.engine.isAwaitingCloudContact)
        #expect(a.engine.documents.isEmpty)  // the seeded documents were rolled back with the pass
        #expect(outcome?.isEmpty ?? true)
        // A later, still-owned settle works normally.
        a.engine.beforePushForTesting = nil
        owned = true
        a.apply(await a.engine.settleContact(epoch: a.engine.contactEpoch, local: { a.local }, isCurrent: { owned }))
        #expect(a.kvs.writes > 0)
        #expect(a.engine.hasSettledContact)
        #expect(a.engine.cloudContact == .settled)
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
