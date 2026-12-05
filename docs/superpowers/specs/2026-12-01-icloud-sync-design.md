# Spotter iCloud Sync — Design Record

Status: approved by owner decisions D1–D6 (2026-12-01). Plan: `docs/superpowers/plans/2026-12-01-icloud-sync.md`. Branch `icloud-sync` (worktree `.worktrees/icloud-sync`), never merged or pushed to `main` without the owner's explicit order.

Prior art: `docs/superpowers/specs/2026-11-23-spotter-tvos-design.md` §2 (iCloud on the later list); `AGENTS.md` Hard rules and the tvOS storage-base decision (2026-12-01).

## 1. Goal

Sync Spotter's non-secret state (preferences, source-list metadata, match overrides) across iPhone, iPad and Apple TV via `NSUbiquitousKeyValueStore` (KVS). Source secrets travel through a CloudKit private-database transport, because tvOS cannot receive third-party Keychain syncs (verified against Apple docs 2026-12-01); iCloud Keychain stays ON for iPhone↔iPad convenience only. The cloud copy is also the safety net for the tvOS Caches purge. Secrets never go into KVS; caches and statuses never go to the cloud.

## 2. Architecture

- New Foundation-only package target `CloudSync` (no UIKit, no `#if os(` branches): stamped sync documents, pure merge functions, a fakeable `KeyValueSyncStoring` seam (in-memory shared cloud for tests) plus the single real `NSUbiquitousKeyValueStore` adapter, a fakeable `SecretsTransport` seam (in-memory fake + the single real `CKDatabase` adapter), and a `SyncEngine` that pulls, merges, computes store effects and pushes.
- `Storage` gains an allowlisted KVS wire projection, a Keychain sync policy with a one-time restart-safe migration (iPhone↔iPad convenience path) and a config↔credential binding revision.
- App layer: one `@MainActor @Observable SyncCoordinator`, wired identically in `SpotterApp` and `SpotterTVApp`, connecting the engine to `PreferencesStore` / `SourcesStore` / `MatchStore` through narrow `applySynced…` / `onLocalChange` hooks.
- Per-device sync state lives in `sync.json` under `StorageLocation`'s persistent base with purge-safe consent semantics (see §7).
- TV receives secrets from CloudKit private DB into its local Keychain; each device keeps its Keychain as the local store (iOS writes Keychain → mirrors to CloudKit; TV reads CloudKit → writes local Keychain, then behaves identically). Manual TV credential entry is last-resort fallback only.

Tech: Swift 6.4 (Swift 6 mode), `NSUbiquitousKeyValueStore` (metadata), CloudKit private DB (secrets only; cf. UHF precedent), Security framework (local Keychain), SwiftUI, Swift Testing, XCUITest for tvOS settings flows only.

## 3. Global Constraints (1–12)

