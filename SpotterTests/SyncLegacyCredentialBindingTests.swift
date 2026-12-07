import CloudSync
import Foundation
import SpotterModels
import Storage
import Testing
@testable import Spotter

/// Device bug: sources whose credentials PREDATE sync (added before the coordinator installed its gate) got their first
/// pair with the first join and were never bound to it, so they stayed blocked for good although the Keychain held a
/// working password. The fix binds a first pair only with EVIDENCE that the stored credentials belong to the connection
/// the pair names (the local source carries exactly that connection and the Keychain holds the secret its kind needs).
/// Merely holding a Keychain item proves nothing: a peer may have changed the server before this device ever bound.
@MainActor
struct SyncLegacyCredentialBindingTests {
    private func gates(_ device: SyncTestDevice, _ ids: [SourceID]) async -> [Bool] {
        var out: [Bool] = []
        for id in ids { out.append(await device.coordinator.service.mayRequest(sourceID: id)) }
        return out
    }

    private let second = SourceDraft(
        name: "Panel2", kind: .xtream, xtreamServer: "two.example.com:8080", xtreamUsername: "user2", xtreamPassword: "pw-two")

    private func settledTV(_ cloud: InMemoryCloud, _ secrets: InMemorySecretsCloud) async -> SyncTestDevice {
        let tv = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false)
        await tv.launch()
        #expect(await eventually { await tv.contactSleeper.pending == 1 })
        await tv.contactSleeper.fire()
        #expect(await eventually { tv.coordinator.engine.cloudContact == .settled })
        #expect(await eventually { SyncKeys.all.allSatisfy { tv.kvs.data(forKey: $0) != nil } })  // the cloud holds content
        return tv
    }

    /// A cloud that already holds content (so the phone JOINS through cached content) and a phone whose two Xtream
    /// sources were added with no gate installed (no pair at all). `firstGates` is the verdict sampled right after the
    /// pass that created the first pairs.
    private func legacyPhone() async throws -> (
        phone: SyncTestDevice, tv: SyncTestDevice, cloud: InMemoryCloud, secrets: InMemorySecretsCloud, ids: [SourceID],
        firstGates: [Bool]?
    ) {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let tv = await settledTV(cloud, secrets)
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let a = try await phone.add(phone.xtream)
        let b = try await phone.add(second)
        #expect(await phone.coordinator.service.state.configPairs.isEmpty)  // no pair predates the join
        var firstSight: [Bool]?
        phone.coordinator.beforeWriteForTesting = {  // runs inside `apply`, right AFTER `reconcilePairs`
            guard firstSight == nil, await !phone.coordinator.service.state.configPairs.isEmpty else { return }
            var sample: [Bool] = []
            for id in [a, b] { sample.append(await phone.coordinator.service.mayRequest(sourceID: id)) }
            firstSight = sample
        }
        await phone.startSync()
        phone.coordinator.beforeWriteForTesting = nil
        await phone.active()
        return (phone, tv, cloud, secrets, [a, b], firstSight)
    }

    private func relaunch(
        _ phone: SyncTestDevice, _ cloud: InMemoryCloud, _ secrets: InMemorySecretsCloud, cloudKitOffline: Bool = false
    ) async -> SyncTestDevice {
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true)
        if cloudKitOffline { relaunched.transport.setCondition(.offline) }  // nothing may restore credentials from CloudKit
        await relaunched.launch()
        await relaunched.active()
        return relaunched
    }

    @Test func aLibraryThatPredatesSyncStaysUsableThroughTheFirstJoinAndUploadsItsCredentials() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        #expect(await gates(phone, ids) == [true, true])  // the stored passwords belong to exactly these connections
        // The sweep can run now: both credentials reach CloudKit (they stayed at 0 uploads while blocked).
        #expect(await eventually { (try? await phone.transport.fetch(ids[0])) != nil })
        #expect(await eventually { (try? await phone.transport.fetch(ids[1])) != nil })
        // The user re-enters one password through the real edit path: the NEW password is what reaches CloudKit.
        var draft = try #require(await phone.sources.draft(for: ids[0]))
        draft.xtreamPassword = "pw-NEW"
        try await phone.sources.update(ids[0], with: draft)
        await phone.coordinator.waitForRefreshes()
        await phone.flush()
        await phone.active()
        #expect(await gates(phone, ids) == [true, true])
        #expect(await eventually { (try? await phone.transport.fetch(ids[0]))?.payload?.secrets.xtreamPassword == "pw-NEW" })
        // Durable, checked DIRECTLY on the saved file before any new coordinator exists: bound revisions equal to the
        // config revisions (not "untracked"), and the persisted pairs.
        phone.coordinator.stop()
        await phone.coordinator.waitForRefreshes()
        for _ in 0..<80 { await Task.yield() }
        let saved = SyncSecretStateFile.load(from: phone.root.appending(path: "sync-secrets.json"))
        for id in ids {
            #expect(saved.binding.credential[id] != nil)
            #expect(saved.binding.credential[id] == saved.binding.config[id])
            #expect(saved.configPairs[id] != nil)
        }
        // CloudKit is unreachable at relaunch, so only the persisted binding can supply the verdict.
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)
        #expect(await gates(relaunched, ids) == [true, true])
        let bound = await relaunched.coordinator.service.state.binding
        #expect(ids.allSatisfy { bound.credential[$0] != nil })  // bound revisions, not "untracked"
        #expect(relaunched.coordinator.awaitingCredentials.isEmpty)
    }

    @Test func theFirstPairIsBoundInTheSamePassThatCreatesItNotAPassLater() async throws {
        let (_, _, _, _, _, firstGates) = try await legacyPhone()
        #expect(firstGates == [true, true])  // no window in which refreshes are denied and "needs login" is set
    }

    /// A cloud that names a DIFFERENT connection (only `field` differs) for a source the phone already has, with the
    /// phone's own library loaded but sync not yet started.
    private func peerChangedPhone(_ field: String) async throws -> (phone: SyncTestDevice, cloud: InMemoryCloud, secrets: InMemorySecretsCloud, id: SourceID) {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let id = try await phone.add(phone.xtream)  // example.com:8080 / user, password pw-secret-1
        let local = try #require(phone.sources.sources.first { $0.id == id })
        let peer = DeviceID.new()
        let moved = Source(
            id: id, name: local.name, kind: .xtream,
            xtreamServer: field == "server" ? URL(string: "http://moved.example.com:8080") : local.xtreamServer,
            xtreamUsername: field == "username" ? "peer-user" : local.xtreamUsername, addedAt: local.addedAt)
        let stamp = SyncStamp(millis: 4_000_000_000_000, counter: 0, device: peer)
        let raw = cloud.device()
        func put<D: Codable & Sendable>(_ document: D, _ key: String) throws {
            raw.set(try SyncCoding.encode(SyncEnvelope(writer: peer, body: document)), forKey: key)
        }
        try put(SourcesSyncDocument.seeded(from: [moved], stamp: stamp), SyncKeys.sources)
        try put(PreferencesSyncDocument.seeded(from: Preferences(), stamp: stamp), SyncKeys.preferences)
        try put(OverridesSyncDocument.seeded(from: MatchOverrides(), stamp: stamp), SyncKeys.overrides)
        cloud.silentlyRefill(phone.kvs.base)
        return (phone, cloud, secrets, id)
    }

    /// Nothing may be sent anywhere with the old password: zero provider requests, zero credential uploads.
    private func expectNothingSent(_ device: SyncTestDevice, _ id: SourceID, providerCallsBefore: Int) async throws {
        await device.sources.refresh(id, force: true)  // a refresh is denied before any request is built
        await device.sources.waitForRefresh(id)
        #expect(device.sources.statuses[id]?.channelsProblem == .credentialsMissing)
        let providerCallsAfter = await device.loading.channelCalls + device.loading.guideCalls
        #expect(providerCallsAfter == providerCallsBefore)  // ZERO provider requests
        #expect(device.transport.saveCount == 0)  // ZERO credential uploads
        #expect(try await device.transport.fetch(id) == nil)
        #expect(await device.coordinator.service.pendingUploads == 0)
    }

    /// A peer changed the source's connection before this device ever bound credentials: the Keychain item is for the OLD
    /// connection. Each compared field is pinned independently. Nothing may be sent with it, on the first pass or any later.
    @Test(arguments: ["server", "username"])
    func aPeerChangedConnectionIsNeverBoundToTheOldPasswordAndNothingIsSent(field: String) async throws {
        let (phone, _, _, id) = try await peerChangedPhone(field)
        let before = await phone.loading.channelCalls + phone.loading.guideCalls
        await phone.startSync()  // the first pass: the pair names the peer's connection, the local source still has the old one
        #expect(phone.coordinator.engine.cloudContact == .cachedContent)
        #expect(await gates(phone, [id]) == [false])
        await phone.active()  // the SECOND reconciliation pass: the pair now matches the current one
        await phone.coordinator.secretsCycle()
        #expect(await gates(phone, [id]) == [false])
        try await expectNothingSent(phone, id, providerCallsBefore: before)
    }

    /// The restart that loses the evidence: the store already persisted the peer's NEW connection, but the binding file was
    /// never saved (or is gone or unreadable). The relaunch sees local metadata B, no previous pair and A's password in the
    /// Keychain: projection-matching alone would open the gate. It must stay gated and send nothing.
    @Test(arguments: ["missing", "corrupt"])
    func aRelaunchAfterAPeerChangeWithALostBindingFileStaysGatedAndSendsNothing(damage: String) async throws {
        let (phone, cloud, secrets, id) = try await peerChangedPhone("server")
        await phone.startSync()
        #expect(await gates(phone, [id]) == [false])
        phone.coordinator.stop()
        await phone.coordinator.waitForRefreshes()
        await phone.sources.waitForRefresh(id)
        for _ in 0..<80 { await Task.yield() }
        let file = phone.root.appending(path: "sync-secrets.json")
        if damage == "missing" { try? FileManager.default.removeItem(at: file) } else { try Data("not json".utf8).write(to: file) }
        let relaunched = await relaunch(phone, cloud, secrets)  // CloudKit reachable: an upload would show
        // The persisted local metadata already names the peer's connection (the precondition of this race).
        #expect(relaunched.sources.sources.first?.xtreamServer?.host() == "moved.example.com")
        #expect(await gates(relaunched, [id]) == [false])
        await relaunched.coordinator.secretsCycle()
        await relaunched.active()
        #expect(await gates(relaunched, [id]) == [false])
        try await expectNothingSent(relaunched, id, providerCallsBefore: 0)
    }

    /// The startup window: the app starts the sources store concurrently with sync, and a STALE source refreshes
    /// immediately after loading. With B on disk, A's password in the Keychain and the binding file lost, no provider
    /// request may be built before the gate has its verdict, and none after it closes the gate either.
    @Test(arguments: ["missing", "corrupt"])
    func aStaleStartupRefreshNeverUsesAPasswordForTheWrongConnection(damage: String) async throws {
        let (phone, cloud, secrets, id) = try await peerChangedPhone("server")
        await phone.startSync()
        #expect(await gates(phone, [id]) == [false])
        phone.coordinator.stop()
        await phone.coordinator.waitForRefreshes()
        await phone.sources.waitForRefresh(id)
        for _ in 0..<80 { await Task.yield() }
        let file = phone.root.appending(path: "sync-secrets.json")
        if damage == "missing" { try? FileManager.default.removeItem(at: file) } else { try Data("not json".utf8).write(to: file) }
        // A week later: the cached channels are stale, so the STARTUP refresh would fire as soon as the library loads.
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true, sourcesNow: { Date().addingTimeInterval(7 * 86_400) })
        var callsBeforeReconciliation: Int?
        relaunched.coordinator.beforeApplyForTesting = { _ in  // runs right before `reconcilePairs` of the first pass
            if callsBeforeReconciliation == nil {
                callsBeforeReconciliation = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
            }
        }
        await relaunched.launchLikeTheApp()
        await relaunched.active()
        relaunched.coordinator.beforeApplyForTesting = nil
        #expect(relaunched.sources.sources.first?.xtreamServer?.host() == "moved.example.com")  // the race's precondition
        #expect(callsBeforeReconciliation == 0)  // ZERO provider calls before the reconciliation...
        #expect(await gates(relaunched, [id]) == [false])
        let callsAfter = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        #expect(callsAfter == 0)  // ...and ZERO after it closed the gate
        #expect(relaunched.sources.statuses[id]?.channelsProblem == .credentialsMissing)  // the startup refresh was denied
        #expect(relaunched.transport.saveCount == 0)
    }

    /// An ABORTED first pass (the account changes after the engine's pass, so its outcome is stale and `apply` skips the
    /// reconciliation) is no verdict: with no binding file the stale source is untracked, and an allow here would send the
    /// stored password. The gate keeps denying until a reconciliation really succeeds.
    @Test func anAbortedFirstPassIsNotAVerdictAndStaleSourcesStayDenied() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let id = try await phone.add(phone.xtream)
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true, sourcesNow: { Date().addingTimeInterval(7 * 86_400) })
        let baseline = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        relaunched.coordinator.afterEngineStartForTesting = {
            relaunched.probe.state = .available(fingerprint: Data([5, 5, 5]))
            _ = await relaunched.coordinator.engine.refresh(local: relaunched.coordinator.snapshotProvider)  // the switch
        }
        // The next pass (a real one) comes only after the waiting startup refresh has had every chance to run: that refresh
        // was released by the ABORTED pass, so it must have been denied, not allowed by a verdict nobody reached.
        var callsBeforeTheNextPass: Int?
        relaunched.coordinator.beforeApplyForTesting = { _ in
            for _ in 0..<300 { await Task.yield() }
            callsBeforeTheNextPass = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        }
        await relaunched.launchLikeTheApp()
        relaunched.coordinator.afterEngineStartForTesting = nil
        relaunched.coordinator.beforeApplyForTesting = nil
        #expect(callsBeforeTheNextPass == baseline)  // ZERO provider calls
        #expect(relaunched.sources.statuses[id]?.channelsProblem == .credentialsMissing)  // the warning shows
        #expect(relaunched.transport.saveCount == 0)
    }

    /// An EMPTY outcome is not a verdict. The account is unavailable (the engine answers every pass with a current-generation
    /// outcome that carries no documents), the source library holds B (a peer's change, already persisted) and the Keychain
    /// still holds A's password, and neither sync file can supply the binding evidence. Reconciliation has nothing to
    /// reconcile, so the untracked gate must not open: the stale startup refresh and every later pass stay denied, and the
    /// old password is never sent to the new server.
    @Test func anEmptyOutcomeWithNoReadableDocumentIsNotAVerdictAndSendsNothingToTheNewServer() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let id = try await phone.add(phone.xtream)  // server example.com:8080 (A), password pw-secret-1
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamServer = "moved.example.com:8080"  // the library now says B; the blank password keeps A's in the Keychain
        try await phone.sources.update(id, with: draft)
        let stored = try #require(try await phone.library.secrets(for: id))
        #expect(stored.xtreamPassword == "pw-secret-1")
        #expect(phone.sources.sources.first?.xtreamServer?.host() == "moved.example.com")
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true, sourcesNow: { Date().addingTimeInterval(7 * 86_400) })
        relaunched.probe.state = .unavailable
        let baseline = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        // EXPLICIT checkpoint: at every apply the startup refresh (released by the previous pass) is awaited to completion
        // first, then the provider-call count is recorded; nothing is yielded, nothing is overwritten.
        var samples: [Int] = []
        var applies = 0
        relaunched.coordinator.beforeApplyForTesting = { _ in
            applies += 1
            // The FIRST pass is what releases the waiting refresh, so only the passes after it can await that refresh.
            guard applies > 1 else { return }
            await relaunched.sources.waitForRefresh(id)
            samples.append(await relaunched.loading.channelCalls + relaunched.loading.guideCalls)
        }
        await relaunched.launchLikeTheApp()
        await relaunched.active()  // one more pass with no readable document
        relaunched.coordinator.beforeApplyForTesting = nil
        #expect(await relaunched.coordinator.currentDocument() == nil)  // neither sync file can supply the evidence
        #expect(samples.count >= 2)  // at least two follow-up passes were checked (the first pass is not awaited)
        #expect(samples.allSatisfy { $0 == baseline })  // ZERO provider calls at every checkpoint
        #expect(relaunched.coordinator.verdictReady == false)
        #expect(await relaunched.coordinator.mayRequest(sourceID: id) == false)  // the GATE the store asks, not the raw service
        await relaunched.sources.refresh(id, force: true)  // a user refresh is denied too
        await relaunched.sources.waitForRefresh(id)
        let after = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        #expect(after == baseline)
        #expect(relaunched.sources.statuses[id]?.channelsProblem == .credentialsMissing)
        #expect(relaunched.transport.saveCount == 0)
    }

    /// UNKNOWN consent is not an explicit OFF. The consent flag exists but cannot be read (`held`): sync neither runs nor is it
    /// declared off, so the untracked gate must not open for a library on B whose Keychain holds A's password. An explicit OFF
    /// behaves as before (nothing synced can have changed a connection): the stale startup refresh goes through.
    @Test(arguments: ["held", "off"])
    func unknownConsentStaysDeniedWhileAnExplicitOffAllowsTheStartupRefresh(consent: String) async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let id = try await phone.add(phone.xtream)  // A, password pw-secret-1
        var draft = try #require(await phone.sources.draft(for: id))
        draft.xtreamServer = "moved.example.com:8080"  // the library says B; the blank password keeps A's
        try await phone.sources.update(id, with: draft)
        if consent == "held" { await phone.flag.setReadFails(true) } else { try await phone.flag.write(false) }
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true, sourcesNow: { Date().addingTimeInterval(7 * 86_400) })
        let baseline = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        await relaunched.launchLikeTheApp()
        await relaunched.sources.waitForRefresh(id)
        let calls = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        if consent == "held" {
            #expect(calls == baseline)  // ZERO provider calls with A's password against B
            #expect(await relaunched.coordinator.mayRequest(sourceID: id) == false)
            #expect(relaunched.coordinator.verdictReady == false)
            #expect(relaunched.sources.statuses[id]?.channelsProblem == .credentialsMissing)
        } else {
            #expect(calls > baseline)  // an explicit off: the stale source refreshes as it always did
            #expect(await relaunched.coordinator.mayRequest(sourceID: id))
            #expect(relaunched.sources.statuses[id]?.channelsProblem == nil)
        }
        #expect(relaunched.transport.saveCount == 0)
    }

    /// The deny-mode release must come BEFORE the list is delivered. A first pull returns a deliverable list although its
    /// sync.json save failed, so reconciliation finds no readable document and readiness stays false; delivering the changed
    /// source asks the gate, which would otherwise wait for a release that only came after `apply` returned (a hang), and
    /// nothing may reach the new server with the old password.
    @Test func aFirstPullWhoseSyncDocumentSaveFailedReleasesDenyModeBeforeDelivery() async throws {
        let (phone, _, _, id) = try await peerChangedPhone("server")
        // sync.json cannot be written (or read back): a directory sits where the file belongs.
        try FileManager.default.createDirectory(at: phone.root.appending(path: "sync.json"), withIntermediateDirectories: true)
        let baseline = await phone.loading.channelCalls + phone.loading.guideCalls
        await phone.startSync()  // would hang before the fix: the delivery waits for a release that comes after it
        #expect(await phone.coordinator.currentDocument() == nil)  // no readable document: nothing reconciled
        #expect(await eventually { phone.sources.sources.first?.xtreamServer?.host() == "moved.example.com" })  // the list WAS delivered
        #expect(phone.coordinator.verdictReady == false)
        #expect(await phone.coordinator.mayRequest(sourceID: id) == false)
        await phone.sources.refresh(id, force: true)
        await phone.sources.waitForRefresh(id)
        let calls = await phone.loading.channelCalls + phone.loading.guideCalls
        #expect(calls == baseline)  // ZERO provider calls to the wrong connection
        #expect(phone.sources.statuses[id]?.channelsProblem == .credentialsMissing)
        #expect(phone.transport.saveCount == 0)  // no uploads
        #expect(try await phone.transport.fetch(id) == nil)
    }

    /// No verdict exists before startup has READ consent and completed the first pass. A background flush that lands while the
    /// sources store is still loading reaches the not-yet-started engine, which answers with an empty generation-0 outcome;
    /// that outcome (initial `isEnabled == false`, `consentHeld == false`) must not grant a verdict that a later unreadable
    /// consent flag cannot take back.
    @Test(arguments: ["held", "readable"])
    func aBackgroundFlushBeforeStartupNeverEstablishesAVerdict(consent: String) async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        let relaunched: SyncTestDevice
        let ids: [SourceID]
        if consent == "held" {
            let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
            await phone.loadStores()
            let id = try await phone.add(phone.xtream)  // A, password pw-secret-1
            var draft = try #require(await phone.sources.draft(for: id))
            draft.xtreamServer = "moved.example.com:8080"  // the library says B; A's password stays in the Keychain
            try await phone.sources.update(id, with: draft)
            await phone.flag.setReadFails(true)
            ids = [id]
            relaunched = SyncTestDevice(
                cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
                synthesizesInitialSync: false, prefilledSilently: true, sourcesNow: { Date().addingTimeInterval(7 * 86_400) })
        } else {
            let (phone, _, cloud2, secrets2, boundIDs, _) = try await legacyPhone()
            phone.coordinator.stop()
            await phone.coordinator.waitForRefreshes()
            for _ in 0..<80 { await Task.yield() }
            ids = boundIDs
            relaunched = SyncTestDevice(
                cloud: cloud2, secretsCloud: secrets2, root: phone.root, secrets: phone.secrets, flag: phone.flag,
                synthesizesInitialSync: false, prefilledSilently: true, sourcesNow: { Date().addingTimeInterval(7 * 86_400) })
        }
        let baseline = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        await relaunched.preferences.load()
        await relaunched.matches.load()
        relaunched.sources.expectCredentialGate()
        // `start()` marks itself started, then parks on the sources store (which has not loaded): the window.
        let starting = Task { await relaunched.coordinator.start() }
        #expect(await eventually { relaunched.coordinator.started })
        await relaunched.coordinator.handleScenePhase(.background)  // the pre-start flush, through to the engine
        #expect(!relaunched.coordinator.verdictReady)  // nothing was established by it
        async let loaded: Void = relaunched.sources.start()
        await starting.value
        relaunched.sources.stopExpectingCredentialGate()
        await loaded
        await relaunched.coordinator.waitForRefreshes()
        await relaunched.sources.waitForRefresh(ids[0])
        let calls = await relaunched.loading.channelCalls + relaunched.loading.guideCalls
        if consent == "held" {
            #expect(calls == baseline)  // ZERO provider calls with A's password against B
            #expect(await relaunched.coordinator.mayRequest(sourceID: ids[0]) == false)
            #expect(relaunched.coordinator.verdictReady == false)
            #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == .credentialsMissing)
            #expect(relaunched.transport.saveCount == 0)
        } else {
            // The later REAL verdict (a proper start and a reconciliation) still opens normally.
            #expect(relaunched.coordinator.verdictReady)
            #expect(await eventually { await relaunched.loading.channelCalls >= baseline + 2 })
            #expect(await gates(relaunched, ids) == [true, true])
            #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == nil)
        }
    }

    /// The wait is only for the verdict: a source whose credentials ARE bound still refreshes at startup, and the launch
    /// itself is never serialized behind sync.
    @Test func aBoundStaleSourceStillRefreshesAtStartupOnceTheVerdictIsIn() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        phone.coordinator.stop()
        await phone.coordinator.waitForRefreshes()
        for _ in 0..<80 { await Task.yield() }
        let relaunched = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, root: phone.root, secrets: phone.secrets, flag: phone.flag,
            synthesizesInitialSync: false, prefilledSilently: true, sourcesNow: { Date().addingTimeInterval(7 * 86_400) })
        await relaunched.launchLikeTheApp()
        #expect(await gates(relaunched, ids) == [true, true])
        #expect(await eventually { await relaunched.loading.channelCalls >= 2 })  // both stale sources refreshed
        #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == nil)
    }

    @Test func aKeychainItemThatIsNotTheSecretItsKindNeedsIsNotEvidence() async throws {
        let cloud = InMemoryCloud(), secrets = InMemorySecretsCloud()
        _ = await settledTV(cloud, secrets)
        let phone = SyncTestDevice(cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await phone.loadStores()
        let a = try await phone.add(phone.xtream)
        let b = try await phone.add(second)
        // The second source's Keychain item holds only a guide override: an item, but no Xtream password.
        try await phone.secrets.setSourceSecrets(
            SourceSecrets(guideOverrideURL: URL(string: "http://guide.example.com/epg.xml")), for: b)
        await phone.startSync()
        await phone.active()
        #expect(await gates(phone, [a, b]) == [true, false])
    }

    /// The persisted shape the owner's phone is in: pairs known, binding config set, NO credential ever bound.
    private func writeStuckState(_ phone: SyncTestDevice, ids: [SourceID]) async throws {
        phone.coordinator.stop()
        await phone.coordinator.waitForRefreshes()
        for _ in 0..<80 { await Task.yield() }  // the old process has nothing left that could rewrite the file
        var state = await phone.coordinator.service.state
        var binding = CredentialBinding()
        for id in ids {
            let pair = try #require(state.configPairs[id])
            binding.setConfig(pair.revision, for: id)
        }
        state.binding = binding
        state.appliedStamps = [:]
        state.localIntentStamps = [:]
        state.uploadedSources = []
        try SyncCoding.encode(state).write(to: phone.root.appending(path: "sync-secrets.json"), options: .atomic)
    }

    /// A source already stuck never-bound has lost the history that proved its password belongs to the pair, so it is
    /// NOT healed by presence alone: it stays gated until a matching synced record arrives or the user validates it.
    @Test func anAlreadyStuckSourceStaysGatedUntilTheUserValidatesAndTheWarningFollowsTheVerdict() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        try await writeStuckState(phone, ids: ids)
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)  // only local state can speak
        #expect(await gates(relaunched, ids) == [false, false])
        #expect(relaunched.coordinator.awaitingCredentials == Set(ids))
        let callsBefore = await relaunched.loading.channelCalls
        // The writer: a refresh of a gated source sets the warning (and never reaches the provider).
        await relaunched.sources.refresh(ids[0], force: true)
        await relaunched.sources.waitForRefresh(ids[0])
        #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == .credentialsMissing)
        let callsAfter = await relaunched.loading.channelCalls
        #expect(callsAfter == callsBefore)
        // Explicit validation (re-entering the password through the real edit path) rebinds exactly that source...
        var draft = try #require(await relaunched.sources.draft(for: ids[0]))
        draft.xtreamPassword = "pw-re-entered"
        try await relaunched.sources.update(ids[0], with: draft)
        await relaunched.coordinator.waitForRefreshes()
        #expect(await gates(relaunched, ids) == [true, false])
        // ...and the clearer: a refresh that reaches the provider removes the warning; the sibling keeps showing it.
        await relaunched.sources.refresh(ids[0], force: true)
        await relaunched.sources.waitForRefresh(ids[0])
        #expect(relaunched.sources.statuses[ids[0]]?.channelsProblem == nil)
        await relaunched.sources.refresh(ids[1], force: true)
        await relaunched.sources.waitForRefresh(ids[1])
        #expect(relaunched.sources.statuses[ids[1]]?.channelsProblem == .credentialsMissing)
    }

    /// The owner's actual recovery path: a gated source, Edit Source, the SAME password typed, Save. It must validate
    /// (a provider request), bind, and publish the credentials, although nothing in the form differs from what is stored.
    @Test func reEnteringTheSamePasswordOnAGatedSourceValidatesBindsAndUploads() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        try await writeStuckState(phone, ids: ids)
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)  // only local state can speak
        #expect(await gates(relaunched, ids) == [false, false])
        relaunched.transport.setCondition(.available)  // CloudKit comes back before the user acts
        let providerCallsBefore = await relaunched.loading.channelCalls
        let saves = relaunched.transport.saveCount
        var draft = try #require(await relaunched.sources.draft(for: ids[0]))
        #expect(draft.xtreamPassword.isEmpty)  // the form never shows the stored password
        draft.xtreamPassword = "pw-secret-1"  // exactly the password already in the Keychain
        try await relaunched.sources.update(ids[0], with: draft)
        await relaunched.coordinator.waitForRefreshes()
        let providerCallsAfter = await relaunched.loading.channelCalls
        #expect(providerCallsAfter > providerCallsBefore)  // validated (a live provider request)
        #expect(await gates(relaunched, ids) == [true, false])  // bound; the sibling the user did not touch stays gated
        #expect(await eventually { relaunched.transport.saveCount > saves })  // published
        #expect(await eventually { (try? await relaunched.transport.fetch(ids[0]))?.payload?.secrets.xtreamPassword == "pw-secret-1" })
        await relaunched.coordinator.secretsCycle()  // recomputes who is still waiting
        #expect(!relaunched.coordinator.awaitingCredentials.contains(ids[0]))  // the validated source no longer waits
    }

    /// Saving WITHOUT retyping the password never turns a gated source into a validated one (nothing is sent).
    @Test func savingAGatedSourceWithABlankPasswordDoesNotValidateOrBind() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        try await writeStuckState(phone, ids: ids)
        let relaunched = await relaunch(phone, cloud, secrets, cloudKitOffline: true)
        let providerCallsBefore = await relaunched.loading.channelCalls
        var draft = try #require(await relaunched.sources.draft(for: ids[0]))
        draft.name = "Renamed"  // only the name; the password field stays blank
        try await relaunched.sources.update(ids[0], with: draft)
        await relaunched.coordinator.waitForRefreshes()
        #expect(await relaunched.loading.channelCalls == providerCallsBefore)
        #expect(await gates(relaunched, ids) == [false, false])
    }

    @Test func aSourceThatArrivesBySyncWithoutLocalCredentialsStaysBlockedUntilCredentialsArrive() async throws {
        let (_, _, cloud, secrets, ids, _) = try await legacyPhone()
        let arriving = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        arriving.transport.setCondition(.offline)  // no credentials can arrive
        await arriving.launch()
        #expect(await eventually { Set(arriving.sources.sources.map(\.id)) == Set(ids) })
        #expect(await gates(arriving, ids) == [false, false])  // no credentials here: the first pair is NOT bound
        #expect(await eventually { arriving.coordinator.awaitingCredentials == Set(ids) })
    }

    /// A pair that changed AFTER binding must block until matching credentials arrive. The receiver is first proven
    /// BOUND (a credential revision exists and the password was applied), so "may request" is not just "untracked".
    @Test func aConnectionChangedAfterBindingStillBlocksUntilMatchingCredentialsArrive() async throws {
        let (phone, _, cloud, secrets, ids, _) = try await legacyPhone()
        #expect(await eventually { (try? await phone.transport.fetch(ids[0])) != nil })
        let receiver = SyncTestDevice(
            cloud: cloud, secretsCloud: secrets, synthesizesInitialSync: false, prefilledSilently: true)
        await receiver.launch()
        #expect(await eventually { await receiver.password(of: ids[0]) == "pw-secret-1" })
        #expect(await eventually { await receiver.coordinator.service.mayRequest(sourceID: ids[0]) })
        let before = await receiver.coordinator.service.state.binding
        #expect(before.credential[ids[0]] != nil)  // really bound, with a revision
        #expect(before.credential[ids[0]] == before.config[ids[0]])
        // The phone moves the server but its new credentials never reach CloudKit.
        phone.transport.setCondition(.offline)
        var draft = try #require(await phone.sources.draft(for: ids[0]))
        draft.xtreamServer = "moved.example.com:8080"
        try await phone.sources.update(ids[0], with: draft)
        await phone.coordinator.flushNow()
        cloud.deliverPending()
        #expect(await eventually { await receiver.coordinator.service.mayRequest(sourceID: ids[0]) == false })
        let after = await receiver.coordinator.service.state.binding
        #expect(after.credential[ids[0]] == before.credential[ids[0]])  // the OLD revision is still what is bound
        #expect(after.config[ids[0]] != before.config[ids[0]])  // the connection moved on
    }
}
