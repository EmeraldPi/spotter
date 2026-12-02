# iCloud Sync Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sync Spotter's non-secret state (preferences, source-list metadata, match overrides) across iPhone, iPad and Apple TV via `NSUbiquitousKeyValueStore`, sync source secrets via iCloud Keychain where the platform delivers them (iPhone↔iPad), and use the cloud copy as the safety net for the tvOS Caches purge — without ever putting secrets in KVS or caches/statuses in the cloud.

**Architecture:** A new Foundation-only package target `CloudSync` (no UIKit, no `#if os(` branches) holds stamped sync documents, pure merge functions, a fakeable `KeyValueSyncStoring` seam (in-memory shared cloud for tests) plus the single real `NSUbiquitousKeyValueStore` adapter, a fakeable CloudKit secrets transport (`SecretsTransport` seam: in-memory fake + real `CKDatabase` adapter, one record per source in the private DB), and a `SyncEngine` that pulls, merges, computes store effects and pushes. `Storage` gains an allowlisted KVS wire projection, a Keychain sync policy with a one-time restart-safe migration (iPhone↔iPad convenience path), and a config↔credential binding revision. The app layer adds one `@MainActor @Observable SyncCoordinator` wired identically in `SpotterApp` and `SpotterTVApp`, connecting the engine to `PreferencesStore` / `SourcesStore` / `MatchStore` through narrow `applySynced…` / `onLocalChange` hooks. Per-device sync state lives in `sync.json` under `StorageLocation`'s persistent base with purge-safe consent semantics. TV receives secrets from CloudKit private DB into its local Keychain (D1); manual TV entry is last-resort fallback only.

**Tech Stack:** Swift 6.4 (Swift 6 mode, strict concurrency), Foundation `NSUbiquitousKeyValueStore` (non-secret metadata), CloudKit private database (secrets transport — the only Apple transport that delivers third-party credentials to tvOS; cf. UHF precedent), Security framework (local Keychain store on each device), SwiftUI, Swift Testing, XCUITest for tvOS settings flows only.

**Spec:** `docs/superpowers/specs/2026-12-01-icloud-sync-design.md` (Task 0 writes it from this plan + the decisions below; executors read both). Prior art: `docs/superpowers/specs/2026-11-23-spotter-tvos-design.md` §2 (iCloud on the later list), `AGENTS.md` Hard rules + tvOS storage-base decision (2026-12-01).

## Global Constraints

1. **What may sync.** Preferences (favorites, hidden leagues, league order, appearance, both refresh intervals); source metadata ONLY as the allowlisted projection (`id`, `name`, `kind`, `xtreamServer` host + scheme + port + base-path, `xtreamUsername` unless it is an email, `hasGuideOverride` flag only, `isEnabled`, `addedAt`, order); `MatchOverrides` (pins as `(networkKey, sourceID) → channelID`, exclusions as keys with `createdAt`). Source secrets travel ONLY through the secrets transports — CloudKit private-DB encrypted records (all platforms; the only path to tvOS) and iCloud Keychain (iPhone↔iPad convenience) — never KVS. **D1 (decided 2026-12-01) explicitly overrides this constraint's original Keychain-only wording.** These NEVER sync: `SourceStatus` and all refresh timestamps/problems/counts, `pendingDeletions`, channel/guide caches, schedule cache, the `cache-key` Keychain item (per-install by design), sync toggle, device ID as a setting (the random per-install `DeviceID` UUID is not personal data and travels ONLY as the writer identifier inside stamps and envelopes — nothing else about it syncs), merge bases, `sync.json` itself.
2. **Wire safety.** KVS payloads are built by a projection function with a key allowlist, asserted by test on the actual encoded bytes. Credential-bearing shapes are rejected at the projection boundary: any URL with userinfo, any password/token/query item, any email-shaped username, any URL-shaped `tvg-id`/override identifier goes to Keychain-or-dropped, never KVS — including inside conflict display strings (host only), `sync.json`, logs and diagnostics.
3. **Deletion needs a tombstone.** Absence is never deletion (fresh install, purge, unreadable file, schema-skipped key). Only an explicit tombstone deletes. First join unions by ID.
4. **Config↔credential binding.** No provider request is issued while a source's synced metadata revision and its local credential revision disagree (metadata-first, secret-first, concurrent edit, delete/re-add, account change, late arrival). Awaiting-credentials sources show `.credentialsMissing`-style "needs login" state, never an error, and are retried on `.active` and on every remote change.
5. **Best-effort KVS, stated.** KVS is last-writer-wins per key with no server commit ack; two offline writers can lose an intermediate value for a third device. The plan's guarantee is: nothing is ever deleted without a tombstone, nothing secret ever leaves via KVS, and replicas converge when every write is eventually delivered. Budget: 1 MB total, 1 MB per value, 1024 keys, 128 UTF-16 units per key (tombstones + conflicts included).
6. **No new third-party dependencies.** `CloudSync` is first-party. KVS + CloudKit private DB + iCloud Keychain are Apple system traffic. CloudKit is used for secrets transport ONLY (one record per source, Data field, private DB — never public/shared DB); non-secret metadata stays in KVS.
7. **`SpotterKit` imports no UIKit. No `UserDefaults`** (would add a CA92.1 manifest reason). Local sync state is a JSON file via `JSONFileStore`.
8. **Conflicts are never alerts.** Quiet Settings rows only (iOS + tvOS), with accessibility actions mirroring the buttons.
9. **Demo / unit-test host never touches iCloud or the real Keychain.** `-SpotterDemoContent` / `-SpotterUnitTestHost` get the in-memory cloud + fake Keychain backend; `NSUbiquitousKeyValueStore.default` is never instantiated there. DEBUG `-SpotterSyncDemo` is compiled out of Release and checked by `release-check.sh`.
10. **Unit tests use no live iCloud, Keychain or network.** Package tests use the in-memory cloud + fake backend; hosted tests use temp files + `InMemorySecretStore`.
11. **One type per file, folders by feature. Commit after each task** with a conventional message; update AGENTS.md Status/Decision log/Gotchas in the same commit as the behavior.
12. **Never merge into or push `main`** without the owner's explicit order (every push ships TestFlight via Xcode Cloud). Work on branch `icloud-sync` in its own worktree off `main`.

## Owner decisions required before Task 7 (blocking per plan review)