1. **What may sync.** Preferences (favorites, hidden leagues, league order, appearance, both refresh intervals); source metadata ONLY as the allowlisted projection (`id`, `name`, `kind`, `xtreamServer` host + scheme + port + base-path, `xtreamUsername` unless it is an email, `hasGuideOverride` flag only, `isEnabled`, `addedAt`, order); `MatchOverrides` (pins as `(networkKey, sourceID) → channelID`, exclusions as keys with `createdAt`). Source secrets travel ONLY through the secrets transports — CloudKit private-DB encrypted records (all platforms; the only path to tvOS) and iCloud Keychain (iPhone↔iPad convenience) — never KVS. **D1 (decided 2026-12-01) explicitly overrides this constraint's original Keychain-only wording.** These NEVER sync: `SourceStatus` and all refresh timestamps/problems/counts, `pendingDeletions`, channel/guide caches, schedule cache, the `cache-key` Keychain item (per-install by design), sync toggle, device ID as a setting (the random per-install `DeviceID` UUID is not personal data and travels ONLY as the writer identifier inside stamps and envelopes — nothing else about it syncs), merge bases, `sync.json` itself.
2. **Wire safety.** KVS payloads are built by a projection function with a key allowlist, asserted by test on the actual encoded bytes. Credential-bearing shapes are rejected at the projection boundary: any URL with userinfo, any password/token/query item, any email-shaped username, any URL-shaped `tvg-id`/override identifier goes to Keychain-or-dropped, never KVS — including inside conflict display strings (host only), `sync.json`, logs and diagnostics.
3. **Deletion needs a tombstone.** Absence is never deletion (fresh install, purge, unreadable file, schema-skipped key). Only an explicit tombstone deletes. First join unions by ID.
4. **Config↔credential binding.** No provider request is issued while a source's synced metadata revision and its local credential revision disagree (metadata-first, secret-first, concurrent edit, delete/re-add, account change, late arrival). Awaiting-credentials sources show a `.credentialsMissing`-style "needs login" state, never an error, and are retried on `.active` and on every remote change.
5. **Best-effort KVS, stated.** KVS is last-writer-wins per key with no server commit ack; two offline writers can lose an intermediate value for a third device. The guarantee: nothing is ever deleted without a tombstone, nothing secret ever leaves via KVS, and replicas converge when every write is eventually delivered. Budget: 1 MB total, 1 MB per value, 1024 keys, 128 UTF-16 units per key (tombstones + conflicts included).
6. **No new third-party dependencies.** `CloudSync` is first-party. KVS + CloudKit private DB + iCloud Keychain are Apple system traffic. CloudKit is used for secrets transport ONLY (one record per source, Data field, private DB — never public/shared DB); non-secret metadata stays in KVS.
7. **`SpotterKit` imports no UIKit. No `UserDefaults`** (would add a CA92.1 manifest reason). Local sync state is a JSON file via `JSONFileStore`.
8. **Conflicts are never alerts.** Quiet Settings rows only (iOS + tvOS), with accessibility actions mirroring the buttons.
9. **Demo / unit-test host never touches iCloud or the real Keychain.** `-SpotterDemoContent` / `-SpotterUnitTestHost` get the in-memory cloud + fake Keychain backend; `NSUbiquitousKeyValueStore.default` is never instantiated there. DEBUG `-SpotterSyncDemo` is compiled out of Release and checked by `release-check.sh`.
10. **Unit tests use no live iCloud, Keychain or network.** Package tests use the in-memory cloud + fake backend; hosted tests use temp files + `InMemorySecretStore`.
11. **One type per file, folders by feature. Commit after each task** with a conventional message; update AGENTS.md Status/Decision log/Gotchas in the same commit as the behavior.
12. **Never merge into or push `main`** without the owner's explicit order (every push ships TestFlight via Xcode Cloud). Work on branch `icloud-sync` in its own worktree off `main`.

## 4. Owner decisions (all DECIDED 2026-12-01)

