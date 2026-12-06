# Sync gate fix: cloud-contact readiness and zero-stamp seeding

Status: **AMENDED per plan review, awaiting owner sign-off** (planner `claude-agent/opus`; plan review
`openai/gpt-6.2-astra` → APPROVE WITH CHANGES, 8 items, all folded below. The adversarial gate was cancelled as
redundant by the owner 2026-12-06 — no adversarial review was run). No product code changes until the owner signs off.
Base: local `main` @ `4bd1c06` (unpushed). Rollout: local `fix:` commits only. **Never push or merge to `main` without the owner's explicit order.**

## 1. Problem (proven, see `docs/superpowers/verification/2026-12-05-sync-diagnostics.md` → "Probe outcome")

- `SyncEngine.cycle` returns at `guard initialSyncSeen` until an `.initialSync` notification arrives **in this process**
  (`initialSyncSeen` is reset by `start()` and by `applySwitch`). In the field, follow-up launches observe no fresh
  `.initialSync`: the one event the gate waits for is, in practice, delivered once and then never again, and it may
  never fire against a virgin store. Once that event is missed, every later launch is gated. The engine never writes,
  so no other device ever gets a `.serverChange`, and the loop seals itself. (No universal Apple guarantee is claimed
  or needed — only the observed device behavior plus the probe result. In particular the plan assumes nothing about
  whether every peer receives `.serverChange` during repair; the convergence pins prove what this implementation does.)
- The KVS transport works: a DEBUG seed written by the Apple TV appeared in the iPhone's local cache with zero notifications.
- A second instance of the same deadlock: `.accountChange` forces `applySwitch`, which closes the gate again and waits for an
  `.initialSync` that need not follow. Apple documents that on `NSUbiquitousKeyValueStoreAccountChange` the local values
  "have been replaced with those from the new account", so that event is contact in itself.

### Finding the orchestrator should know (it changes the field-state analysis)

The DEBUG probe (`seedCloudOnceLocked`) wrote **raw document bodies, not `SyncEnvelope`s**. `SyncEnvelope.read` decodes a
`schema` header first, so those bytes classify as `.malformed`. The engine already treats malformed bytes as empty and overwrites them
(`readRemote`: "unreadable bytes are treated as empty and overwritten"). So today both KVS copies hold bytes that **no engine can read**.
After the fix, the first device to pass seeds over them. The "TV's empty seed must not clobber the phone's library" constraint still
has to hold for a correctly enveloped empty seed (a future virgin TV), so both shapes are pinned (H1, H1b).

### Second premise correction

Today the engine's empty-remote first-join path does **not** seed with a zero stamp. It seeds with a **real** stamp
(`SyncEngine.swift:609`, `:639`, `:672`). The zero `dummy` stamp (`:551`) is only the diff *baseline* for `fresh` reports. This plan
moves the seed onto a zero stamp, as the brief asks, and §3.3 explains why that is the safe choice for a write made without reading.

## 2. Design summary

1. **Readiness = cloud contact, not a fresh handshake.** The pass gate opens for the current contact epoch when the first of these
   holds (all are evaluated after the account check, as today):
   - **signal**: an `.initialSync`, `.serverChange` or `.accountChange` delivered since the last `start`/switch;
   - **cached content**: any allowlisted key has bytes in the local KVS cache (readable, newer-schema or malformed). Trusted only
     when no account switch was applied since `start` (see §3.4);
   - **settled**: the coordinator's one-shot contact wake fired for this epoch (default 10 s after the launch's first
     `synchronize()` request) while nothing else opened the gate, i.e. a genuinely empty account or a cache that never filled.
     **Wake wording (review round 2):** the wake is NOT limited to the no-contact case. It stays armed while the engine
     `needsContactWake`: no contact yet, OR contact through a partial cache while some virgin key has not been PROCESSED by a
     completed pass (a stored document or its own delivery; byte presence alone does not count, so a sibling that fills the
     cache silently is still read and joined). Settling authorizes the remaining virgin keys; it never overwrites a readable one.
   Once found, the reason is **latched** for the epoch (no flapping if the cache empties without an event). `start()` and every
   `applySwitch` start a new epoch and clear the latch.
2. **Zero-stamp seeding, per key, production code.** A key is seeded only when it has **no known content**: no stored document
   (`state.documents[key] == nil`) **and** no readable remote body (absent or malformed; never newer-schema). The seed is the
   current local snapshot's `*.seeded(from:stamp:)` at `SyncStamp(millis: 0, counter: 0, device: state.device)`, wrapped in the
   normal envelope and pushed through the normal `plan`/`push` path, which means the account fence, push hold, budget and quota
   rollback all apply. Pre-join deletions keep their **real** stamps as tombstones over the seed. Seeding is idempotent: after the
   first pass the key has a stored document, so it is never seeded again, and the byte-compare skips a no-op write.
3. **Per-key blind-write bound (review item 5).** A key with readable content is processed (join/merge) immediately and never seeded.
   A key with truly absent cache is NOT written until either its own delivery arrives or the epoch's settle fallback fires — one
   cached key never authorizes writes to absent siblings. A readable-but-stale cache may only add through merge, never overwrite.
   Returning devices with stored documents run the merge path unchanged; seeding never runs when stored docs exist. No timer proves
   the server empty; repair needs a holder of the missing content to participate (documented limitation, pinned by the
   delayed-sibling and surviving-replica tests in §6.2).
4. **Join refinement for scalar registers (Option B, recommended).** `PreferencesSyncDocument.joining` keeps the cloud's
   appearance/channel-hours/guide-hours **unless** the cloud register is a seed (`stamp.millis == 0`) holding the field's default
   while the local value is non-default. In that case the local value is adopted at the join stamp. Real-stamped cloud values stay
   "established" exactly as today. The same non-default-wins rule applies inside merge when **both** sides are seed-stamped
   (seed-vs-seed: non-default beats default in either direction; tie broken by device UUID, deterministic); any ranking change is
   confined to seed scalars, separate from credential-pair encoding. Without this, a virgin TV's zero-stamp seed would reset the
   phone's appearance and intervals to defaults on join (see §3.2). Both arrival orders pinned.
