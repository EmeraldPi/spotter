import Foundation
import SpotterModels
import Testing

@testable import CloudSync

struct SyncLocalStateTests {
    private static func tempFile() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "spotter-sync-state-\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: "sync.json")
    }

    private static func makeStore(
        file: URL = tempFile(), flag: any SyncEnabledFlagStoring = InMemorySyncEnabledFlag()
    ) -> (store: SyncLocalStateStore, file: URL) {
        (SyncLocalStateStore(fileURL: file, flag: flag), file)
    }

    private static func rawJSON(_ file: URL) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    }

    private static func write(_ json: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: file)
    }

    private static let sourceID = SourceID(rawValue: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)

    private static func populated(device: DeviceID = .new()) -> SyncLocalState {
        var state = SyncLocalState(device: device)
        state.lastStamp = SyncStamp(millis: 1_700_000_000_000, counter: 3, device: device)
        state.accountFingerprint = Data(repeating: 7, count: 32)
        state.documents = [SyncKeys.preferences: Data("doc".utf8)]
        state.bases = [SyncKeys.sources: Data("base".utf8)]
        state.conflicts = [
            SyncConflict(
                sourceID: sourceID, field: .name, kept: "A", other: "B", detectedAt: Date(timeIntervalSince1970: 1_700_000_000))
        ]
        state.keychainMigrated = true
        state.lastSyncedAt = Date(timeIntervalSince1970: 1_700_000_100)
        state.problem = .quotaExceeded
        return state
    }

    // MARK: Fresh and round trip

    @Test func missingFileAndMissingFlagYieldsFreshDeviceAndDefaultOn() async {
        let (store, file) = Self.makeStore()
        let first = await store.load()
        #expect(!FileManager.default.fileExists(atPath: file.path))  // load is a pure read
        try? await store.save(first.state)
        let second = await store.load()
        #expect(first.state.isEnabled)
        #expect(first.consent == .enabled)
        #expect(first.state.lastStamp == nil)
        #expect(first.state.documents.isEmpty && first.state.bases.isEmpty && first.state.conflicts.isEmpty)
        #expect(first.state.device == second.state.device)
    }

    @Test func roundTripsEveryField() async throws {
        let (store, _) = Self.makeStore()
        let state = Self.populated()
        try await store.save(state)
        let loaded = await store.load()
        #expect(loaded.state == state)
        #expect(loaded.consent == .enabled)
    }

    @Test func savedDeviceIDSurvivesReload() async throws {
        let (store, _) = Self.makeStore()
        let state = Self.populated()
        try await store.save(state)
        #expect(await store.load().state.device == state.device)
    }

    // MARK: Damaged fields

    @Test func damagedFieldsFallBackIndividually() async throws {
        let (store, file) = Self.makeStore()
        let device = DeviceID.new()
        let goodConflict = """
            {"sourceID":"\(Self.sourceID.rawValue.uuidString)","field":"name","kept":"A","other":"B","detectedAt":"2026-01-01T00:00:00.000Z"}
            """
        try Self.write(
            """
            {"device":"\(device.rawValue.uuidString)","isEnabled":"banana","lastStamp":{"millis":"x"},
             "accountFingerprint":5,"documents":[1,2],"bases":{"k":"!!!"},
             "conflicts":[\(goodConflict),{"nope":true}],"keychainMigrated":"yes",
             "lastSyncedAt":"not a date","problem":"weird"}
            """, to: file)
        let loaded = await store.load()
        #expect(loaded.state.device == device)  // the intact field survives
        #expect(loaded.state.isEnabled)
        #expect(loaded.state.lastStamp == nil)
        #expect(loaded.state.accountFingerprint == nil)
        #expect(loaded.state.documents.isEmpty)
        #expect(loaded.state.bases.isEmpty)
        #expect(loaded.state.conflicts.map(\.kept) == ["A"])  // the corrupt row alone is skipped
        #expect(!loaded.state.keychainMigrated)
        #expect(loaded.state.lastSyncedAt == nil)
        #expect(loaded.state.problem == nil)
    }

    @Test func damagedDeviceGetsAFreshOneAndOthersSurvive() async throws {
        let (store, file) = Self.makeStore()
        try Self.write(#"{"device":"not-a-uuid","keychainMigrated":true}"#, to: file)
        let loaded = await store.load()
        #expect(loaded.state.keychainMigrated)
        #expect(loaded.state.isEnabled)
    }

    @Test func aFileThatIsNotJSONFallsBackToFresh() async throws {
        let (store, file) = Self.makeStore()
        try Self.write("\u{0}garbage", to: file)
        let loaded = await store.load()
        #expect(loaded.state.isEnabled)
        #expect(loaded.state.documents.isEmpty)
    }

    // MARK: Flag authority

    @Test func flagOffBeatsJsonOnAndTheNextSaveCorrectsTheMirror() async throws {
        let flag = InMemorySyncEnabledFlag(value: false)
        let (store, file) = Self.makeStore(flag: flag)
        try Self.write(#"{"isEnabled":true,"keychainMigrated":true}"#, to: file)
        let loaded = await store.load()
        #expect(!loaded.state.isEnabled)
        #expect(loaded.consent == .disabled)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == true)  // load wrote nothing
        try await store.save(loaded.state)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)  // the save is the sole writer
        #expect(await flag.value == false)
    }

    @Test func flagOnBeatsJsonOffAndTheNextSaveCorrectsTheMirror() async throws {
        let flag = InMemorySyncEnabledFlag(value: true)
        let (store, file) = Self.makeStore(flag: flag)
        try Self.write(#"{"isEnabled":false}"#, to: file)
        let loaded = await store.load()
        #expect(loaded.state.isEnabled)
        #expect(loaded.consent == .enabled)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)  // load wrote nothing
        try await store.save(loaded.state)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == true)
    }

    @Test func purgedSyncJsonWithFlagOffStaysOff() async {
        // tvOS Caches purge: the file is gone, the Keychain flag is not.
        let flag = InMemorySyncEnabledFlag(value: false)
        let (store, _) = Self.makeStore(flag: flag)
        let loaded = await store.load()
        #expect(!loaded.state.isEnabled)
        #expect(loaded.consent == .disabled)
    }

    @Test func missingFlagAndMissingFileMeansOn() async {
        let (store, _) = Self.makeStore(flag: InMemorySyncEnabledFlag(value: nil))
        let loaded = await store.load()
        #expect(loaded.consent == .enabled)
    }

    @Test func missingFlagWithAnExplicitOffMirrorKeepsOffAndOnlyASaveHealsTheFlag() async throws {
        let flag = InMemorySyncEnabledFlag(value: nil)
        let (store, file) = Self.makeStore(flag: flag)
        try Self.write(#"{"isEnabled":false}"#, to: file)
        let loaded = await store.load()
        #expect(loaded.consent == .disabled)
        #expect(await flag.value == nil)  // load never creates the flag
        try await store.save(loaded.state)
        #expect(await flag.value == false)
    }

    @Test func loadWithNoFlagAndNoMirrorWritesNothingAndDerivesOn() async {
        let flag = InMemorySyncEnabledFlag(value: nil)
        let (store, file) = Self.makeStore(flag: flag)
        let loaded = await store.load()
        #expect(loaded.consent == .enabled && loaded.state.isEnabled)
        #expect(await flag.value == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aFreshInstallPersistsDefaultOnOnTheFirstSave() async throws {
        let flag = InMemorySyncEnabledFlag(value: nil)
        let (store, file) = Self.makeStore(flag: flag)
        try await store.save(await store.load().state)
        #expect(await flag.value == true)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == true)
    }

    @Test func setEnabledOffPersistsFlagAndMirrorOff() async throws {
        let flag = InMemorySyncEnabledFlag(value: nil)
        let (store, file) = Self.makeStore(flag: flag)
        _ = try await store.setEnabled(false, in: await store.load().state)
        #expect(await flag.value == false)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)
        #expect(await store.load().consent == .disabled)
    }

    @Test func unreadableFlagHoldsSyncAndNeverDefaultsOn() async throws {
        let flag = InMemorySyncEnabledFlag(value: nil)
        await flag.setReadFails(true)
        let (store, file) = Self.makeStore(flag: flag)
        let loaded = await store.load()
        #expect(loaded.consent == .held)
        #expect(!FileManager.default.fileExists(atPath: file.path))  // nothing was written on a guess
    }

    @Test func unreadableFlagDoesNotCorrectTheMirror() async throws {
        let flag = InMemorySyncEnabledFlag(value: true)
        let (store, file) = Self.makeStore(flag: flag)
        try Self.write(#"{"isEnabled":false}"#, to: file)  // a disagreeing mirror (save can no longer create one)
        await flag.setReadFails(true)
        let loaded = await store.load()
        #expect(loaded.consent == .held)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)
    }

    // MARK: Writing the toggle

    @Test func setEnabledWritesTheFlagBeforeTheFile() async throws {
        let file = Self.tempFile()
        let flag = FileProbingFlag(file: file)
        let (store, _) = Self.makeStore(file: file, flag: flag)
        let state = await store.load().state
        try await store.save(state)  // seeds a mirror that says ON
        let updated = try await store.setEnabled(false, in: state)
        #expect(await flag.mirrorAtWrite == true)  // the file still said ON when the flag was written
        #expect(await flag.value == false)
        #expect(!updated.isEnabled)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)
    }

    @Test func flagWriteFailureMeansTheToggleIsNotApplied() async throws {
        let flag = InMemorySyncEnabledFlag(value: true)
        let (store, file) = Self.makeStore(flag: flag)
        let state = await store.load().state
        try await store.save(state)
        let before = try Data(contentsOf: file)
        await flag.setWriteFails(true)
        await #expect(throws: SyncConsentError.flagNotWritable) {
            _ = try await store.setEnabled(false, in: state)
        }
        #expect(await flag.value == true)
        #expect(try Data(contentsOf: file) == before)
        #expect(await store.load().consent == .enabled)
    }

    @Test func mirrorWriteFailureStillAppliesTheToggleBecauseTheFlagIsAuthoritative() async throws {
        let blocker = FileManager.default.temporaryDirectory.appending(path: "spotter-blocker-\(UUID().uuidString)")
        try Data("x".utf8).write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        let flag = InMemorySyncEnabledFlag(value: nil)
        let (store, _) = Self.makeStore(file: blocker.appending(path: "sync.json"), flag: flag)  // parent is a file
        let state = await store.load().state
        let updated = try await store.setEnabled(false, in: state)
        #expect(!updated.isEnabled)
        #expect(await flag.value == false)
        #expect(await store.load().consent == .disabled)
    }

    // MARK: Consent-safe saves

    @Test func aStaleSaveAfterANewerOffNeverFlipsConsentBack() async throws {
        let flag = InMemorySyncEnabledFlag()
        let (store, file) = Self.makeStore(flag: flag)
        let stale = await store.load().state  // ON
        _ = try await store.setEnabled(false, in: stale)
        var bookkeeping = stale
        bookkeeping.keychainMigrated = true
        try await store.save(bookkeeping)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)  // before any load can heal it
        let loaded = await store.load()
        #expect(loaded.consent == .disabled)
        #expect(loaded.state.keychainMigrated)  // bookkeeping still saved
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)
    }

    @Test func aStaleSaveAfterANewerOnNeverFlipsConsentBack() async throws {
        let flag = InMemorySyncEnabledFlag(value: false)
        let (store, file) = Self.makeStore(flag: flag)
        let stale = await store.load().state  // OFF
        _ = try await store.setEnabled(true, in: stale)
        try await store.save(stale)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == true)  // before any load can heal it
        #expect(await store.load().consent == .enabled)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == true)
    }

    @Test func aStaleOnSnapshotAfterAnOffToggleAndMirrorPurgeKeepsOff() async throws {
        let flag = InMemorySyncEnabledFlag()
        let (store, file) = Self.makeStore(flag: flag)
        let stale = await store.load().state  // ON snapshot
        _ = try await store.setEnabled(false, in: stale)
        try FileManager.default.removeItem(at: file)  // tvOS Caches purge
        var bookkeeping = stale
        bookkeeping.keychainMigrated = true
        try await store.save(bookkeeping)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)
        #expect(await flag.value == false)
        #expect(await store.load().consent == .disabled)
    }

    @Test func aStaleOffSnapshotAfterAnOnToggleAndMirrorPurgeDoesNotDowngrade() async throws {
        let flag = InMemorySyncEnabledFlag(value: false)
        let (store, file) = Self.makeStore(flag: flag)
        let stale = await store.load().state  // OFF snapshot
        _ = try await store.setEnabled(true, in: stale)
        try FileManager.default.removeItem(at: file)
        try await store.save(stale)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == true)
        #expect(await flag.value == true)
    }

    @Test func withAnUnreadableFlagSaveKeepsTheReadableMirror() async throws {
        let flag = InMemorySyncEnabledFlag(value: false)
        let (store, file) = Self.makeStore(flag: flag)
        let state = await store.load().state
        try await store.save(state)  // mirror OFF (from the flag)
        await flag.setReadFails(true)
        var stale = state
        stale.isEnabled = true  // caller snapshot says ON
        try await store.save(stale)
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == false)
    }

    @Test func aMissingFlagRepairLosesToAnExplicitWriteThatLandsFirst() async throws {
        let inner = InMemorySyncEnabledFlag(value: nil)
        let (store, file) = Self.makeStore(
            flag: RacingFlag(inner: inner, afterFirstRead: { try? await inner.write(true) }))
        try Self.write(#"{"isEnabled":false}"#, to: file)  // explicit OFF mirror, flag missing
        try await store.save(SyncLocalState())
        #expect(await store.load().consent == .enabled)
        #expect(await inner.value == true)  // the repair did not overwrite the newer ON
        #expect(try Self.rawJSON(file)["isEnabled"] as? Bool == true)
    }

    // MARK: Wire safety

    @Test func encodedStateHasOnlyTheAllowlistedTopLevelKeys() async throws {
        let (store, file) = Self.makeStore()
        try await store.save(Self.populated())
        let keys = Set(try Self.rawJSON(file).keys)
        #expect(
            keys == [
                "device", "isEnabled", "lastStamp", "accountFingerprint", "documents", "bases", "conflicts",
                "keychainMigrated", "lastSyncedAt", "problem",
            ])
        let text = String(decoding: try Data(contentsOf: file), as: UTF8.self).lowercased()
        for forbidden in ["password", "token", "secret", "sync-enabled", "xtreampassword", "m3uurl"] {
            #expect(!text.contains(forbidden), "sync.json must not mention \(forbidden)")
        }
    }

    // MARK: Credential canary

    @Test func credentialCanariesNeverReachTheEncodedStateOrAnyDecodedPayload() async throws {
        let device = DeviceID.new()
        let stamp = SyncStamp(millis: 1_700_000_000_000, counter: 0, device: device)
        let canaries = ["CANARYPASS", "CANARYTOKEN", "CANARYFRAG", "canary@mail.example", "canaryuser", "/panel", "get.php"]
        let xtream = Source(
            id: SourceID.new(), name: "Panel", kind: .xtream,
            xtreamServer: URL(string: "http://canaryuser:CANARYPASS@host.example:8080/panel/get.php?password=CANARYPASS&token=CANARYTOKEN#CANARYFRAG"),
            xtreamUsername: "canary@mail.example", hasGuideOverride: true, addedAt: Date(timeIntervalSince1970: 1_700_000_000))
        let urlNamed = Source(
            id: SourceID.new(), name: "http://canaryuser:CANARYPASS@evil.example/x?token=CANARYTOKEN", kind: .m3u,
            addedAt: Date(timeIntervalSince1970: 1_700_000_001))
        let document = SourcesSyncDocument.seeded(from: [xtream, urlNamed], stamp: stamp)
        let bytes = try SyncCoding.encode(SyncEnvelope(writer: device, body: document))

        var state = SyncLocalState(device: device)
        state.documents = [SyncKeys.sources: bytes]
        state.bases = [SyncKeys.sources: bytes]
        state.conflicts = [
            SyncConflict(
                sourceID: xtream.id, field: .xtreamServer, kept: SyncConflict.displayServer(xtream.xtreamServer),
                other: SyncConflict.displayServer(URL(string: "http://canaryuser:CANARYPASS@other.example/panel?token=CANARYTOKEN")),
                detectedAt: Date(timeIntervalSince1970: 1_700_000_002)),
            SyncConflict(
                sourceID: xtream.id, field: .xtreamUsername, kept: SyncConflict.displayText("canary@mail.example"),
                other: SyncConflict.displayText(urlNamed.name), detectedAt: Date(timeIntervalSince1970: 1_700_000_003)),
        ]
        let (store, file) = Self.makeStore()
        try await store.save(state)

        // The persisted file as text, and every Base64-decoded document and base body.
        var payloads = [String(decoding: try Data(contentsOf: file), as: UTF8.self)]
        let root = try Self.rawJSON(file)
        for field in ["documents", "bases"] {
            let map = try #require(root[field] as? [String: String])
            for value in map.values {
                payloads.append(String(decoding: try #require(Data(base64Encoded: value)), as: UTF8.self))
            }
        }
        // The decoded document, re-encoded through the normal serializer.
        guard case .readable(let envelope) = SyncEnvelope<SourcesSyncDocument>.read(bytes) else {
            Issue.record("document did not decode")
            return
        }
        payloads.append(String(decoding: try SyncCoding.encode(envelope), as: UTF8.self))

        #expect(payloads.count == 4)
        for payload in payloads {
            for canary in canaries {
                #expect(!payload.contains(canary), "payload leaked \(canary)")
            }
        }
        // Positive control: the allowed origin and the flag-only guide override do travel.
        #expect(payloads[1].contains("host.example"))
        #expect(payloads[1].contains("8080"))
    }
}

/// Reads through to `inner`, running `afterFirstRead` once right after the first read (a concurrent writer).
actor RacingFlag: SyncEnabledFlagStoring {
    private let inner: InMemorySyncEnabledFlag
    private let afterFirstRead: @Sendable () async -> Void
    private var raced = false

    init(inner: InMemorySyncEnabledFlag, afterFirstRead: @escaping @Sendable () async -> Void) {
        self.inner = inner
        self.afterFirstRead = afterFirstRead
    }

    func read() async throws -> Bool? {
        let value = try await inner.read()
        if !raced {
            raced = true
            await afterFirstRead()
        }
        return value
    }

    func write(_ enabled: Bool) async throws { try await inner.write(enabled) }
    func writeIfMissing(_ enabled: Bool) async throws -> Bool { try await inner.writeIfMissing(enabled) }
}


/// Records what the `sync.json` mirror said at the moment the flag was written.
actor FileProbingFlag: SyncEnabledFlagStoring {
    private let file: URL
    private(set) var value: Bool?
    private(set) var mirrorAtWrite: Bool?

    init(file: URL) { self.file = file }

    func read() async throws -> Bool? { value }

    func writeIfMissing(_ enabled: Bool) async throws -> Bool {
        if let value { return value }
        try await write(enabled)
        return enabled
    }

    func write(_ enabled: Bool) async throws {
        let json = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        mirrorAtWrite = json?["isEnabled"] as? Bool
        value = enabled
    }
}