- **D1 — TV credentials (reviewer B1, revised per owner 2026-12-01: no retyping on TV; UHF precedent).** tvOS never syncs third-party `kSecAttrSynchronizable` items (verified against Apple docs 2026-12-01), so iCloud Keychain CANNOT deliver to the TV. Decision: secrets travel via **CloudKit private database** (one record per source, `SourceSecrets` encoded as Data, private DB of the same `com.emeraldpi.spotter` container on all three platforms). KVS carries metadata only and stays secret-free. Each device keeps its Keychain as the local store: iOS writes Keychain → mirrors to CloudKit; TV reads CloudKit → writes its local Keychain, then behaves identically (auto re-download, no duplicate source, no request before credentials exist). iCloud Keychain sync for `source.*` items stays ON for iPhone↔iPad convenience but is NOT the TV path. Manual credential entry on TV is kept ONLY as a last-resort fallback. New requirements from this: CloudKit capability + container on all three targets (Task 10), CloudKit transport + conflict/loss semantics for secrets records (Task 7), privacy text covering credentials in the user's own iCloud (D2).
- **D2 — Privacy + default (reviewer B2; DECIDED 2026-12-01: default ON).** Current `PRIVACY.md` says preferences/source lists/secrets stay on-device; sync (even to the user's own iCloud) contradicts that until the policy is updated. Owner decision: sync ships ON when iCloud is reachable. `PRIVACY.md` + App Store disclosure update ships in the SAME release (Task 0/10), before any synced byte leaves the device. Turning sync OFF keeps local data, stops KVS reads/writes, and leaves already-synced cloud copies in place (stated in UI).
- **D3 — Toggle-off deletes (reviewer B3/R3; DECIDED 2026-12-01: local only).** With sync OFF, deleting a source deletes the local metadata AND the local Keychain item only; nothing is uploaded or queued, so other devices keep working. With sync ON, delete propagates globally (metadata tombstone via KVS + secret record tombstone via CloudKit).
- **D4 — Account switch (reviewer B4/R4; DECIDED 2026-12-01: pull-only, hold push).** On `AccountChange`/changed `ubiquityIdentityToken`, drop merge bases, fence all queued pushes to the old account, pull-only from the new account, and do NOT push local state until the next explicit local edit (prevents copying account A's library into account B's iCloud).
- **D5 — Conflict-row scope (reviewer R2; DECIDED 2026-12-01: connection fields only).** Conflict rows only for connection-defining fields of one source (`name`, `kind`, `xtreamServer`, `xtreamUsername`) when both sides changed them since the shared base. Everything else (enabled, order, appearance, intervals, favorites/hidden/order lists, pins) resolves by quiet LWW/union with no row.
- **D6 — Clock (reviewer R1; DECIDED 2026-12-01: accept skew).** Hybrid stamp `(physical ms, counter, deviceID)`, monotonic per device, lexicographic order; wall-clock skew can still pick the "older" edit — accepted best-effort risk, no NTP/custom clock.

**Approved wording above is copied verbatim from the plan's "Owner decisions" block.** Clarifications that follow from the decisions (not changes to them):

- **D1 overrides Constraint 1** (§3): where Constraint 1 originally said secrets travel only through iCloud Keychain, D1 adds CloudKit private-DB encrypted records as the transport (the only path to tvOS; Apple's [`kSecAttrSynchronizable`](https://developer.apple.com/documentation/security/ksecattrsynchronizable) reference covers the synchronizable attribute; tvOS non-delivery was verified 2026-12-01).
- **D3 mechanics (device-only path while sync is OFF).** Deleting a *synchronizable* Keychain item affects other copies (Apple), so the OFF path must not use `kSecAttrSynchronizableAny` deletes: it deletes local metadata plus ONLY the device-only (`kSecAttrSynchronizable=false`) Keychain variant, leaves any synchronizable (iCloud Keychain) copy untouched, and suppresses all CloudKit writes and queued deletes (nothing is uploaded or queued). With sync ON the delete uses the any-variant query and writes the CloudKit record tombstone.

Remaining assumptions: tombstone retention 90 days with 30-day compaction under quota pressure; no content-based dedupe of independently added duplicate providers (R5); KVS guarantee is best-effort convergence; CloudKit secrets records are LWW with tombstones, same best-effort bar.

## 5. KVS keys, quota and wire allowlist

All documents are wrapped in `SyncEnvelope<Body>` (`schema`, `writer`, `body`) and encoded by `SyncCoding` (sorted keys, ISO8601 with milliseconds) so canonical bytes are stable. A key whose `schema > SyncSchema.current` (current = 1) is read-only: never overwritten, reported as "needs update".

| Key | Document | Notes |
|---|---|---|
| `spotter.v1.preferences` | `PreferencesSyncDocument` | favorites (+ order), hidden leagues, league order, appearance, channel/guide refresh hours |
| `spotter.v1.sources` | `SourcesSyncDocument` | allowlisted source records, tombstones, order register |
| `spotter.v1.overrides` | `OverridesSyncDocument` | pins, exclusions |

Three keys total (limit 1024); each is far under the 128-UTF-16-unit key-name cap.

| Budget (`SyncBudget`) | Value |
|---|---|
| Per key (self-imposed) | 256 KB (platform: 1 MB per value) |
| Total (self-imposed) | 900 KB (platform: 1 MB total) |
| Tombstone retention | 90 days; 30-day compaction under quota pressure |

Quota rejection or newer-schema keys leave payloads byte-identical, show paused/needs-update availability, and never write partially (idempotent).

**Wire allowlist.** Sources: `SourceSyncProjection.allowedKeys` — `id`, `name`, `kind`, `xtreamServer` (scheme + host + port + base-path only), `xtreamUsername` (omitted when email-shaped), `hasGuideOverride` (flag only, never the URL), `isEnabled`, `addedAt`, plus per-field stamps and the order register. `record(from:stamp:)` returns nil for unprojectable sources (never throws) and rejects userinfo URLs, password/token/query URLs, email usernames and URL-shaped identifiers. Preferences and overrides contain only the fields in §6. Tests assert the allowlist on the actual encoded bytes.

## 6. Per-domain merge rules

Shared primitives: `SyncStamp(millis, counter, device)` lexicographic; `HybridClock` never issues below a seen stamp; `LWWRegister` tie-break by device UUID string; `LWWElementSet` remove-wins only on a strictly greater stamp; merges are commutative, associative and idempotent (to be pinned by the Task 1 tests on a fixed 3-state table).

**Preferences (Task 2).** `favorites: LWWElementSet<TeamKey, FavoriteTeam>`, `favoriteOrder: LWWRegister<[TeamKey]>`, `hiddenLeagues: LWWElementSet<String, Bool>`, `leagueOrder: LWWRegister<[String]>`, `appearance: LWWRegister<AppearancePreference>`, `channelsHours` / `guideHours: LWWRegister<Int>`. First join unions favorites and hidden. A removal beats an older add; a re-add after removal wins. Concurrent reorders: winner order, then the loser's extra IDs appended. Appearance/intervals are independent LWW. `recording(from:to:stamp:)` stamps only changed fields. Projection round-trips the tolerant `Preferences` decode.

**Sources (Task 3).** `records: [SourceID: SourceSyncRecord]` (per-field LWW registers; no status/secret fields), `tombstones: [SourceID: SyncStamp]`, `order: LWWRegister<[SourceID]>`. First join unions by ID; absence never deletes; only a tombstone (stamp-ordered against edits) deletes; tombstones prune at 90 days. Visible order = order ∩ live, then unordered live by `(addedAt, id)`. Conflicts (D5): both sides changed one of `name`, `kind`, `xtreamServer`, `xtreamUsername` since the shared base → exactly one `SyncConflict` (same winner in both merge orders; display strings are host only); no base → no conflicts; one-sided rename → `renamed`. Effects: `added`, `deleted`, `connectionChanged` (server/username), `renamed`, `enabledChanged` (no conflict), `reordered`. Concurrent reorder keeps all IDs.

**Overrides (Task 4).** `pins: LWWElementSet<PinKey(networkKey, sourceID), ChannelID>` — different networks union; same key, newer channel wins; newer unpin removes. `exclusions: [ExclusionKey(gameID, channelID): Date]` — union, earliest `createdAt` kept, pruned at 7 days (cutoff exclusive, matching `pruneExclusions`). Pins for tombstoned/unknown sources are dropped from the projection but retained in the document.

## 7. Local state and the toggle flag

`SyncLocalState` (JSON in `sync.json` via `JSONFileStore`, under `StorageLocation`'s persistent base): `device`, `isEnabled` (default ON per D2), `lastStamp`, `accountFingerprint` (SHA-256 of the archived `ubiquityIdentityToken`), `documents`, `bases`, `conflicts`, `keychainMigrated`, `lastSyncedAt`, `problem` (quotaExceeded/newerSchema). A missing file yields a fresh `DeviceID` and `isEnabled = true`; damaged fields fall back per-field.

**`sync-enabled` Keychain flag rule (reviewer B9; owner-controller ruling, binding).** tvOS `sync.json` lives in purgeable Caches, so a purge after an explicit OFF would silently flip the device back ON. The consent toggle is therefore persisted twice, with these rules:

- The device-only Keychain `sync-enabled` flag (never synced, never `kSecAttrSynchronizable`) is **AUTHORITATIVE**. `sync.json`'s `isEnabled` is only a mirror; on any disagreement the flag wins and `sync.json` is corrected.
- **Write order: flag first, then `sync.json`.** If the flag write fails, the toggle change is not applied (state stays as it was) and the failure is reported; `sync.json` is never written ahead of the flag.
- **Missing flag** (Keychain says not-found, e.g. first launch or never toggled) = default **ON** (D2), regardless of what `sync.json` mirrors.
- **Unreadable flag** (any Keychain error other than not-found: device locked/interaction-not-allowed, damaged item, unexpected status) = **HOLD**: no KVS or CloudKit reads or writes, availability shows a paused/consent-unreadable problem, retried on `.active` and never treated as ON. The record and tests distinguish *missing* from *unreadable*.
- Consequence: consent OFF survives a Caches purge (flag persists in Keychain); a deleted flag falls back to default ON per D2.

## 8. CloudKit secrets record shape (D1)

- Container `iCloud.com.emeraldpi.spotter`, **private database only**, default private zone (no custom zone, no sharing, no zone-sharing UI).
- Record type `SpotterSourceSecret`: `sourceID: String` (plain, queryable index, kept separate from the secret); `payload: Data` — the encoded `SourceSecrets`, stored **only** via `CKRecord.encryptedValues` (CloudKit encrypted field, never a plain field, hence not queryable); `configStamp: Data` (the config `SyncStamp` — the metadata revision these credentials belong to); `stamp: Data` (encoded `SyncStamp`, the record's own LWW stamp); `deleted: Int64` (0/1 record tombstone).
- **Binding to metadata (Constraint 4).** A fetched secret is applied to the local Keychain only when its `configStamp` equals the local source metadata's current connection revision; otherwise it is held and the source shows "needs login" (never an error), re-evaluated on `.active` and on every remote change (metadata-first, secret-first and never-arrives shapes). The uploaded `configStamp` is whatever revision the writing device's credentials were saved against.
- **Writer identifier.** The `device` inside every `SyncStamp` and the envelope `writer` is the random per-install `DeviceID` UUID: not personal data, never derived from hardware or account, and the ONLY form in which a device ID travels.
- Semantics: per-record LWW by stamp (a stale write never overwrites a newer one); delete = tombstone record (sync ON); with sync OFF nothing is written or queued to CloudKit, and the Keychain delete is device-only-variant-only (D3, see §4 mechanics); offline queue flushes on reconnect; unavailable account/quota surfaces `.unavailable`, never a crash.
- Fetch via `CKQueryOperation` predicate on `sourceID`; subscribe via `CKQuerySubscription` (silent push) with a poll on `.active` as fallback (push is best-effort).
- `CKDatabase` / `CKRecord` appear only in `CloudKitSecretsTransport.swift` (rules check `ck-single-adapter`).
- The `cache-key` Keychain item is never uploaded and never synchronizable (`KeychainSyncPolicy.sourcesOnly` covers accounts with prefix `source.` only).
- Keychain: iPhone↔iPad convenience sync of `source.*` items via a one-time restart-safe migration (`migrateToSynchronizable`); TV does not rely on it. Deletes: sync ON uses the any-variant query (removes synchronizable + device-only copies); sync OFF uses the device-only-variant query and leaves synchronizable copies alone.

## 9. Privacy text (D2)

`PRIVACY.md` (Task 10) must state, in the same release as the first synced byte: preferences, source metadata (names, hosts, usernames — never URLs with credentials) and match overrides sync through the user's own iCloud (KVS); source credentials are stored in the user's own iCloud (a CloudKit private-database record whose payload is a CloudKit encrypted field, and, between iPhone/iPad, iCloud Keychain), protected in transit and at rest by Apple; the text must NOT claim that only the user can read them — Apple's exclusive-key-access guarantee applies only when the user has Advanced Data Protection turned on, so the policy says credentials are end-to-end protected only with Advanced Data Protection and otherwise protected by Apple's standard iCloud encryption; the developer has no access and no data is sent to any other party; sync can be turned off, which keeps local data and leaves existing cloud copies in place; plus an updated Effective date. App Store privacy disclosure updated to match. `PrivacyInfo.xcprivacy` unchanged (KVS is not a required-reason API; no `UserDefaults`).

## 10. Entitlements (Task 10)

All three targets: `com.apple.developer.ubiquity-kvstore-identifier = $(TeamIdentifierPrefix)com.emeraldpi.spotter` (explicit, not `$(CFBundleIdentifier)`, so iOS + tvOS share one store); `com.apple.developer.icloud-container-identifiers = [iCloud.com.emeraldpi.spotter]` and `com.apple.developer.icloud-services = [CloudKit]` (no Drive/Documents); `keychain-access-groups = [$(AppIdentifierPrefix)com.emeraldpi.spotter]` (today's default group — existing items stay readable). `release-check.sh` gains a signed-archive entitlement check; simulator green alone is insufficient (reviewer B10).

## 11. Owner preflight checklist (agents cannot do these)

Developer portal / signing (do BEFORE the first Xcode Cloud build from this branch's merge — managed profiles fail to sign otherwise):

- [ ] (a) On App ID `com.emeraldpi.spotter`, enable **iCloud → Key-value storage** and **iCloud → CloudKit**, and create/assign the CloudKit container `iCloud.com.emeraldpi.spotter` (private DB only is used; no iCloud Documents). Regenerate/refresh provisioning so Xcode Cloud managed profiles include both.
- [x] (b) D1–D6 answered 2026-12-01 (see §4).
- [ ] (c) Review and accept the `PRIVACY.md` + App Store privacy disclosure update (D2) before release.
- [ ] (d) **CloudKit production schema (Task 10, before release).** In the CloudKit Dashboard deploy the Development schema to **Production**: record type `SpotterSourceSecret`, the `payload` field as an encrypted field, and a queryable index on `sourceID`. Then verify secret delivery (iPhone → TV, no manual entry) on a **production-signed build** (TestFlight). A Development-only schema makes TestFlight/App Store builds fail to fetch or save secrets.

Device checks (non-gating, same Apple ID, run at Task 10; record in `docs/superpowers/verification/2026-12-01-icloud-sync.md`):

1. iPhone adds a source → iPad AND Apple TV show it playable with NO manual entry (CloudKit secrets arrival; TV writes its local Keychain). Manual TV entry stays as a fallback and must not duplicate the row.
2. Offline rename on both sides → one conflict row; resolution converges everywhere.
3. Delete with sync ON removes everywhere including secrets; with sync OFF removes locally only (D3) — other devices keep the source playable, the iCloud Keychain copy is untouched and no CloudKit write/delete is queued.
4. Sign-out works locally; sign-in resumes pull-only-then-edit (D4).
5. Upgrade from the current build keeps every source playable (Keychain migration report).
6. TV purge/reinstall restores list + secrets and re-downloads; sync consent OFF survives a purge (§7). Also: sync consent OFF (flag present) survives; a locked-device launch holds sync rather than defaulting ON.
7. Xcode Cloud TestFlight build signs with KVS + CloudKit entitlements (re-check on a signed archive).
8. After the production schema deployment (preflight (d)), a TestFlight (production-signed) build delivers secrets iPhone → TV; this is the only check that proves the Production schema is right.

## 12. Task map

Task 1 CloudSync target/stamps/envelope/budget → Task 2 preferences → Task 3 sources → Task 4 overrides → Task 5 KVS seam + local state → Task 6 SyncEngine → Task 7 secrets transport + Keychain policy + binding gate → Task 8 store hooks → Task 9 SyncCoordinator + wiring → Task 10 entitlements, privacy, gates, verification record, owner device checklist. Execution per `AGENTS.md` (coders `claude-agent/sonnet`, reviewers `openai/gpt-6.2-sol#max`).