5. **Coordinator account-change barrier (final behavior, rounds 2-5).** An `.accountChange` is ANNOUNCED synchronously at
   the handler's entry, before it waits for the serial gate: the coordinator records a `PendingSwitch` (increasing id) and the engine
   gets `accountChangeAnnounced(id:)` (its write fence then refuses every push, same fingerprint or not) and
   `persistAnnouncedSwitch(id:)` (a durable marker, applied by `SyncEngine.start` after a crash or relaunch, with the replaced
   cache untrusted). Every write-capable coordinator path drains the pending switch FIRST (`runPendingSwitchLocked`); a blocked
   delivery keeps it parked and fenced. An edit still unreported is recorded durably WITHOUT a pass or a push
   (`SyncEngine.recordLocalEdit`: it survives a relaunch and never lifts the hold), then `remoteChanged(.accountChange,
   announcement:)` forces the switch (hold, dropped bases, new epoch) and runs pull-only; `pendingSwitch` is cleared only after
   the hold is installed, so the outbound fences stay on through the handoff. Only a NEW explicit edit releases the hold.
   **Each announcement is consumed exactly once:** any switch (the forced one, a fenced in-flight push, a probe-detected
   fingerprint change) consumes every announcement known at that moment, a later request to apply a consumed announcement is a
   no-op (one epoch bump), and a late persist of a consumed announcement never resurrects the marker. The sync-OFF branch obeys the
   same rule: a consumed announcement received while off is not remembered, a genuinely new one is. Pinned with identical
   fingerprints, replaced cache and an open gate, sampling after the real handler completion (zero writes), with queued-pass,
   blocked-delivery, in-flight-pass and relaunch cases.
6. **Secrets interplay (review item 2).** Seeded KVS docs must not satisfy `isLocalPlaceholder`
   (`SyncCoordinator+Secrets.swift:235`, `server.millis == 0 && username.millis == 0`). Seeded credential pairs carry a reserved
   seed marker distinct from local-only placeholders; `ensureUploaded` treats seed-marked pairs as needing upload;
   `commitValidated` (app gate) and `SecretSyncService.commitValidated` validate only after a real publish; `reconcilePairs`
   never auto-revalidates a seed-marked pair on a remote connection change (it must block instead). A settle-established binding
   triggers the normal secrets work after the gate releases, with no extra notification or foreground transition. Tests prove both
   directions: the full-library phone seeds over malformed bytes and the TV actually obtains matching credentials (not just
   sources); a subsequent remote connection change blocks the old credentials rather than revalidating them.
   **Credential replay (final behavior, round 5):** `SecretSyncService.publish(persistIntent:)` makes the intent's exact stamp durable
   before anything is sent. After a crash `ensureUploaded` calls `replay`, which never mints a newer stamp: an intent CloudKit
   already holds is confirmed (watermark advances, nothing rewritten); one that never landed is retried with the SAME stamp
   (through the per-record outbound fence); WRITE-AHEAD is strict: the record is enqueued only after the save of that exact stamp
   reported success (a failed save sends nothing and the retry reuses the stamp; replay leaves a source alone while its intent is
   being persisted); a strictly newer peer record is never overwritten (it is returned as the winner for
   `receive`); an unreachable cloud leaves the intent owed for the next cycle.
7. **Remove the probe** completely (§5.6).
8. **Diagnostics:** one new Status row, "Cloud contact" (reason or waiting). The waiting help keys on "no contact yet" instead of
   "no handshake", because a healthy device may never see a handshake again. The v4 rows (`lastKVSNotification`,
   `lastSynchronizeAt`) stay as they are. Copy (owner review): `.initialSync` "Handshake received", `.signal` "Change
   received", `.cachedContent` "Found iCloud data on this device", `.settled` "Wait elapsed without an iCloud signal",
   `nil` "Waiting for iCloud" (review item 8: no "started fresh" claim — it can be false on a returning or push-held device).
   The handshake row stays factual ("Not seen"); the footer no longer promises a handshake is coming. The snapshot gains ONLY
   `cloudContact` — no redundant awaiting field; waiting derives from `nil`. The engine keeps computed `isAwaitingCloudContact`.

`initialSyncSeen` stays, as a fast-path signal and a diagnostics fact (the "First iCloud handshake" row). It no longer gates on its own.

## 3. Correctness analysis (the non-negotiables)

### 3.1 LWW union must not clobber

- Sets and sources are CRDT joins. A zero-stamp seed loses every per-field comparison to any real stamp and ties only with another
  zero seed (tie broken by device UUID, deterministic). A device holding stored documents that receives a seed merges it
  (`SourcesSyncMerge.merge`, `merged(with:)`, `OverridesSyncMerge.merge`), so nothing it held is lost and every real-stamped value
  wins.
- **Server-level LWW risk (inherent to KVS, unchanged in kind):** `NSUbiquitousKeyValueStore` resolves a key by write time. The
  per-key bound in §2.3 shrinks the blind window to exactly one case: seeding a key whose cache reads empty after the settle
  fallback, where the server in fact holds content the cache never downloaded. The healing path: every device with stored
  documents gets `.serverChange`, merges the zero seed into its own state and pushes the union back. Because the seed is
  zero-stamped, every real value, tombstone and register on the healing device beats it. **Residual loss** happens only if the
  overwritten content's sole holders are gone (uninstalled or reset) **and** this device's cache was stale at seed time. This is
  open question Q1, with the review recommendation adopted: 10 s is an injectable fallback policy, not evidence of contact;
  `synchronize() == true` is never treated as delivery proof.

### 3.2 Empty seed vs full library (the field case)

- The phone launches with a cache holding the TV's (malformed) bytes. Cached content opens readiness, there is no stored doc and no
  readable body, so the phone **seeds its full library** at zero stamps and overwrites the malformed bytes. The TV then gets
  `.serverChange` (or finds the bytes in its cache at next launch) and **joins**: `joining(empty)` adds nothing, its stored doc
  becomes the phone's, and the outcome delivers the library.
- With an **enveloped** empty zero seed from a virgin TV already in the cloud, the phone joins (it does not seed). Sources,
  favorites, hidden leagues and league-order members are unioned in at real stamps. The scalar registers follow §2.4: the TV's
  seeded defaults lose to the phone's non-default values. Pinned by H1 and P4.
- **Seed vs seed:** two virgin devices that both seed at once resolve scalars by the §2.4 rule (non-default wins either direction,
  UUID tie-break), pinned in both arrival orders (P12). Operational mitigation for the owner's rollout: phone first, wait for
  "Up to date", then the TV.

