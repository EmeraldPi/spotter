import Foundation
import SpotterModels
import Testing

@testable import CloudSync
@testable import Storage

/// `publish(persistIntent:)` makes the intent's exact stamp durable before anything is sent, and `replay` confirms or
/// retries THAT intent after a crash without ever allocating a newer stamp.
@MainActor
struct SecretReplayTests {
    typealias S = SecretFixtures

    /// Records, at the first `save`, whether the intent had been persisted by then.
    private final class SpyTransport: SecretsTransport, @unchecked Sendable {
        let inner: InMemorySecretsTransport
        private let lock = NSLock()
        private var _persistedBeforeFirstSave: Bool?
        var intentPersisted = false
        private var fetchGate: Parker?
        private var _saved: [SyncStamp] = []
        init(cloud: InMemorySecretsCloud) { inner = InMemorySecretsTransport(cloud: cloud) }
        /// The next `fetch` parks on `gate` (once).
        func parkNextFetch(on gate: Parker) { lock.withLock { fetchGate = gate } }
        var savedStamps: [SyncStamp] { lock.withLock { _saved } }
        var persistedBeforeFirstSave: Bool? { lock.withLock { _persistedBeforeFirstSave } }
        func markPersisted() { lock.withLock { intentPersisted = true } }
        func save(_ record: SecretRecord) async throws -> SecretSaveOutcome {
            lock.withLock {
                if _persistedBeforeFirstSave == nil { _persistedBeforeFirstSave = intentPersisted }
                _saved.append(record.stamp)
            }
            return try await inner.save(record)
        }
        func fetch(_ sourceID: SourceID) async throws -> SecretRecord? {
            let gate = lock.withLock { () -> Parker? in
                defer { fetchGate = nil }
                return fetchGate
            }
            if let gate { await gate.park() }
            return try await inner.fetch(sourceID)
        }
        func fetchAll() async throws -> [SecretRecord] { try await inner.fetchAll() }
        func subscribe() async throws { try await inner.subscribe() }
        var lastFailureCode: String? { inner.lastFailureCode }
        var remoteChanges: AsyncStream<Void> { inner.remoteChanges }
    }