- **D1 — TV credentials (reviewer B1, revised per owner 2026-12-01: no retyping on TV; UHF precedent).** tvOS never syncs third-party `kSecAttrSynchronizable` items (verified against Apple docs 2026-12-01), so iCloud Keychain CANNOT deliver to the TV. Decision: secrets travel via **CloudKit private database** (one record per source, `SourceSecrets` encoded as Data, private DB of the same `com.emeraldpi.spotter` container on all three platforms). KVS carries metadata only and stays secret-free. Each device keeps its Keychain as the local store: iOS writes Keychain → mirrors to CloudKit; TV reads CloudKit → writes its local Keychain, then behaves identically (auto re-download, no duplicate source, no request before credentials exist). iCloud Keychain sync for `source.*` items stays ON for iPhone↔iPad convenience but is NOT the TV path. Manual credential entry on TV is kept ONLY as a last-resort fallback. New requirements from this: CloudKit capability + container on all three targets (Task 10), CloudKit transport + conflict/loss semantics for secrets records (Task 7), privacy text covering credentials in the user's own iCloud (D2).
- **D2 — Privacy + default (reviewer B2; DECIDED 2026-12-01: default ON).** Current `PRIVACY.md` says preferences/source lists/secrets stay on-device; sync (even to the user's own iCloud) contradicts that until the policy is updated. Owner decision: sync ships ON when iCloud is reachable. `PRIVACY.md` + App Store disclosure update ships in the SAME release (Task 0/10), before any synced byte leaves the device. Turning sync OFF keeps local data, stops KVS reads/writes, and leaves already-synced cloud copies in place (stated in UI).
- **D3 — Toggle-off deletes (reviewer B3/R3; DECIDED 2026-12-01: local only).** With sync OFF, deleting a source deletes the local metadata AND the local Keychain item only; nothing is uploaded or queued, so other devices keep working. With sync ON, delete propagates globally (metadata tombstone via KVS + secret record tombstone via CloudKit).
- **D4 — Account switch (reviewer B4/R4; DECIDED 2026-12-01: pull-only, hold push).** On `AccountChange`/changed `ubiquityIdentityToken`, drop merge bases, fence all queued pushes to the old account, pull-only from the new account, and do NOT push local state until the next explicit local edit (prevents copying account A's library into account B's iCloud).
- **D5 — Conflict-row scope (reviewer R2; DECIDED 2026-12-01: connection fields only).** Conflict rows only for connection-defining fields of one source (`name`, `kind`, `xtreamServer`, `xtreamUsername`) when both sides changed them since the shared base. Everything else (enabled, order, appearance, intervals, favorites/hidden/order lists, pins) resolves by quiet LWW/union with no row.
- **D6 — Clock (reviewer R1; DECIDED 2026-12-01: accept skew).** Hybrid stamp `(physical ms, counter, deviceID)`, monotonic per device, lexicographic order; wall-clock skew can still pick the "older" edit — accepted best-effort risk, no NTP/custom clock.

Assumptions if an answer is missing at task start: D1/D2/D3/D4/D5/D6 as proposed above; R6 tombstone retention 90 days with 30-day compaction under quota pressure; R5 no content-based dedupe of independently added duplicate providers.

## Review Focus

- KVS-delivered metadata referencing a source whose credentials have not arrived (or were deleted elsewhere): the row shows "needs login", issues no request, retries on `.active`/remote-change. Test pins metadata-first, secret-first and never-arrives.
- A renamed M3U URL / Xtream server edit racing its password: no request carries the old password to the new server. Test pins the binding gate.
- Two offline devices replacing the same KVS key, third device sees only the winner, loser never returns: no resurrection, no secret write, bases stay consistent. Test pins the best-effort boundary.
- Purge/total-loss shapes on TV (index-only, cache-only, ledger-only, total): restore is union, never deletion; consent OFF survives a purge (see Task 5). Test pins each shape.
- Quota rejection and newer-schema keys: payloads stay byte-identical, availability shows paused/needs-update, no partial write. Test pins idempotence.

---

### Task 0: Design record, branch, entitlements preflight (docs only)

**Files:**
- Create: `docs/superpowers/specs/2026-12-01-icloud-sync-design.md`, `docs/superpowers/plans/2026-12-01-icloud-sync.md` (this file).
- Modify: `AGENTS.md` (Status row "iCloud sync — planned", no Decision-log behavior entries yet).

**Interfaces:** Produces the spec all later tasks cite: confirmed decisions + D1–D6 resolutions, KVS key/quota table (Task 1), per-domain merge rules (Tasks 2–4), wire allowlist (Task 1/3), privacy text (D2), owner device checklist (Task 10).

- [ ] **Step 1: Create worktree + branch.** `git worktree add .worktrees/icloud-sync -b icloud-sync main`.
- [ ] **Step 2: Write the design record** with decisions word-for-word, D1–D6 with owner resolutions, key table, merge rules, wire allowlist.
- [ ] **Step 3: Record owner preflight actions** (agents cannot do these): (a) enable iCloud Key-value storage + CloudKit container `iCloud.com.emeraldpi.spotter` (private DB only) on App ID `com.emeraldpi.spotter` — Xcode Cloud managed profiles fail to sign until this is done; (b) answer D1–D6 (D1 resolved 2026-12-01: CloudKit private-DB secrets transport, no TV retyping); (c) same-account device checks incl. TV secrets arrival (Task 10).
- [ ] **Step 4: Commit.** `git add docs/superpowers/specs/2026-12-01-icloud-sync-design.md docs/superpowers/plans/2026-12-01-icloud-sync.md AGENTS.md && git commit -m "docs: iCloud sync design record and plan"`

### Task 1: CloudSync target, stamps, CRDT primitives, wire envelope + budget

**Files:**
- Modify: `SpotterKit/Package.swift` (product `CloudSync`; target `CloudSync` deps `["SpotterModels"]`; test target `CloudSyncTests`).
- Create in `SpotterKit/Sources/CloudSync/`: `SyncStamp.swift`, `HybridClock.swift`, `DeviceID.swift`, `LWWRegister.swift`, `LWWElementSet.swift`, `Tombstone.swift`, `SyncEnvelope.swift`, `SyncSchema.swift`, `SyncKeys.swift`, `SyncBudget.swift`, `SyncCoding.swift`.
- Test: `SpotterKit/Tests/CloudSyncTests/StampTests.swift`, `RegisterTests.swift`, `ElementSetTests.swift`, `EnvelopeTests.swift`.

**Interfaces:**
- Consumes: nothing (Foundation only + `SpotterModels` types as generic params).
- Produces:
```swift
public struct DeviceID: RawRepresentable, Codable, Hashable, Sendable // rawValue: UUID; static func new() -> DeviceID
public struct SyncStamp: Codable, Hashable, Sendable, Comparable // millis: Int64, counter: UInt32, device: DeviceID; lexicographic order
public struct HybridClock: Sendable // init(device:last:); mutating func tick(now: Date) -> SyncStamp; mutating func observe(_:) — never issues below seen
public struct LWWRegister<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable // value, stamp; merged(with:)
public struct LWWElementSet<Key: Codable & Hashable & Sendable, Element: Codable & Sendable & Equatable> // insert(_:for:at:), remove(_:at:), live, merged(with:), pruneTombstones(olderThan:)
public struct Tombstone<ID: Codable & Hashable & Sendable>: Codable, Hashable, Sendable // id, stamp
public struct SyncEnvelope<Body: Codable & Sendable>: Codable, Sendable // schema, writer, body
public enum SyncSchema // current = 1
public enum SyncKeys // preferences/sources/overrides = "spotter.v1.…"
public enum SyncBudget // perKeyBytes 256KB (well under 1MB), totalBytes 900KB, tombstoneRetention 90d
public enum SyncCoding // encode (sortedKeys, ISO8601 ms) / decode — shared by all documents
```

- [ ] **Step 1: Write failing tests** — clock monotonic across future-stamp observe + backward wall clock; register tie-break by device UUID string; set add/remove/re-add ordering; merge laws on a fixed 3-state table (`a∪b==b∪a`, associativity, idempotence); tombstone prune; canonical encoding byte-stability.
- [ ] **Step 2: Run to fail.** `swift test --package-path SpotterKit --filter CloudSyncTests` — expect fail (no such module).
- [ ] **Step 3: Implement** per signatures; remove-wins only on strictly-greater stamp; `schema > current` keys are read-only (never overwritten, reported).
- [ ] **Step 4: Run to pass.** `swift test --package-path SpotterKit` — record count. `scripts/rules-check.sh` — expect 18 PASS + 1 INFO (unchanged).
- [ ] **Step 5: Commit.** `feat(sync): CloudSync stamps, LWW primitives and envelope`

### Task 2: Preferences document and merge

**Files:**
- Create: `PreferencesSyncDocument.swift`, `PreferencesSyncMerge.swift`.
- Test: `SpotterKit/Tests/CloudSyncTests/PreferencesSyncTests.swift`.

**Interfaces:**
- Consumes: `Preferences`, `FavoriteTeam`, `TeamKey`, `AppearancePreference`, `SourceRefreshIntervals`, Task 1 primitives.
- Produces:
```swift
public struct PreferencesSyncDocument: Codable, Sendable, Equatable // favorites: LWWElementSet<TeamKey,FavoriteTeam>; favoriteOrder: LWWRegister<[TeamKey]>; hiddenLeagues: LWWElementSet<String,Bool>; leagueOrder: LWWRegister<[String]>; leagueOrderMembers: grow-only member list backing the projection; appearance: LWWRegister<AppearancePreference>; channelsHours/guideHours: LWWRegister<Int>
// static func seeded(from:stamp:); func recording(from:to:stamp:) — stamps only changed fields; func merged(with:) -> Self; func joining(_:stamp:) — first join onto an existing cloud document (Task 6 MUST use this, never merged-against-seed, or local defaults outrank cloud values); var preferences: Preferences (projection)
```

- [ ] **Step 1: Write failing tests** — first join unions favorites + hidden; removal beats older add, re-add after removal wins; concurrent reorders: winner order + unseen extra IDs appended in deterministic sorted order (associativity requirement — Ruling 2026-12-01: loser-relative order is not associative, so extras sort; favorites missing from the winner order likewise append sorted by key); appearance/intervals independent LWW; `recording` leaves unchanged fields' stamps intact; projection round-trips the Task-5-tolerant `Preferences` fixture; encoded bytes contain no key outside the allowlist.
- [ ] **Step 2–4: Fail → implement → pass** (`swift test --package-path SpotterKit`).
- [ ] **Step 5: Commit.** `feat(sync): preferences sync document and merge`

### Task 3: Sources wire projection, document, tombstones, conflicts, effects

**Files:**
- Create: `SourceSyncProjection.swift` (allowlist), `SourceSyncRecord.swift`, `SourcesSyncDocument.swift`, `SourcesSyncMerge.swift`, `SourceSyncEffects.swift`, `SyncConflict.swift`, `SyncConflictField.swift`.
- Test: `SpotterKit/Tests/CloudSyncTests/SourcesSyncTests.swift`, `SourceSyncProjectionTests.swift`.

**Interfaces:**
- Consumes: `Source`, `SourceKind`, Task 1 primitives.
- Produces:
```swift
public enum SourceSyncProjection // static func record(from:stamp:) -> SourceSyncRecord (non-optional: every Source projects; entry point mapping Source→validated record; Task 6 must-not-overwrite pointer: never apply projected origin-only/empty-name/missing-username over richer local values — Task 6/9 join rule); static let allowedKeys: Set<String>
public struct SourceSyncRecord: Codable, Sendable, Equatable // id, addedAt + per-field LWW registers; validated init + validating Decodable (throws) — no unvalidated record exists; NO status/secret fields; server = ORIGIN ONLY (scheme+host+port; path/query/fragment/userinfo never reach KVS); email usernames dropped from KVS (ride Task 7 payload); URL-shaped names sanitized to ""; var source: Source
public struct SourcesSyncDocument: Codable, Sendable, Equatable // records: [SourceID:SourceSyncRecord]; tombstones: [SourceID:SyncStamp]; order: LWWRegister<[SourceID]>; seeded/recording (stamps/inserts ONLY for records in new-but-not-old local projections; identical projections return unchanged)/joining; var sources: [Source] (order ∩ live, then unordered live by addedAt,id); pruneTombstones(olderThan:)
public enum SyncConflictField: String, Codable, Sendable // name, kind, xtreamServer, xtreamUsername
public struct SyncConflict: Codable, Sendable, Hashable, Identifiable // id, sourceID, field, kept, other (display strings; server = host only), detectedAt
public struct SourceSyncEffects: Sendable, Equatable // added, deleted, connectionChanged, renamed, enabledChanged, reordered
public enum SourcesSyncMerge // static func merge(local:remote:base:now:) -> (merged, effects, conflicts); tombstoned-in-base = no-base; conflicts only with shared live base
```
// Rulings 2026-12-01/02 (breaker-parked item): concurrent newer edit beats an older tombstone (strict-newer LWW; standard element-set semantics) — a rename@9 revives a record tombstoned@5. Parked, not fixed: no correct alternative exists without generation counters (plan change); trigger requires concurrent offline edit racing a delete; Task 6 applies `deleted` effects promptly so the window is minimal; worst case the source reappears and the user deletes again. Revisit only with a plan amendment.

- [ ] **Step 1: Write failing tests** — projection rejects userinfo URLs, password/query URLs, email usernames, URL-shaped identifiers (each pinned with a hostile fixture); first join `A{s1}+B{s2}` → both, no conflicts; empty-local (purge) + remote → all added, nothing deleted; tombstoned delete beats stale remote; rename-both-sides from shared base → exactly one conflict, same winner both merge orders; one-sided rename → `renamed`, no conflict; server/username change → `connectionChanged`; enabled-only → `enabledChanged`, no conflict; concurrent reorder keeps all IDs; no base → no conflicts; conflict strings for `http://u:p@host:8080/get.php?password=x` contain only `host`; tombstones prune at 90d.
- [ ] **Step 2–4: Fail → implement → pass.**
- [ ] **Step 5: Commit.** `feat(sync): source list sync with wire projection, tombstones and conflicts`

### Task 4: Overrides document and merge

**Files:**
- Create: `OverridesSyncDocument.swift`, `OverridesSyncMerge.swift`.
- Test: `SpotterKit/Tests/CloudSyncTests/OverridesSyncTests.swift`.

**Interfaces:**
- Consumes: `MatchOverrides`, `NetworkPin`, `GameExclusion`, Task 1 primitives.
- Produces:
```swift
public struct PinKey: Codable, Hashable, Sendable // networkKey, sourceID
public struct ExclusionKey: Codable, Hashable, Sendable // gameID, channelID
public struct OverridesSyncDocument: Codable, Sendable, Equatable // pins: LWWElementSet<PinKey,ChannelID>; exclusions: [ExclusionKey: Date] (union, earliest createdAt kept); seeded/recording/merged; overrides(liveSources:pruneBefore:) -> MatchOverrides
```

- [ ] **Step 1: Write failing tests** — pins on different networks union; same `PinKey` newer channel wins; newer unpin removes; exclusions union + prune at 7d (cutoff exclusive, matching `pruneExclusions`); pins for tombstoned/unknown sources dropped from projection but retained in document; merge laws.
- [ ] **Step 2–4: Fail → implement → pass.**
- [ ] **Step 5: Commit.** `feat(sync): match overrides sync merge`

### Task 5: KVS seam, in-memory cloud, real adapter, account probe, purge-safe local state

**Files:**
- Create in `CloudSync/`: `KeyValueSyncStoring.swift`, `KeyValueSyncChange.swift`, `InMemoryCloud.swift`, `InMemoryKeyValueSyncStore.swift`, `UbiquitousKeyValueStore.swift`, `CloudAccountProbing.swift`, `UbiquityAccountProbe.swift`, `SyncLocalState.swift`.
- Modify: `SpotterKit/Sources/Storage/StorageLocation.swift` (+ `syncStateFile` in the persistent base).
- Test: `KeyValueFakeTests.swift`, `SyncLocalStateTests.swift`.

**Interfaces:**
- Consumes: Task 1 primitives, `Storage` (first-party; CloudSync depends on Storage ONLY for the atomic JSON file store — acyclic, no duplication).
- Produces:
```swift
public struct KeyValueSyncChange: Sendable, Equatable // reason: serverChange/initialSync/quotaViolation/accountChange; keys: [String]
@MainActor public protocol KeyValueSyncStoring: AnyObject // data(forKey:), set(_:forKey:), synchronize() -> Bool (enforces SyncKeys allowlist; rejects unknown keys), changes: AsyncStream<KeyValueSyncChange>
@MainActor public final class InMemoryCloud // device() -> InMemoryKeyValueSyncStore; deliverPending(); quotaExceeded flag; switchAccount() clears ALL queued events incl. quota — delivers to OTHER devices only, only on deliverPending
@MainActor public final class UbiquitousKeyValueStore: KeyValueSyncStoring // ONLY file naming NSUbiquitousKeyValueStore; observer registered before first synchronize; reason map 0–3; quota events bypass key filtering (store-wide); Sendable values extracted before MainActor hop
public enum CloudAccountState: Sendable, Equatable // available(fingerprint: Data — SHA-256 of archived ubiquityIdentityToken), unavailable
@MainActor public protocol CloudAccountProbing // current() -> CloudAccountState
public struct SyncLocalState: Codable, Sendable, Equatable // device, isEnabled, lastStamp, accountFingerprint, documents, bases, conflicts, keychainMigrated, lastSyncedAt, problem (quotaExceeded/newerSchema)
public struct SyncEnabledFlag // device-only `sync-enabled` Keychain flag via SecretStore (Task 7 extends the seam); writeIfMissing for atomic heal
// SyncLocalStateStore (actor): load() is PURE READ (derives flag ?? mirror ?? default-ON, unreadable flag = HOLD; writes nothing); the serial save path is the SOLE flag+mirror writer resolving pending-intent ?? flag ?? mirror ?? default-ON at execution time, flag-first. Rulings 2026-12-01/02: explicit OFF in EITHER store beats the ON default (fail-closed); the "missing = ON" shorthand means both-missing only.
```

- [ ] **Step 1: Write failing tests** — A→B delivery after `deliverPending` with keys, no echo on A, no notification before `deliverPending`; `switchAccount` → `.accountChange` + empty store + queued quota cleared; quota rejects writes + `.quotaViolation` (keyless and foreign-key events pass through with names only, never values); adapter rejects unknown keys; credential canary through the normal serializer checks decoded payloads (incl. Base64 bodies and merge bases), host/port positive control travels; `SyncLocalState` round-trips, missing file → fresh `DeviceID` + `isEnabled=true` (default ON per D2); damaged fields fall back per-field; load() performs ZERO writes; stale saves in either direction never override persisted consent (flag-first resolution at execution time); unreadable flag = HOLD with mirror preserved; fresh installs persist derived consent on first save (DeviceID stable from then on — Task 6/9 MUST save immediately after first load, before any tick). The toggle is ALSO persisted as a device-only `sync-enabled` flag in the local Keychain (never synced), and that flag participates as above; explicit OFF in either store wins; unreadable flag = HOLD.
- [ ] **Step 2–4: Fail → implement → pass.** No test instantiates the real adapter/probe (owner device check covers them).
- [ ] **Step 5: Commit.** `feat(sync): KVS seam, in-memory cloud and purge-safe local state`

### Task 6: SyncEngine (pull, merge, effects, push, quota, schema, account fencing)

**Files:**
- Create: `SyncEngine.swift`, `SyncEngineOutcome.swift`, `SyncAvailability.swift`.
- Test: `SyncEngineTests.swift`, `SyncEngineTwoDeviceTests.swift` (+ seeded 3-device convergence run).

**Interfaces:**
- Consumes: Tasks 1–5 documents + seam + local state.
- Produces:
```swift
public enum SyncAvailability: Sendable, Equatable // disabled, unavailable, syncing, upToDate(Date), problem(SyncProblem)
public struct SyncSnapshot: Sendable, Equatable // preferences, sources, deletedSources, overrides
public struct SyncEngineOutcome: Sendable, Equatable // preferences?, sources?, sourceEffects, overrides?, newConflicts
@MainActor public final class SyncEngine // init(store:account:state:now:); start(local:), localChanged(_ provider: () -> SyncSnapshot), remoteChanged(_:local:), refresh(local:), setEnabled(_:local:), resolve(_:useOther:local:), dismiss(_:) — ALL return Optional outcome; isAwaitingInitialSync exposes the gate; Task 9 delivers .initialSync per account (incl. empty) and retries on nil
```

- [ ] **Step 1: Write failing tests** — first join unions both sides (via `joining`, never merged-against-seed); rename-both-sides → one conflict, both replicas converge; blind-blind renames converge silently newer-wins with zero rows (pinned accepted behavior; base-carrying docs = follow-up candidate); delete → `deleted` effect; purge shape (fresh state + empty snapshot + populated cloud → all added, nothing deleted); disabled reads/writes nothing, re-enable unions; quota/newer-schema leave KVS bytes identical (quota failure rolls back persisted docs/bases to pre-pass, lastStamp stays advanced); no-op remote → nil/empty outcome; no push when canonical bytes unchanged (write count 0); account switch = pull-only with per-account initialSync gate (reset on switch), no push until next local edit (D4); tombstones + pin tombstones seeded from snapshot.deletedSources on first join; stale generations return nil; 1000-seed deterministic 3-device interleavings converge to byte-identical documents.
- [ ] **Step 2–4: Fail → implement → pass.**
- [ ] **Step 5: Commit.** `feat(sync): sync engine with first join, quota, schema and account fencing`

### Task 7: Secrets transport (CloudKit private DB), Keychain policy + migration, binding gate

**Files:**
- Modify: `SpotterKit/Sources/Storage/KeychainSecretStore.swift` (policy + backend injection; default `.never` so current callers/tests are unchanged).
- Create in `CloudSync/`: `SecretsTransport.swift` (seam), `InMemorySecretsTransport.swift` (fake), `CloudKitSecretsTransport.swift` (ONLY file naming `CKDatabase`/`CKRecord`), `SecretRecord.swift` (record schema: `sourceID` + encrypted Data + stamp).
- Create in `Storage/`: `KeychainQuery.swift`, `KeychainItemBackend.swift`, `SecurityKeychainBackend.swift`, `KeychainSyncMigration.swift`, `KeychainMigrationReport.swift`, `CredentialBinding.swift` (config↔credential revision gate used by SourcesStore).
- Test: `SpotterKit/Tests/CloudSyncTests/SecretsTransportTests.swift`, `SpotterKit/Tests/StorageTests/KeychainQueryTests.swift`, `KeychainSyncMigrationTests.swift` (+ `FakeKeychainBackend.swift`).

**Interfaces:**
- Produces:
```swift
public enum KeychainSyncPolicy: Sendable // never, sourcesOnly (account hasPrefix "source."; "cache-key" + "sync-enabled" ALWAYS device-only, reads explicitly device-only)
public enum KeychainQuery // pure dictionaries: read (kSecAttrSynchronizableAny except reserved accounts); delete(scope: .anyVariant | .deviceOnlyVariant) — `.anyVariant` (sync ON) removes local + synchronizable copies, `.deviceOnlyVariant` (sync OFF, D3) targets `kSecAttrSynchronizable=false` ONLY; add(service:account:data:synchronizable:) (AfterFirstUnlock + sync=true | AfterFirstUnlockThisDeviceOnly)
public protocol KeychainItemBackend: Sendable // copy/add/update/delete with [String:Any]; Sendable-safe bridging; InMemoryKeychainBackend lives in Storage (demo + cross-test-target use)
public struct KeychainMigrationReport: Sendable, Equatable // migrated, alreadySynced, failed
// KeychainSecretStore: init(service:policy:backend:); func migrateToSynchronizable() throws -> KeychainMigrationReport (local-wins duplicates, verify-then-delete)
public struct CredentialBinding: Sendable, Equatable // binding = KVS (server,username) stamp-pair + local fencing generation; mayRequest(sourceID:) requires pair-match AND gen-match (Keychain-arrived secrets preserve, never satisfy); satisfy ONLY on explicit local validation; setConfig BUMPS generation on EVERY connection-affecting edit (call ONLY for connection edits, never names; pass localEdit:true for stamp-invisible path-only/email edits); per-source mutual exclusion for receive/apply/commit paths
// SecretSyncService (CloudKit seam): required Bool applyConnection applier (declined/failed = not-applied, binding unmarked, loser retained); generation-fenced mutations (zero mutations once stale, incl. rollback); atomic apply (newer-record wholesale adopt, older fill-missing-only, never mixed); tombstones carry config pair + prior-write proof (nil-server never-uploaded = local-only delete); split persistence (pre-push = pre-pass docs/bases + advanced lastStamp; post-pass ONLY after success); failed passes carry NO store payload; read-back verify before ack/dequeue (fail closed); stale-publish returns conflict + winner, loser stays queued; proof store max-monotonic per source; generation re-checked after every await
// SecretRecord: sourceID plain/queryable; payload via encryptedValues ONLY (SourceSecrets + optional full serverURL + optional username supplements for KVS-missing fields); configStamp pair; LWW stamp (compare-before-decode, fail closed on unreadable); deleted flag with pair
```

- [ ] **Step 1: Write failing tests** — secret-record schema round-trips `SourceSecrets` for M3U + Xtream fixtures through the encrypted payload field (payload NEVER in a plain field; `sourceID` plain/queryable); OPTIONAL supplements: full `serverURL` (populated exactly when KVS projection carries origin-only — i.e. local server has path/query/fragment — else absent) + `username` (populated exactly when KVS drops an email username, else absent); same encryptedValues protection as passwords; a secret record applies to the Keychain only when its `configStamp` equals the local metadata's connection revision (mismatch → held, "needs login"); receiver join rule: KVS origin/username preferred; CloudKit supplements applied ONLY for fields missing from the KVS record AND whose configStamp >= KVS record stamp; supplements NEVER overwrite richer local values without a newer stamp (Task 6 must-not-overwrite rule); transport fake: write on iPhone-device, read on TV-device after delivery; delete propagates as record tombstone; stale write (older stamp) never overwrites newer; offline queue flushes on reconnect; quota/unavailable account surfaces `.unavailable`, never a crash; query dicts for every Keychain op × policy (accessibility constant, sync attribute, `kSecUseDataProtectionKeychain` on iOS/tvOS); `cache-key` never synchronizable and never uploaded; migration on fake: 3 source items + cache-key → 3 migrated, cache-key untouched, second run → 0; duplicate (cloud copy exists) → `alreadySynced`, local copy removed; injected failure on item 2 → 1+3 migrated, `failed==1`; nil-write with sync ON deletes both Keychain variants AND tombstones the cloud record; with sync OFF (D3) it deletes only the device-only variant, leaves any synchronizable (iCloud Keychain) copy untouched (Apple: deleting a synchronizable item affects other copies) and enqueues/writes NOTHING to CloudKit, including no queued deletes (test: fake backend + fake transport see zero synchronizable deletes and zero transport calls); binding gate blocks requests on metadata-ahead and secret-ahead fixtures.
- [ ] **Step 2–4: Fail → implement → pass.** CloudKit record type `SpotterSourceSecret` (fields: `sourceID: String` — plain, queryable index; `payload: Data` — set ONLY via `CKRecord.encryptedValues`, never a plain field, so it is not queryable; `configStamp: Data` — the config `SyncStamp` the credentials belong to; `stamp: Data` — record LWW stamp; `deleted: Int64`); zone: default private zone (no custom zone — no sharing, no zone-sharing UI); per-record LWW by stamp; fetch via `CKQueryOperation` predicate on `sourceID`, subscribe via `CKQuerySubscription` (silent push) + poll on `.active` as fallback (push is best-effort). No test touches real `CKContainer` (owner device check covers it).
- [ ] **Step 5: Commit.** `feat(sync): CloudKit secrets transport, keychain policy and binding gate`

### Task 8: Store hooks (Preferences / Match / Sources + load origin)

**Files:**
- Modify: `Spotter/Stores/PreferencesStore.swift`, `MatchStore.swift`, `SourcesStore.swift`, `SpotterKit/Sources/Storage/SourceLibrary.swift` (+ `SourcesLoadOrigin`: `.file` / `.missing`; unreadable still throws).
- Test: `SpotterTests/PreferencesSyncHookTests.swift`, `MatchSyncHookTests.swift`, `SourcesSyncHookTests.swift`, `SpotterKit/Tests/StorageTests/SourceLibraryLoadOriginTests.swift`.

**Interfaces:**
- `PreferencesStore.onLocalChange: (@MainActor (Preferences) -> Void)?`; `applySynced(_:)` — guarded no-op on equal, saves, never calls `onLocalChange`. Wire coordinator only AFTER `load()` (doc).
- `MatchStore.onLocalChange`, `applySynced(_:)` — guarded, `overridesRevision += 1` → rematch, saves. Wire coordinator only AFTER `load()` (doc).
- `SourcesStore.loadOrigin` (nil until `start()` reads; `.missing` when no file — Task 9's purge signal); `onLocalChange: (@MainActor ([Source], Set<SourceID>) -> Void)?` fired once per accepted user commit (add/update/setEnabled/delete/move), never on rollback and never for rolled-back adds; `applySynced(_:effects:) async` — queues while a check/commit is in flight (latest queued wins after `endCheck`); re-queues (latest-wins replace) when the drain-save fails so the next drain/start retries (restart self-heals via recompute — no persisted queue); adds with `.empty` status; projection-diff apply (never overwrites richer local name/username/origin); updates in place; deletes via `pendingDeletions → finishDeletion`; reorders; bumps `contentRevision` once; `startRefresh(force:true)` for added/connection-changed (enabled only AND mayRequest allows; no-diff connectionChanged forces NO load — Task 9 retries with force once secrets arrive); `cancelRefresh` for deleted/disabled. Under `isReadOnly` nothing applies. Returns false on failed save / read-only / not-loaded — Task 9 MUST re-deliver on false (nothing local drains a retained job in the idle case) and MUST NOT publish local snapshots while an apply is pending or failed-unapplied.

- [ ] **Step 1: Write failing tests** — each user edit fires `onLocalChange` once; equal `applySynced` publishes/saves nothing (Observation tracker); synced rename persists + bumps revision iff enabled; synced add triggers one forced stub load after secret present, none before; synced delete removes secrets/cache and survives relaunch; `applySynced` during in-flight `add` applies after commit keeping both; rolled-back add fires nothing; missing file → `.missing`; `MatchStore.applySynced` bumps revision + saves; failed-save interleavings and termination-at-boundary cases per reviewer B7.
- [ ] **Step 2–4: Fail → implement → pass** (`swift test --package-path SpotterKit` + `scripts/test.sh`; compare hosted counts, noting the Shutdown-sim exit-149 gotcha).
- [ ] **Step 5: Commit.** `feat(sync): store hooks for synced preferences, sources and overrides`

### Task 9: SyncCoordinator, app wiring, purge restore, credential retry

**Files:**
- Create: `Spotter/Stores/SyncCoordinator.swift` (shared with TV via the `…0104` exception set).
- Modify: `Spotter/App/SpotterApp.swift`, `SpotterTV/App/SpotterTVApp.swift`, `Spotter.xcodeproj/project.pbxproj` (link `CloudSync` to both app targets; exception-set entries).
- Test: `SpotterTests/SyncCoordinatorTests.swift`, `SpotterTVTests/TVSyncPurgeRestoreTests.swift`.

**Interfaces:**
```swift
@MainActor @Observable final class SyncCoordinator // init(engine:stateStore:preferences:sources:matches:migrateKeychain:secrets:); availability, conflicts, isEnabled; start() (AFTER all three stores loaded: save state, deliver synthetic .initialSync on fake path if needed, follow start with refresh(); migration if enabled → engine.start → apply → listen); handleScenePhase(_:) (.active: synchronize + probe + refresh); setEnabled/resolve/dismiss (resolve/dismiss update conflicts; setEnabled flips policy + isSyncEnabled atomically); static func disabled(...) — demo/unit-test host, in-memory cloud, never the real adapter/transport
// Engine contract: Optional outcomes (nil = retry next trigger); generation-checked apply, discard stale; provider closures evaluated under gate; setConfig ONLY on connection edits (localEdit:true on stamp-invisible path-only/email); upload CloudKit record on EVERY connection-affecting edit; rebase outcome onto live stores (SyncRebase, edit-wins incl. sources) + immediate fresh pass; 3-pass loop + dirty+debounce liveness; micro-race narrowed (post-await re-check before first store mutation)
// Secrets: required Bool applier (apply secrets + connection supplements, wholesale adopt on newer record else fill-missing); lastApplied map per source; C2/C3/I1/M per Task 7; credentials-missing retried on .active + remote change; Task 9 passes pre-deletion local Source to remove; flush().superseded winners fed to receive
// Stores: re-deliver apply on false; NEVER publish local while apply pending/unapplied-failed; forced refresh(id:) after secrets arrive; purge = general union (loadOrigin .missing + cloud docs → all added + force channels/guides)
```

- [ ] **Step 1: Write failing tests** — two coordinators on one `InMemoryCloud` + shared `InMemorySecretsTransport`: favorite/add/delete/conflict converge; sync-off device is silent then unions on re-enable; secrets written on the iPhone-coordinator arrive at the TV-coordinator and land in its Keychain (no manual entry in the happy path); debounce coalesces 5 edits into 1 KVS write (1 s, `Task.sleep(for:)`, flushed on `.background`); TV purge (delete `sources.json` + `sync.json`, relaunch stores → list + secrets restored, forced loads requested, no deletion effect); credentials-missing (transport unavailable) retried on `.active` + remote change, never an error state; manual TV entry writes Keychain + uploads via transport with no duplicate source; demo-launch coordinator never constructs the real adapter or real transport.
- [ ] **Step 2–4: Fail → implement → pass** (`swift test --package-path SpotterKit`, `scripts/test.sh`, `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` with updated counts, `scripts/rules-check.sh`).
- [ ] **Step 5: Commit.** `feat(sync): coordinator wiring, purge restore and credential retry`

### Task 10: Entitlements, privacy, gates, verification record, owner device checklist

**Files:**
- Create: `Spotter/Spotter.entitlements`, `SpotterTV/SpotterTV.entitlements`, `docs/superpowers/verification/2026-12-01-icloud-sync.md`.
- Modify: `project.pbxproj` (`CODE_SIGN_ENTITLEMENTS` all targets Debug+Release; synchronized-group exceptions), `scripts/rules-check.sh` (18→22 PASS: `kvs-single-adapter`, `ck-single-adapter` (`CKDatabase`/`CKRecord` only in `CloudKitSecretsTransport.swift`), `keychain-sync-scope`, `no-userdefaults`), `scripts/release-check.sh` (demo-strings + entitlements PASS lines), `PRIVACY.md` (D2 text incl. credentials in the user's own iCloud + Effective date), `SpotterTests/PrivacyManifestTests.swift`, `AGENTS.md` (Status/Decision log/Gotchas).

**Content:** all three targets `com.apple.developer.ubiquity-kvstore-identifier = $(TeamIdentifierPrefix)com.emeraldpi.spotter` (explicit, not `$(CFBundleIdentifier)`, so iOS + tvOS share one store); `com.apple.developer.icloud-container-identifiers = [iCloud.com.emeraldpi.spotter]` + `com.apple.developer.icloud-services = [CloudKit]` (private DB only — no Drive/Documents); `keychain-access-groups = [$(AppIdentifierPrefix)com.emeraldpi.spotter]` (today's default group — existing items stay readable). `PrivacyInfo.xcprivacy` unchanged (KVS is not a required-reason API; no `UserDefaults`). `release-check.sh` gains a signed-archive entitlement check (effective identifier + container on all targets + matching profiles); simulator green alone is insufficient (reviewer B10).

- [ ] **Step 1: Write failing gate tests** — manifest unchanged; entitlements files pin exactly the two keys; negative controls on a disposable tree copy (stray `NSUbiquitousKeyValueStore` / `UserDefaults` each fails exactly its rule).
- [ ] **Step 2: Full gate on final SHA** — `swift test --package-path SpotterKit`, `scripts/test.sh`, `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh`, `scripts/release-check.sh "$(mktemp -d)"`, `scripts/rules-check.sh` (22 PASS + 1 INFO). Record counts + exit codes in the verification record with automated/owner/gap columns per claim.
- [ ] **Step 3: Owner device checklist (non-gating, same Apple ID)** — (1) iPhone adds source → iPad AND TV show it playable with NO manual entry (CloudKit secrets arrival; TV writes its local Keychain); manual TV entry kept as fallback and must not duplicate the row; (2) offline rename both sides → one conflict row, resolution converges; (3) delete with sync ON removes everywhere incl. secrets; with sync OFF removes locally only; (4) sign-out works locally, sign-in resumes pull-only-then-edit (D4); (5) upgrade keeps every source playable (migration report); (6) TV purge/reinstall restores list + secrets + re-downloads; (7) Xcode Cloud TestFlight build signs with KVS + CloudKit entitlements (re-check on signed archive). (8) **Owner (before release): deploy the CloudKit schema Development → Production** in the CloudKit Dashboard — record type `SpotterSourceSecret`, encrypted `payload` field, and a queryable index on `sourceID` — then verify secret delivery (iPhone → TV) on a production-signed (TestFlight) build; the Development schema is NOT what TestFlight/App Store builds use.
- [ ] **Step 4: Cleanup + commit** — delete all temp derived-data folders, scratchpads, throwaway worktrees (subagent cleanup rule). `docs: iCloud sync verification record and AGENTS update`. **Stop — no merge to `main` without owner order.**

### Task 11: iOS Settings — sync toggle, status, conflict rows

**Files:**
- Create: `Spotter/Features/Settings/SyncSettingsSection.swift`, `Spotter/Features/Settings/SyncConflictRow.swift`, `Spotter/Features/Settings/SyncStatusPresentation.swift` (pure, shared with TV — no UIKit, no `#if os(`), `Spotter/App/SyncDemoArgument.swift` (DEBUG `-SpotterSyncDemo` parser), `Spotter/Preview Content/SyncPreviewData.swift` (DEBUG demo seeding).
- Modify: `SettingsView.swift` (iCloud section between Refresh Intervals and About), `SpotterApp.swift` (environment).
- Test: `SpotterTests/SyncStatusPresentationTests.swift`, `SpotterTests/SyncDemoArgumentTests.swift`.

**Interfaces:**
- Consumes: SyncCoordinator (isEnabled/setEnabled(_:)/availability/conflicts/resolve(_:useOther:)/dismiss(_:)).
- Produces: `SyncStatusPresentation.footer(availability:) -> String` — "Syncing…", "Up to date · <relative time>" (FormatStyle), "iCloud isn't available. Changes are saved on this device and sync when iCloud is back.", "iCloud storage for Spotter is full. Sync is paused.", "A newer Spotter version synced data this version can't read. Update Spotter on this device.", "Off on this device."; conflict row copy: "‘<kept>’ was kept for <source>. Another device changed the <field> to ‘<other>’." + bordered "Use ‘<other>’" / "Keep" buttons mirrored as accessibility actions (server display = host only, never paths/queries). Toggle with accessibility value On/Off. No alerts anywhere. All copy marked owner-copy-review.

**DEBUG demo:** `-SpotterSyncDemo <conflict|unavailable|quota|off>` (needs `-SpotterDemoContent`); seeds `SyncCoordinator.disabled` with an InMemoryCloud state. Parser returns nil without DEBUG and has no flag literals in Release (same pattern as `InitialPhase5Argument`).

- [ ] **Step 1: Write failing tests** — presentation strings per availability; conflict text per SyncConflictField (host-only server); DEBUG parser cases incl. non-DEBUG nil; `#Preview`s inside `#if DEBUG`.
- [ ] **Step 2–4: Fail → implement → pass.**
- [ ] **Step 5: Captures + gates.** `scripts/agent-capture.sh` (agent sim ONLY, clean install per launch) for `conflict`, `unavailable`, `off` + AX5 for `conflict`; `scripts/ax-audit.py --bounds` clean at both sizes; store in `docs/screenshots/icloud-sync/`. Full gate: `scripts/test.sh`, `scripts/release-check.sh "$(mktemp -d)"` (Release build — no demo strings leak), `scripts/rules-check.sh` (22 PASS + 1 INFO).
- [ ] **Step 6: Commit.** `feat(settings): iCloud sync toggle, status and conflict rows (iOS)`

### Task 12: tvOS Settings — sync section and conflict rows

**Files:**
- Create: `SpotterTV/Features/Settings/TVSyncSection.swift`, `SpotterTV/Features/Settings/TVSyncConflictRow.swift`.
- Modify: `SpotterTV` settings view + pbxproj exception set (`SyncStatusPresentation.swift`, `SyncDemoArgument.swift`, `SyncPreviewData.swift` are shared — no TV-specific forks of pure logic).
- Test: `SpotterTVTests/TVSyncSectionTests.swift`, `SpotterTVUITests/TVSyncSettingsUITests.swift`.

**Interfaces:** Same presentation/motor as Task 11 through the shared files. tvOS rules (Phase 7 findings — binding): the toggle is a focusable bordered button "Sync with iCloud" with value On/Off (click flips, focus never does — record `TVChoiceButtons` focus-jump finding as the anti-pattern); the footer is a focusable row (plain text rows are not focus stops); each conflict is a full-width `.focusSection()` with bordered "Use ‘…’" / "Keep" buttons (one focus stop each); do NOT use `LabeledContent` (it prefixes child accessibility labels); keep one view per button and switch label text, not view branches (avoids the focus-jump finding).

- [ ] **Step 1: Write failing tests + hosted tests** (section reads coordinator state; toggle click flips On→Off with focus staying on the toggle).
- [ ] **Step 2–4: Fail → implement → pass.**
- [ ] **Step 5: UI tests + gates.** UI tests under `-SpotterDemoContent -SpotterSyncDemo conflict`: Down reaches toggle; click flips value, focus stays; both conflict buttons reachable; "Use ‘…’" removes the row, focus moves to the next control; add the section to the `TVAudit.check` set (expected-controls list + label sweep). tvOS captures: NO `--describe/--appearance/--content-size` (unsupported on tvOS sims — Task 3 gotcha); default-appearance captures via `scripts/agent-capture.sh --tv` for the section states where feasible, else UI-test attachments. Full gate: `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` (update expected unit/UI counts in the same commit; fails on zero/skipped), `scripts/release-check.sh "$(mktemp -d)"` (tv-* PASS), `scripts/rules-check.sh`.
- [ ] **Step 6: Commit.** `feat(tv): iCloud sync section and conflict rows`

## Execution

- Method: subagent-driven-development. Planner `claude-agent/opus` (done), plan reviewer `openai/gpt-6.2-astra` (done — REJECT as drafted, addressed above: D1–D6 + B1–B10 folded into Tasks 0–10; Tasks 11–12 added 2026-12-02 to cover the D2/D5-required Settings UI omitted from the final plan). Coding subagents `claude-agent/sonnet`; implementation reviewers `openai/gpt-6.2-sol#max` (owner-ordered cost substitution: `opencode-go/muse-spark-1.3-contributor` for all reviews from Task 8 re-review onward until the owner says otherwise); research `opencode-go/muse-spark-1.3-contributor` per AGENTS.md. Each task: coder → reviewer → next; whole-branch review at the end.
- All owner decisions recorded 2026-12-01: D1 CloudKit private-DB secrets transport (manual TV entry fallback only); D2 default ON with same-release privacy/disclosure update; D3 local-only deletes while off; D4 pull-only account switch; D5 connection-fields-only conflict rows; D6 accept clock skew. Remaining assumptions: 90-day tombstones / 30-day quota compaction; no content dedupe of duplicate providers; KVS guarantee is best-effort convergence; CloudKit secrets records LWW with tombstones, same best-effort bar.