### 3.3 Why zero stamp (and not real) for a seed

A seed is written without a read of the server copy. With real stamps, a blind seed's defaults would *outrank* older real
choices on the healing device: appearance, intervals and orders would reset. Its inserts would also outrank older tombstones,
so a favorite another device removed would come back. With zero stamps the seed is pure filler: it fills only what nobody has
written. That is the property a write made without reading the server copy needs.

### 3.4 Account switch (D4) still resets to pull-only

- `applySwitch` clears bases, conflicts and the old problem, installs the push hold and stores the fingerprint — but it
  **retains documents**. A post-switch pull-only pass may therefore install a new sources base, construct a local document and
  deliver remote changes even with the hold set. The review-corrected invariants: distinguishable A/B content must show no reuse
  of A's conflict base, a correct B-side pull, a durable fingerprint and hold, and zero outbound writes (not "bases gone", "no seed
  constructed", "stores keep their content" as blanket claims).
- It also starts a new contact epoch (latch cleared, `switchedSinceStart = true`).
- After a switch, **cached content does not count** (conservative: the cache could predate the system's replacement). Readiness
  then needs a signal (`.accountChange` itself qualifies: Apple documents that the values were replaced) or the settle wake.
- Seeding is a push, and the push hold blocks it. So **no seed and no write happen after a switch until the next explicit local
  edit**, exactly as D4 says. The push fence still re-checks the account right before any write.
- The fixed second deadlock: `.accountChange` → switch → contact by that same event → pull-only pass → hold. Pinned by H4 and the
  rewritten `SyncEngineRound2Tests.anAccountSwitchResetsAPreviouslyOpenGate`. The write-side barrier in §2.5 closes the
  same-fingerprint hole at the coordinator boundary (review item 4).
- Disabled path: remembers `.initialSync` only (as today). `.serverChange` while off is NOT retained as a signal; a detected
  switch clears any remembered signal on re-enable, and an unobserved same-fingerprint switch cannot be ruled out — the cache or
  the bounded wait suffices on return (review Q8).

### 3.5 Deletions and tombstones survive seeding

- Coordinator `pendingDeleted` → snapshot `deletedSources` → `recordReported` → engine `pendingDeletes` (persisted in `bases`,
  bound to the fingerprint). Handoff warning (review item 1): `publishLocalLocked` subtracts `lastProvidedDeleted` from the
  coordinator's `pendingDeleted` on **any** non-nil outcome, including a closed-gate one — H5 must verify the engine's durable
  `pendingDeletes` survive that handoff, including a failed push and retry.
- The zero-stamp seed path applies them as **real-stamped** tombstones over the seed (the existing loop
  at `SyncEngine.swift:595–606`, unchanged). Their pins are tombstoned at the real stamp too (`:676–678`, unchanged).
- A tombstone always beats a zero-stamped record (`isLive`: tombstone strictly newer than `latestStamp`), so a zero-stamp seed
  from a *stale* device cannot resurrect a source another device deleted. The same holds for favorite and hidden-league
  tombstones (element-set rule), for pins, and for exclusions (no tombstones, 7-day union, unchanged).
- `pendingDeletes` are forgotten only once tombstones have landed (`tombstonesLanded`, unchanged).
- **Known unchanged semantics (Q3):** on a *join*, a local-only favorite whose key the cloud tombstoned is re-inserted at a real
  stamp (`PreferencesSyncDocument.joining`: absence-is-never-deletion). This plan does not change it; it is reachable today on any
  second-device join, and the cached-content join does not make it newly reachable in a harmful way (pinned: P5 distinguishes
  stored-document merge from join). Sources and pins avoid re-adding tombstoned IDs on first join. Keep the 90-day tradeoff (Q7):
  a missing tombstone cannot suppress an old member, including one in a fresh seed; seeding is never claimed to prevent
  resurrection once the deletion evidence is gone.

### 3.6 Fresh install joining a seeded cloud

The cache has content, so readiness opens (no wait). With no stored docs, the existing first-join path runs: `cloud.joining(local)`
for sources/prefs/overrides, then merge and push of the difference. Identical to a normal second device. Pinned by H2.

### 3.7 No blind overwrite of unknown remote content

- Newer-schema keys: never seeded or overwritten (`!remote.newer` guards, unchanged).
- Readable remote bodies: always joined or merged, never seeded.
- Malformed bytes: count as cache content for readiness, and may be seeded over — but only under the §2.3 per-key rule (the key's
  own cache is present, or its delivery arrived, or the epoch settle fired). Truly absent siblings wait. This is the probe's leftover.
- Empty cache: seeded only after the settle wake or on a signal (an empty `.initialSync` or `.accountChange` means an empty account).

### 3.8 Secrets interplay (review item 2)

Seeded KVS docs flow through the same `plan`/`push` path as any write (account fence, push hold, budget, quota rollback), but the
credential pairs inside a seeded doc must be distinguishable from local-only placeholders everywhere the secrets path branches:
the `isLocalPlaceholder` definition (`SyncCoordinator+Secrets.swift:235`), `ensureUploaded` (`:145`), `publish` (`:158`) and
`reconcilePairs` (`:37`), and the commit gate (`SyncCoordinator+Gate.swift:28,42`). A settle-established binding triggers the
normal secrets work after the gate releases (the coordinator calls the secrets cycle after a settle pass lands bindings), with no
extra notification or foreground transition required. Both-direction pins in §6 prove credentials actually arrive and that a later
remote change blocks rather than revalidates.

## 4. Seams and code shape

### 4.1 New pure type: `SpotterKit/Sources/CloudSync/SyncContactGate.swift`

```swift
/// Why the engine considers this device in contact with the iCloud key-value store (diagnostics + gate).
public enum SyncContactReason: Sendable, Equatable { case initialSync, signal, cachedContent, settled }
```

`SyncContactReason` goes in its own file, `SyncContactReason.swift`, under the one-type-per-file rule. `SyncContactGate.swift`
holds:

```swift
/// Pure readiness decision. Precedence: initialSync > signal > cachedContent > settled.
struct SyncContactGate: Sendable, Equatable {
    var signal: SyncContactReason?       // .initialSync or .signal, set by notifications this epoch
    var settled = false                  // the contact wake fired for this epoch
    var cacheTrusted = true              // false after an account switch this process
    private(set) var latched: SyncContactReason?
    mutating func evaluate(cacheHasContent: Bool) -> SyncContactReason?   // latches the first non-nil result
    mutating func reset(cacheTrusted: Bool)                               // new epoch
}
```

### 4.2 `SyncEngine.swift`

- State: replace the gating role of `initialSyncSeen` with `private var contact = SyncContactGate()` and
  `public private(set) var contactEpoch = 0`. Keep `initialSyncSeen` (set on `.initialSync`, reset at start/switch; diagnostics).
- Public API:
  - `isAwaitingInitialSync` → **renamed** `isAwaitingCloudContact` (`started && contact.latched == nil` after the latest
    evaluation). Mechanical rename at every call site (§5.4).
  - `public var cloudContact: SyncContactReason?` (diagnostics).
  - `public func settleContact(epoch: Int, local: SyncSnapshotProvider) async -> SyncEngineOutcome?`: under the serial gate;
    inert unless `started && epoch == contactEpoch`. Sets `contact.settled = true`, then the same body as `refresh`
    (`recordReported`, `checkAccount`, `cycle`). An account switch detected here bumps the epoch, so the settle is void and the
    gate stays closed.
  - `hasSeenInitialSync` kept.
- `start`: `contactEpoch += 1; contact.reset(cacheTrusted: true)`.
- `applySwitch`: `contactEpoch += 1; contact.reset(cacheTrusted: false)` (alongside the existing resets).
- `remoteChanged` (enabled path, after `checkAccount`): `.initialSync` → `contact.signal = .initialSync`, `initialSyncSeen = true`;
  `.serverChange` / `.accountChange` → `contact.signal = contact.signal ?? .signal`. Disabled path: unchanged (`.initialSync`
  remembered; `.accountChange` sets `pendingSwitch`).
- `cycle` gate (replaces `:524–528`):
  ```swift
  let cacheHasContent = SyncKeys.all.contains { kvs.data(forKey: $0) != nil }   // after the fingerprint guard: no call when unavailable
  guard contact.evaluate(cacheHasContent: cacheHasContent) != nil else { availability = .syncing; if switchUnsaved { await persist() }; return stamped(SyncEngineOutcome()) }
  ```
- Seed path (first-join branches), with `let seedStamp = dummy` (zero stamp, this device):
  - Sources (`:588–611`): `cloud = remoteSources.body ?? SourcesSyncDocument.seeded(from: [], stamp: seedStamp)`; tombstone loop
    unchanged (real stamps); then `merged = remoteSources.body == nil ? seed(kept, seedStamp) with cloud.tombstones : cloud.joining(kept, stamp: stamp)`.
  - Preferences (`:637–639`): `remotePrefs.body?.joining(local.preferences, stamp: stamp) ?? .seeded(from: local.preferences, stamp: seedStamp)`.
  - Overrides (`:665–678`): `?? OverridesSyncDocument.seeded(from: ownPins, stamp: seedStamp)`. Deleted-source pin tombstones stay at `stamp`.
  - `let stamp = await stamp()` remains in each branch (tombstones and join additions need it; write-ahead unchanged).
- Doc comment "Contract for the coordinator" bullet 5 rewritten to describe contact readiness and the wake.

### 4.3 `PreferencesSyncDocument.swift` (`joining`, plus merge for seed-vs-seed)

After the existing body: for `appearance`, `channelsHours`, `guideHours`, if `doc.<reg>.stamp.millis == 0 && doc.<reg>.value == default
&& local.<value> != default`, then `doc.<reg> = LWWRegister(value: local.<value>, stamp: stamp)`. Defaults come from
`AppearancePreference.system`, `SourceRefreshIntervals.defaultChannelsHours`, `.defaultGuideHours`. Update the doc comment.
`favoriteOrder`/`leagueOrder` are unchanged (their append rule already covers an empty seeded order). The same non-default-wins
rule applies inside merge when both sides of a scalar register are seed-stamped (device-UUID tie-break); confined to seed
scalars, separate from credential-pair encoding.

### 4.4 `InMemoryCloud.swift` (test fake; public, used by tests and the demo)

Add `public func silentlyPrefilledDevice() -> InMemoryKeyValueSyncStore`. The new device's local cache equals the server **now**,
no `.initialSync` is pending, and later server changes deliver as usual. It models "the values were already in the cache at
launch and the system never said so" (the proven field shape). One method, no new type. `InMemoryKeyValueSyncStore` gains an
internal `prefill(from:)` used only by it.

### 4.5 Coordinator: contact wake (review item 3)

- `Spotter/Stores/SyncCoordinator.swift`:
  - New init parameters `contactWait: Duration = .seconds(10)` and
    `contactSleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }`. They are separate
    from the debounce `sleep` so existing `ManualSleeper.pending`/`fire()` expectations do not change.
  - Stored `@ObservationIgnored var contactWakeTask: Task<Void, Never>?`.
  - `startLocked`: rename `engine.isAwaitingInitialSync` → `isAwaitingCloudContact` on the synthesize branch. Delete the
    `#if DEBUG KVSSeedOnceFlag` hook. The dirty tail calls `publishLocalLocked` (the gate is already held here), not
    `publishLocal`. Arm the wake once, after the first `synchronize()` request (see below).
  - `remoteLocked`: the `.accountChange` / pending-switch barrier from §2.5 goes here, before any write-capable flush.
  - `stop()`: cancel `contactWakeTask` (a cancelled task never clears a successor's handle: compare identity before nil-ing).
  - Delete `seedCloudOnceLocked` / `seedCloud` (the whole `#if DEBUG` block).
- New `Spotter/Stores/SyncCoordinator+ContactWake.swift` (extension, existing `+X` convention), with a single arming rule —
  arm only after an eligible request, once per epoch, replacing any superseded task:
  ```swift
  /// Arms the one contact wake for the current epoch: after `contactWait`, the engine is told the wait settled
  /// (an empty or silent store), under the serial gate, local edits first. Armed only while eligible; one live
  /// wake per epoch; a stale wake can never run a current-account pass.
  func armContactWake() {
      guard !isInert, started, isEnabled, engine.isAwaitingCloudContact, contactWakeTask == nil else { return }
      let epoch = engine.contactEpoch, wait = contactWait, sleep = contactSleep
      contactWakeTask = Task { [weak self] in
          do { try await sleep(wait) } catch { return }
          guard let self, !Task.isCancelled else { return }
          await self.gate.run {
              guard !self.isInert, self.started, self.isEnabled, epoch == self.engine.contactEpoch else { return }
              await self.publishLocalLocked(rebind: true)
              guard self.isDeliveredOrNone else { return }
              if self.engine.settleContact(epoch: epoch, local: self.snapshotProvider) == nil { return }
              await self.apply(await self.engine.settleContact(epoch: epoch, local: self.snapshotProvider), rebind: true)
          }
          if self?.contactWakeTask?.isCancelled == false { self?.contactWakeTask = nil }
          // No self re-arm here: the next arm comes from a new eligible request or a switch that reopened the wait.
      }
  }
  ```
  Arm points (and only these): end of `startLocked` after the first request, and end of `remoteLocked` when the change was
  `.accountChange` (or set a pending switch) and the new epoch is still waiting. Honor `apply`'s rebase return as `refreshLocked`
  does. No GCD, `Task.sleep(for:)` only, no polling beyond one wake per epoch.
- `SyncCoordinator+Diagnostics.swift`: snapshot gains `cloudContact: engine.cloudContact`.

### 4.6 Diagnostics presentation (`Spotter/Features/Diagnostics/`)

- `SyncDiagnosticsSnapshot`: add `cloudContact: SyncContactReason?` (keep `initialSyncSeen`). No other new field.
- `SyncDiagnosticsPresentation`: a new Status row "Cloud contact", directly after "First iCloud handshake". Values (new copy,
  owner review): `.initialSync` "Handshake received", `.signal` "Change received", `.cachedContent` "Found iCloud data on this
  device", `.settled` "Wait elapsed without an iCloud signal", `nil` "Waiting for iCloud". `showsWaitingHelp` becomes
  `isEnabled && accountSignedIn && cloudContact == nil`. The handshake row stays factual; the footer no longer promises a
  handshake is coming (review item 8).
- `Spotter/Preview Content/SyncPreviewData.swift` (DEBUG): fixtures gain `cloudContact` (the stuck fixture keeps `nil`).
- iOS and TV views render sections generically, so no view change.

## 5. Files

### 5.1 New
- `SpotterKit/Sources/CloudSync/SyncContactReason.swift`
- `SpotterKit/Sources/CloudSync/SyncContactGate.swift`
- `Spotter/Stores/SyncCoordinator+ContactWake.swift`. It is shared with tvOS, so add `Stores/SyncCoordinator+ContactWake.swift`
  to the `…0104` exception set in `Spotter.xcodeproj/project.pbxproj`. The siblings sit in the quoted form
  (`"Stores/SyncCoordinator+Diagnostics.swift",` …). Insert `"Stores/SyncCoordinator+ContactWake.swift",` in sorted position
  before `+Diagnostics`, and confirm through `SpotterTV.SwiftFileList` that it compiles for tvOS.
- `SpotterKit/Tests/CloudSyncTests/SyncContactGateTests.swift`
- `SpotterKit/Tests/CloudSyncTests/SyncEngineContactTests.swift`
- `SpotterTests/SyncGateFixTests.swift` (hosted)

### 5.2 Changed
- `SpotterKit/Sources/CloudSync/SyncEngine.swift` (§4.2)
- `SpotterKit/Sources/CloudSync/PreferencesSyncDocument.swift` (§4.3)
- `SpotterKit/Sources/CloudSync/InMemoryCloud.swift`, `InMemoryKeyValueSyncStore.swift` (§4.4)
- `Spotter/Stores/SyncCoordinator.swift`, `SyncCoordinator+Diagnostics.swift`, `SyncCoordinator+ContactWake.swift` (§4.5),
  `SyncCoordinator+Secrets.swift` + `SyncCoordinator+Gate.swift` (seed-marker distinction at the `isLocalPlaceholder`
  definition, `ensureUploaded`/`publish`/`reconcilePairs`, and the commit gate — §2.6/§3.8; coder names any further touched
  spots in the commit message)
- `Spotter/Features/Diagnostics/SyncDiagnosticsSnapshot.swift`, `SyncDiagnosticsPresentation.swift`, `Spotter/Preview Content/SyncPreviewData.swift` (§4.6)
- `SpotterTests/SyncCoordinatorHarness.swift`: `contactSleeper = ManualSleeper()` passed as `contactSleep`, plus an optional
  `prefilledSilently: Bool` that uses `cloud.silentlyPrefilledDevice()`.
- `docs/superpowers/verification/2026-12-05-sync-diagnostics.md` (gate-fix section) and `AGENTS.md` (Decision log + Gotchas,
  same commit).

### 5.3 Deleted (the probe)
- `Spotter/App/KVSSeedOnceFlag.swift`
- `Spotter/Stores/SyncCoordinator.swift`: the `#if DEBUG` hook and the `#if DEBUG` seed block.
- `Spotter.xcodeproj/project.pbxproj`: the `App/KVSSeedOnceFlag.swift,` line in the `…0104` exception set.
- Exit check: `grep -rn "KVSSeedOnce\|seedCloudOnce" Spotter SpotterTV SpotterTests SpotterKit Spotter.xcodeproj scripts`
  returns nothing (the docs keep the history).

### 5.4 Mechanical rename `isAwaitingInitialSync` → `isAwaitingCloudContact`
`SyncEngine.swift`, `SyncCoordinator.swift`, `SyncTestDevice.swift` (`start(awaitInitialSync:)` keeps its name and behavior: it delivers an
empty `.initialSync` while waiting), `SyncEngineFixRoundTests`, `SyncEngineRound2/3/4/5Tests`, `SyncEngineTests`, `KeyValueFakeTests`
if referenced, hosted `SyncCoordinatorEditSafetyTests`. The rename changes no assertion semantics except where §6.3 lists a test.

## 6. Tests (Swift Testing, fixtures, no live network)

### 6.1 Package pins (new)
`SyncContactGateTests` (pure):
- P1: precedence, initialSync > signal > cachedContent > settled. Each opens alone; none of them means closed.
- P2: latch: once open, `evaluate(cacheHasContent: false)` stays open; `reset` closes it.
- P3: `cacheTrusted == false` ignores cached content but honors a signal or settle.

`SyncEngineContactTests` (InMemoryCloud + `SyncTestDevice`):
- P4: `PreferencesSyncDocument.joining` onto a zero-stamp default seed adopts local non-default appearance and intervals at the join
  stamp. Onto a zero-stamp **non-default** seed it keeps the cloud value. Onto a real-stamped default it keeps the cloud value (no
  change from today). Local default never overrides. Seed-vs-seed merge applies the same rule in both arrival orders.
- P5: cached content opens the gate with no notification; the device **joins** (B's records, favorites and `.dark` appearance survive, A's
  additions unioned), and no key's bytes are replaced by a seed.
- P6: an empty cache plus no signal waits (0 writes) through `refresh` and local edits. `settleContact(epoch:)` then seeds zero-stamped
  docs (every stored-document stamp in the seeded fields has `millis == 0`), with envelope `writer == device`. (Implemented in the
  zero-seed commit — §7 step 4, not before.)
- P7: `settleContact` with a stale epoch (after a switch) is inert and the gate stays closed.
- P8: seeding is per key. With the sources key readable and preferences absent, only preferences and overrides are seeded; sources is joined.
  A populated server with a partially delivered cache defers the absent sibling until its delivery or the settle fallback; a
  surviving replica repairs on refresh without a notification.
- P9: a newer-schema key is never seeded or written, even after settle.
- P10: malformed (raw, un-enveloped document) bytes in all three keys count as contact and are replaced by a seed. This is the probe's
  exact leftover, built with `SyncCoding.encode(<Doc>.seeded(...))` and no envelope.
- P11: a pre-join deletion survives seeding: the deleted source and its pin are tombstoned at a **real** stamp over the zero seed. A
  second device whose stale local list still holds that source (zero-seeded on its side) converges to deleted.
- P12: zero-seed vs zero-seed (two virgin devices, both settled) converges to identical documents. Sets and sources are unioned, scalars
  follow the §2.4 rule, deterministic over the seeded convergence harness (`SyncConvergenceRun`) with seeding included.
- P13: idempotence: a second `settleContact`/`refresh` after the seed writes nothing (byte compare).
- P14: `.accountChange` after an open gate: switch applied (bases dropped per the corrected invariants in §3.4 — conflict base not
  reused, B-side pull correct, fingerprint and hold durable), gate open by that event, pass pull-only (0 writes), and an edit
  afterwards lifts the hold and pushes. A probe-only fingerprint change (no event) with cached bytes stays closed until a signal or settle.
- P15: an unavailable account makes zero KVS calls, including the new cache-content check.
- `KeyValueFakeTests`: `silentlyPrefilledDevice` holds the server bytes, emits nothing, and later server changes still deliver.

### 6.2 Hosted pins (new, `SpotterTests/SyncGateFixTests.swift`, coordinator harness, `synthesizesInitialSync: false`)
- H1 **empty-seed vs full library**: the cloud holds an enveloped zero-stamp EMPTY seed from device TV. The phone (full library:
  sources, favorites, `.dark`, a pin, an exclusion) launches on `silentlyPrefilledDevice()` with no contact-wake fire. Expected:
  `availability == .upToDate`, `cloudContact == .cachedContent`, the cloud sources document holds every phone source, and
  favorites, pin and exclusion are present. The phone's local stores are unchanged (no deletion, no reset of `.dark`). The TV then
  receives `.serverChange` and its stores show the phone's library and `.dark`.
- H1b **the field shape**: same as H1 but with raw un-enveloped seed bytes (the probe's output). The phone seeds over them, and the
  TV joins after delivery.
- H2 **seed-then-join**: a virgin TV (empty cache, no signal) launches, stays `.syncing` with 0 writes, then `contactSleeper.fire()`
  makes it seed and reach `cloudContact == .settled` and up to date. A fresh-install phone with a full library on
  `silentlyPrefilledDevice()` joins: union, no clobber, and the phone's non-default scalars win (§2.4). After delivery the TV's
  stores match.
- H3 **gate no longer stalls when the cache has content**: the stuck-phone shape from `SyncDiagnosticsTests` (no signal ever,
  `lastKVSNotification == nil`) but with a prefilled cache. Expected: up to date at launch and the waiting help is not shown.
  Keep the existing stuck-shape pin (empty cache, wake not fired) asserting `cloudContact == nil` and the waiting help.
- H4 **account switch still resets**: after a joined state, deliver `.accountChange` with a new probe fingerprint. Expected: push
  hold set, bases gone, no write, stores keep their content (pull-only), and an explicit edit then pushes. The wake re-arms only
  if the new epoch is still waiting. PLUS the same-fingerprint case (review item 4): identical fingerprints, replaced cache, open
  gate — zero writes from barrier entry to pass exit; local edits made before the barrier survive via the deferred path.
- H5 **deletion before contact**: the user deletes a source while the gate waits (empty cache). After `contactSleeper.fire()` the
  seed contains the tombstone and the source stays deleted locally. `pendingDeleted` drains only after the push. The engine's
  durable `pendingDeletes` are verified to survive the coordinator handoff, including a failed push and retry (review item 1).
- H6 **wake lifecycle**: one wake per epoch (`contactSleeper.requests == 1` after launch), none when synthesis or a cached value
  opened the gate, `stop()` cancels it, and a `nil`/stale outcome from the wake is not applied. Plus: disable/re-enable, an
  unavailable→available transition, a blocked delivery, and a stop/switch parked behind the gate — each leaves exactly one live
  wake for the current eligible epoch and no stale pass behind it.
- Secrets both-direction pins (§2.6/§3.8): full-library seed → TV obtains matching credentials (assert the uploaded pair, not just
  sources); a later remote connection change blocks the old credentials (no auto-revalidation of a seed-marked pair).
- Quota while closed (review item 6): exercise quota independently while the gate is still closed; after `.serverChange` opens it,
  a quota notification cannot prove it would not have opened it.
- `SyncDiagnosticsTests`: add the "Cloud contact" row strings for each reason, the waiting-help rule on `cloudContact`, and that no
  secret appears in the new strings (extend the existing no-secret pin). These stay with the commit that introduces the snapshot
  fields (§7 step 8).
- Unchanged-cache no-op and nonempty B-side pull pins stay.

### 6.3 Existing tests intentionally rewritten (their premise was the bug — review item 6)
For each test below, the rewrite preserves the original scenario's preconditions (cache delivery and fault installation move so the
*original* situation is exercised under the new join-at-startup behavior); only the policy assertions change. Disk, rollback,
payload, pin-survival and restart assertions stay byte-for-byte unless the scenario itself moved them.
- `SyncEngineRound2Tests.aCachedValueAloneNeverOpensTheGate` → `aCachedValueOpensTheGateAndJoinsWithoutClobbering` (P5 shape).
- `SyncEngineRound2Tests.noReasonOtherThanInitialSyncOpensTheGate` → `serverChangeOpensTheGateButQuotaDoesNot` (quota still returns early).
- `SyncEngineRound2Tests.anAccountSwitchResetsAPreviouslyOpenGate` → the switch starts a new epoch, `.accountChange` is contact,
  the pass is pull-only, and the edit pushes (D4). Keep a **probe-only** switch case that actually returns at the closed gate, in
  addition to the immediate-`.accountChange`-contact case.
- `SyncEngineRound3Tests.aSwitchThatEndsInAClosedGateSurvivesARestart` → `aSwitchIsPersistedAndPullOnly`. Same disk assertions;
  `isAwaitingCloudContact` is false after an `.accountChange` (contact), and after a restart with no signal and cached bytes from
  the untrusted window it is still pull-only (`isPushHeld`).
- `SyncEngineRound3Tests.anInitialSyncRevealingANewFingerprintOpensTheGateOnThatEvent`: rename only (semantics hold).
- `SyncEngineFixRoundTests.startOnAPopulatedAccountBeforeDeliveryWritesNothingThenMergesAfterDelivery`: rename only. The empty cache
  without a wake still writes nothing, which is still the key safety pin.
- `SyncEngineFixRoundTests.aGenuinelyEmptyAccountProceedsOnceInitialSyncIsObserved`: rename only. Plus a sibling in P6 for the settle path.
- Concretely for the fault-ordering cases: `SyncEngineRound2Tests.aDeletionMadeBeforeTheFirstJoinKeepsTheSourceAndItsPinDeleted`
  calls `cloud.deliverPending()` **before** `start(awaitInitialSync: false)` — under the fix it would join at startup and the
  zero-write assertion would fail without exercising a pre-join deletion. Move the delivery (or fault installation) to restore the
  original scenario in each of: that test, the Round 3 deletion helper, the Round 4 pre-join paths, and the Round 5 failed-save/quota
  fixtures (in some of which the fault is injected only after the newly successful join — move the fault before the join).

- **Reviewer ruling (2026-12-06, fixture-only exception to §6.4):** `SyncEngineTests.newerSchemaKeyStaysByteIdenticalAndIsReported`
  gains exactly one line, immediately after `await a.start()` and before `clock.advance(5)`:
  `await a.deliver(KeyValueSyncChange(reason: .initialSync, keys: [SyncKeys.preferences]))`. The local edit and all three
  assertions stay unchanged. It models an account that holds only the populated preferences key; under §2.3 the initial-sync
  signal authorizes writing the absent sibling. Alternative B (synthesizing an `.initialSync` in the shared `start()` helper) is
  **rejected**: a partial cache alone does not establish that an initial sync occurred, and synthesizing it would mask the wait
  §2.3 requires; §5.4 and §6.4 stand for everything else.

**Rule for every other existing test:** none may change except by the §5.4 mechanical rename. If the zero-stamp seed breaks an
assertion that encoded the old real-stamp seed (for example an expected stamp ordering after a first seed), the coder **stops**
and reports the test, the assertion and why. The fix then goes back to the reviewers. No silent test edits.

### 6.4 Must keep passing unchanged (beyond the rename)
All of `SyncEngineTests`, `SyncEngineTwoDeviceTests` (incl. `threeDeviceSeededInterleavingsConvergeToIdenticalDocuments`),
`SyncEngineRound4Tests`, `SyncEngineRound5Tests`, `SourcesSyncTests`, `PreferencesSyncTests` (existing `joining` pins: real-stamped clouds),
`OverridesSyncTests`, `SyncLocalStateTests`, `SecretSyncServiceTests`, hosted `SyncCoordinatorTests`, `SyncCoordinatorEditSafetyTests`,
`SourcesSyncHookTests`, `PreferencesSyncHookTests`, `MatchSyncHookTests`, `SyncRebaseTests`, `SyncStatusPresentationTests`,
`SyncDemoArgumentTests`, `KeychainSyncMigrationTests`, `SyncEnabledFlagTests`. Counts after the fix must equal the baseline (package
382/29, hosted 696/92 — see §8 for how baselines are recorded) plus exactly the new tests. Report both numbers.

## 7. Implementation order (each step its own local commit; `swift test` before each SpotterKit commit)
1. `SyncContactReason` + `SyncContactGate` + P1–P3. `test: …` / `feat(sync): …`
2. `InMemoryCloud.silentlyPrefilledDevice` + fake pin.
3. Engine: contact gate, epochs, `settleContact`, signal handling, rename, §6.3 rewrites, P5–P10, P13–P15.
4. Engine: zero-stamp seed path + P6, P11, P12. Stop on any §6.3-rule breakage.
5. `PreferencesSyncDocument.joining` scalar rule (+ seed-vs-seed merge rule) + P4.
6. Secrets interplay (§2.6/§3.8) + both-direction pins. Files: `SyncCoordinator+Secrets.swift`, `SyncCoordinator+Gate.swift`
   (coder lists any further touched spots in the commit message).
7. Coordinator: wake (bounded per §4.5), probe removal, pbxproj (remove the probe line, add `+ContactWake`), harness, H1–H6 +
   secrets pins + quota-while-closed + delayed-sibling + surviving-replica pins.
8. Diagnostics row + presentation pins + preview fixtures (hosted diagnostics assertions live here).
9. Verification (§8), verification record, AGENTS.md Decision log/Gotchas. Final commit:
   `fix(sync): open the sync gate on cloud contact, seed virgin keys at zero stamps`.

## 8. Verification (review item 7)
Runners always pass an explicit derived-data dir and delete it afterwards (disk-pressure precedent, 2026-12-05). Save and check
exit statuses **before** deleting the derived data.

```bash
swift test --package-path SpotterKit                                   # exit 0; record the FULL count, plus the CloudSyncTests-only
                                                                       # function count separately (382 in 29 suites is the sync-suite
                                                                       # declaration count, not the package baseline — do not compare
                                                                       # the unfiltered run against it). Functions vs executions reported separately.
D=$(mktemp -d); SPOTTER_DERIVED_DATA=$D scripts/test.sh; echo "EXIT=$?"; rm -rf "$D"
#   Accept a mirror-only failure ONLY from the script's explicit post-success mirror diagnostic, not from exit 148 alone.
#   Compare hosted counts against baseline 696/92 + exactly the new tests (H1, H1b, H2–H6, secrets pins, diagnostics pins).
D=$(mktemp -d); scripts/release-check.sh "$D"; echo "EXIT=$?"; rm -rf "$D"    # 17 PASS incl. Release demo-string + tvOS compile
scripts/rules-check.sh                                                 # 22 PASS + 1 INFO (no-logging: no Logger/os_log; diagnostics rows only)
grep -rn "KVSSeedOnce\|seedCloudOnce" Spotter SpotterTV SpotterTests SpotterKit Spotter.xcodeproj scripts   # empty (no SpotterKit/.build recursion)
# Explicitly retired-literal check (release-check's DEMO_PATTERN does not cover it):
strings <iOS Release app> <tvOS Release app> | grep -c "SpotterKVSSeedOnce"  # 0 and 0, before cleanup
# Verify the new TV exception-set member against the compiled file list (SpotterTV.SwiftFileList), as in phase 7 task 16.
```

**tvOS: run the hosted TV unit tests, defer the full UI suite.**
```bash
D=$(mktemp -d); xcodebuild test -project Spotter.xcodeproj -scheme SpotterTV \
  -destination 'platform=tvOS Simulator,id=8D12AB7B-BBAA-418F-BE22-3F2A0879688C' \
  -derivedDataPath "$D" -resultBundlePath "$D/r.xcresult" -only-testing:SpotterTVTests; echo "EXIT=$?"; rm -rf "$D"
#   suite-level filter; check the executed count equals the baseline (no zero-run false pass). CORRECTION: the "98-function" label was wrong: 72 functions under SpotterTVTests/ + 5 shared PrivacyManifestTests = 77 functions (reviewer: 98 executions; this run: 77 executed records)
```
Why the 85-test TV UI run is deferred: no TV view, focus path or route changes. The new diagnostics row renders through the
already-audited generic `ForEach(section.rows)`. The coordinator change is exercised by the hosted iOS pins (shared file) and
compiled for tvOS by release-check. Two full TV UI runs filled the disk on 2026-12-05. The owner's device smoke (§9) covers the
real TV. If a reviewer requires the full run, run `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` alone, with nothing
else building, delete the dir after, and report the known `TVPlayerUITests` chooser flake separately if it recurs.

Subagent cleanup per AGENTS.md: delete every derived-data dir, result bundle and scratch copy; clear `/private/tmp/claude-<uid>/…/scratchpad`.

## 9. Rollout and owner checks
- **Commit hygiene note:** the round-3 fixes (items 1-3) landed as ONE combined commit (`4ba9e92`) because they share files in the
  coordinator and secrets code; rounds 2 and 5 are one commit per item.
- **Older-peer restriction (blocking, review round 2):** peers still on `origin/main` classify EVERY zero-millis connection pair
  as a local placeholder, so they treat this build's zero-stamp seeded pairs as placeholders and can revalidate old
  credentials after a connection change. Keep older sync-enabled peers closed (sync off or the app not running) until every
  device runs this build. Roll out the phone first, wait for "Up to date", then the TV.
- Stage on a local branch `fix/sync-gate-contact` branched from the commit this plan lands on (review item 7: no new commits on
  local `main` for this work unless the owner explicitly authorizes it). **No push** to `origin/main`
  (that ships TestFlight via Xcode Cloud) without the owner's explicit order.
- Update `docs/superpowers/verification/2026-12-05-sync-diagnostics.md` with a "Gate fix" section: the code SHA, gate counts, the
  probe removal and the malformed-bytes finding.
- Owner device sequence (dev builds, not TestFlight): (1) install on the **phone first**, open the app, then Sync Diagnostics:
  Cloud contact "Found iCloud data on this device", Status "Up to date", 3/3 keys. (2) Then the **TV**: Cloud contact "Change
  received" or "Found iCloud data on this device", and the phone's sources, favorites and appearance appear. Credentials follow
  through the existing CloudKit secrets path; "needs login" rows are expected until it lands. (3) Edit a favorite on each device
  and watch it arrive on the other. (4) Copy review of the new "Cloud contact" strings. (5) Actual credential arrival is checked
  on device (username autofill works on the TV's sources), not just sources.

## 10. Open questions for reviewers (all answered by plan review; pending owner sign-off)
- **Q1 (settle wait): accept 10 s as an injectable fallback policy, not evidence of contact** (`contactWait`/`contactSleep`
  injectable; `synchronize() == true` never treated as delivery proof; never wait indefinitely; per-key/lifecycle conditions in
  §2.3 apply).
- **Q2 (scalar tie between two simultaneous virgin seeds): preserve the non-default in seed-vs-seed too**, pin both arrival orders,
  keep ranking changes confined to seed scalars (§2.4, P4/P12).
- **Q3 (join re-inserts tombstoned favorites): keep existing policy, document it, pin stored-merge vs join distinction** (§3.5, P5).
- **Q4 (persisted vs derived readiness): derive each launch; persist nothing new.** The cache is the durable evidence; a persisted
  bit could go stale across an unobserved account change ( §3.4, P3).
- **Q5 (`initialSyncSeen` role): keep** as fast-path signal + diagnostics row (sole evidence of whether the handshake ever fires).
- **Q6 (cache trust after a switch): yes, distrust — including a switch detected by `start` itself** (`applySwitch` in `start`'s
  `checkAccount` path counts; §3.4).
- **Q7 (resurrection across the 90-day tombstone horizon): keep the tradeoff, document it; seeding does not widen it** (§3.5).
- **Q8 (`.serverChange` as contact while disabled): do NOT retain**; a detected switch clears the remembered signal on re-enable;
  cache or bounded wait suffices on return (§3.4).