    private final class StampBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stamp: SyncStamp?
        var value: SyncStamp? { get { lock.withLock { stamp } } set { lock.withLock { stamp = newValue } } }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var millis: Int64 = 1_000
        func next(_ device: DeviceID) -> SyncStamp {
            lock.withLock { millis += 1; return SyncStamp(millis: millis, counter: 0, device: device) }
        }
    }

    private func service(
        _ transport: any SecretsTransport, state: SecretSyncState = SecretSyncState(), clock: Clock = Clock()
    ) -> SecretSyncService {
        SecretSyncService(
            local: InMemorySecretStore(), transport: transport, isSyncEnabled: { true },
            nextStamp: { clock.next(S.phone) }, state: state)
    }

    @Test func theIntentStampIsDurableBeforeAnythingIsSent() async throws {
        let spy = SpyTransport(cloud: InMemorySecretsCloud())
        let service = service(spy)
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let saved = StampBox()
        let outcome = await service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair,
            persistIntent: { _ in
                saved.value = await service.state.localIntentStamps[source.id]  // what the coordinator would save
                spy.markPersisted()
                return true
            })
        let persisted = saved.value
        #expect(outcome == .uploaded)
        #expect(spy.persistedBeforeFirstSave == true)
        #expect(persisted != nil)
        #expect(await service.state.appliedStamps[source.id] == persisted)  // the confirmed record is that very stamp
    }

    @Test func replayConfirmsTheOriginalIntentWhenTheCloudAlreadyHoldsIt() async throws {
        let cloud = InMemorySecretsCloud()
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let intent = S.st(500)
        let landed = S.live(source, secrets: SourceSecrets(xtreamPassword: "pw"), config: pair, stamp: intent)
        try await InMemorySecretsTransport(cloud: cloud).save(landed)
        let transport = InMemorySecretsTransport(cloud: cloud)  // the relaunched process
        let service = service(transport, state: SecretSyncState(localIntentStamps: [source.id: intent]))
        let outcome = await service.replay(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair)
        #expect(outcome == .alreadyPublished)
        #expect(transport.saveCount == 0)
        let state = await service.state
        #expect(state.appliedStamps[source.id] == intent)
        #expect(state.uploadedSources.contains(source.id))
        // Nothing is owed any more.
        #expect(await service.replay(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair) == .aborted)
    }

    @Test func replayRetriesAnIntentThatNeverLandedWithTheSameStampAndNoNewerOne() async throws {
        let cloud = InMemorySecretsCloud()
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let older = S.live(source, secrets: SourceSecrets(xtreamPassword: "old"), config: pair, stamp: S.st(100))
        try await InMemorySecretsTransport(cloud: cloud).save(older)
        let intent = S.st(500)
        let transport = InMemorySecretsTransport(cloud: cloud)
        let service = service(
            transport, state: SecretSyncState(appliedStamps: [source.id: S.st(100)], localIntentStamps: [source.id: intent]))
        let outcome = await service.replay(secrets: SourceSecrets(xtreamPassword: "new"), source: source, configStamps: pair)
        #expect(outcome == .uploaded)
        #expect(try await transport.fetch(source.id)?.stamp == intent)  // the ORIGINAL stamp
        #expect(await service.state.localIntentStamps[source.id] == intent)  // no newer intent was minted
    }

    @Test func replayNeverOverwritesAPeersNewerRecord() async throws {
        let cloud = InMemorySecretsCloud()
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let peer = S.live(source, secrets: SourceSecrets(xtreamPassword: "peer"), config: pair, stamp: S.st(501, 0, S.tv))
        try await InMemorySecretsTransport(cloud: cloud).save(peer)
        let transport = InMemorySecretsTransport(cloud: cloud)
        let service = service(transport, state: SecretSyncState(localIntentStamps: [source.id: S.st(500)]))
        let outcome = await service.replay(secrets: SourceSecrets(xtreamPassword: "mine"), source: source, configStamps: pair)
        #expect(outcome == .superseded(winner: peer))
        #expect(transport.saveCount == 0)
        #expect(try await transport.fetch(source.id)?.stamp == peer.stamp)
    }

    @Test func anUnreachableCloudLeavesTheIntentOwedForTheNextCycle() async throws {
        let cloud = InMemorySecretsCloud()
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let transport = InMemorySecretsTransport(cloud: cloud)
        transport.setCondition(.offline)
        let service = service(transport, state: SecretSyncState(localIntentStamps: [source.id: S.st(500)]))
        let outcome = await service.replay(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair)
        #expect(outcome == .queued)
        #expect(await service.state.localIntentStamps[source.id] == S.st(500))
        #expect(await service.state.appliedStamps[source.id] == nil)
        transport.setCondition(.available)
        #expect(await service.replay(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair) == .uploaded)
    }

    /// Parks the caller until `release()`; `waitParked()` returns once someone is parked (no sleeps, no polling).
    private actor Parker {
        private var continuation: CheckedContinuation<Void, Never>?
        private var waiter: CheckedContinuation<Void, Never>?
        func park() async {
            await withCheckedContinuation { c in
                continuation = c
                waiter?.resume()
                waiter = nil
            }
        }
        func waitParked() async {
            if continuation != nil { return }
            await withCheckedContinuation { waiter = $0 }
        }
        func release() {
            continuation?.resume()
            continuation = nil
        }
    }

    @Test func aCompetingFlushOrSweepCannotSendTheRecordWhileItsIntentIsStillBeingMadeDurable() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let service = service(transport)
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let parker = Parker()
        let publishing = Task {
            await service.publish(
                secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair,
                persistIntent: { _ in
                    await parker.park()  // the save is "in flight"
                    return true
                })
        }
        await parker.waitParked()
        // Independent secrets work runs meanwhile: neither the queue flush nor the upload sweep may send anything.
        let flushed = await service.flush()
        #expect(flushed.flushed == 0 && flushed.held.isEmpty)
        let sweep = await service.replay(secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair)
        #expect(sweep == .queued)
        #expect(transport.saveCount == 0)
        #expect(await service.pendingUploads == 0)  // not even visible to the outbox yet
        await parker.release()
        #expect(await publishing.value == .uploaded)
        #expect(transport.saveCount == 1)
        let finalState = await service.state
        #expect(finalState.appliedStamps[source.id] == finalState.localIntentStamps[source.id])
    }

    @Test func aFailedIntentSaveSendsNothingAndTheRetryReusesTheExactStamp() async throws {
        let cloud = InMemorySecretsCloud()
        let transport = InMemorySecretsTransport(cloud: cloud)
        let service = service(transport)
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let outcome = await service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair, persistIntent: { _ in false })
        #expect(outcome == .queued)
        #expect(transport.saveCount == 0)  // a send never precedes a successful save
        #expect(await service.pendingUploads == 0)
        let intent = try #require(await service.state.localIntentStamps[source.id])  // owed, stamp allocated once
        // The retry (the next sweep) re-saves the SAME stamp, then sends exactly that record.
        let retried = await service.replay(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair, persistIntent: { _ in true })
        #expect(retried == .uploaded)
        #expect(try await transport.fetch(source.id)?.stamp == intent)
        #expect(await service.state.localIntentStamps[source.id] == intent)  // no newer stamp was minted
        // And a replay whose own save fails also sends nothing.
        let second = S.xtream()
        let secondPair = S.stamps(second, at: S.st(10))
        _ = await service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw2"), source: second, configStamps: secondPair, persistIntent: { _ in false })
        let saves = transport.saveCount
        #expect(
            await service.replay(
                secrets: SourceSecrets(xtreamPassword: "pw2"), source: second, configStamps: secondPair, persistIntent: { _ in false })
                == .queued)
        #expect(transport.saveCount == saves)
    }

    @Test func aReplayParkedInItsFetchNeverEnqueuesAnIntentThatAPublisherAdvancedMeanwhile() async throws {
        let spy = SpyTransport(cloud: InMemorySecretsCloud())
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let older = S.st(500)  // the persisted intent a sweep captures
        let service = service(spy, state: SecretSyncState(localIntentStamps: [source.id: older]))
        let parker = Parker()
        spy.parkNextFetch(on: parker)
        let replaying = Task {
            await service.replay(
                secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair, persistIntent: { _ in true })
        }
        await parker.waitParked()  // the sweep captured the older stamp and is suspended in the CloudKit fetch
        // The separate publisher for the same edit advances the intent; the source's fence does not change.
        let published = await service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair, persistIntent: { _ in true })
        #expect(published == .uploaded)
        let newer = try #require(await service.state.localIntentStamps[source.id])
        #expect(newer > older)
        await parker.release()
        #expect(await replaying.value == .aborted)
        #expect(spy.savedStamps == [newer])  // the older stamp never reached the outbox, let alone CloudKit
        #expect(await service.state.localIntentStamps[source.id] == newer)
    }

    @Test func aReplayWhoseIntentSaveIsParkedNeverEnqueuesAnIntentThatAPublisherAdvancedMeanwhile() async throws {
        let spy = SpyTransport(cloud: InMemorySecretsCloud())
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let older = S.st(500)
        let service = service(spy, state: SecretSyncState(localIntentStamps: [source.id: older]))
        let parker = Parker()
        let replaying = Task {
            await service.replay(
                secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair,
                persistIntent: { _ in
                    await parker.park()  // the earlier saves failed; this one is slow
                    return true
                })
        }
        await parker.waitParked()
        let published = await service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair, persistIntent: { _ in true })
        #expect(published == .uploaded)
        let newer = try #require(await service.state.localIntentStamps[source.id])
        await parker.release()
        #expect(await replaying.value == .aborted)  // the acknowledgement was for the OLDER stamp: not enqueued
        #expect(spy.savedStamps == [newer])
    }

    @Test func aPublishWhoseIntentSaveIsParkedNeverSendsAStampANewerPublishReplaced() async throws {
        let spy = SpyTransport(cloud: InMemorySecretsCloud())
        let source = S.xtream()
        let pair = S.stamps(source, at: S.st(10))
        let service = service(spy)
        let parker = Parker()
        let first = Task {
            await service.publish(
                secrets: SourceSecrets(xtreamPassword: "pw"), source: source, configStamps: pair,
                persistIntent: { _ in
                    await parker.park()
                    return true
                })
        }
        await parker.waitParked()
        let second = await service.publish(
            secrets: SourceSecrets(xtreamPassword: "pw2"), source: source, configStamps: pair, persistIntent: { _ in true })
        #expect(second == .uploaded)
        let newest = try #require(await service.state.localIntentStamps[source.id])
        await parker.release()
        #expect(await first.value == .aborted)  // the newer publisher owns the edit now
        #expect(spy.savedStamps == [newest])
    }
}
