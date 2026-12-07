# Sync diagnostics verification

Status: implementation complete on local `main`, not pushed. **Verification pending owner checks below.**
Provenance: the owner device showed `Syncing…` stuck for 2+ minutes (iCloud Drive on, schema deployed, toggle
retried). Tracing showed `Syncing…` is the engine's first-handshake gate (`initialSyncSeen == false`), and nothing
in the app could say which gate was stuck. This record covers the diagnostics screen built to expose it.

## What it is

- Settings gains a "Sync Diagnostics" row (after Diagnostics, iOS + tvOS) pushing a read-only, redacted snapshot:
  Status (toggle, footer, account, first-handshake seen/not, last synced), Local state (pending/deferred/awaiting/
  uploads/conflicts/restored/push-hold counts), Key-Value Store (which of the 3 fixed keys are present),
  Secrets transport (last fetch, last subscribe, container, production-vs-development note). A stuck first
  handshake shows the waiting-help footer naming the exact checks (Drive, network, relaunch).
- Recording is behavior-preserving: the two `try?` sites (`fetchAll`, `subscribe`) now classify the already-
  swallowed error into a reason class + timestamp. Nothing new is thrown, retried, or awaited.
- No secret, record, URL, or Error ever reaches the snapshot or any formatted string (pinned by test).

## Files

- `SpotterKit/Sources/CloudSync/SyncEngine.swift`: `hasSeenInitialSync`, `lastSyncedAt`, `accountState` accessors.
- `Spotter/Stores/SyncCoordinator.swift`: stored `now` clock; subscribe sites report via `subscribeForPush()`.
- `Spotter/Stores/SyncCoordinator+Secrets.swift`: `pullSecrets` records fetch outcome.
- `Spotter/Stores/SyncCoordinator+Diagnostics.swift` (new): recording helpers, reason mapping, `diagnosticsSnapshot()`.
- `Spotter/Features/Diagnostics/`: `SyncDiagnosticsSnapshot`, `SyncCloudCallReport`, `SyncDiagnosticsRow`,
  `SyncDiagnosticsSection`, `SyncDiagnosticsPresentation` (pure copy), `SyncDiagnosticsView` (iOS).
- `SpotterTV/Features/Diagnostics/TVSyncDiagnosticsView.swift` (new): focusable-row mirror, no text selection.
- `Spotter/Features/Settings/SettingsRoute.swift`, `SettingsView.swift`, `SpotterTV/.../TVSettingsView.swift`:
  `syncDiagnostics` route + rows (after Diagnostics, so existing focus paths hold).
- `Spotter.xcodeproj/project.pbxproj`: 6 shared files join the `…0104` TV exception set (the iOS view stays out,
  mirroring `ScheduleDiagnosticsView`).
- `Spotter/Preview Content/SyncPreviewData.swift` (DEBUG): 4 fixed diagnostics snapshots incl. the stuck state.
- `SpotterKit/Sources/CloudSync/SyncErrorCode.swift` (new): redacted error-code names (no messages/URLs).
- `SecretsTransport` gains `lastFailureCode` (real + in-memory transports record it; test doubles updated).
- `SyncCloudCallReport.failed` carries the code; the snapshot gains `kvsSynchronizeAccepted` (system `synchronize()`
  result recorded at both call sites); presentation renders both (fetch-failed fixture shows a sample code).
- `SpotterTests/SyncDiagnosticsTests.swift` (new, hosted): stuck-state pin, joined-state pin, offline fetch/subscribe
  failure capture with codes, unfingerprinted-but-reachable join (the tvOS shape), reason mapping,
  no-secret-in-strings with a real password + token on device.
- `UbiquityAccountProbe` renamed `CloudKitAccountProbe` (v3, same session): availability now follows
  `CKContainer.accountStatus()` — the TV is signed in with working CloudKit yet its ubiquity token is nil, which
  wrongly gated the whole engine off. Fingerprints with the token when present, empty when absent (two
  unfingerprinted states never count as a switch; any fingerprint change still resets the gate, so D4 holds).
  `CloudAccountProbing.current()` and the engine's account reads (`checkAccount`, the `push` fence,
  `noteSwitchWhileOff`, diagnostics) are async with it. Offline note: no CloudKit reachability now reads as
  unavailable, same as signed-out — which is what the footer already says.
- `SpotterTests/PrivacyManifestTests.swift`: entitlement pin learns the tvOS `aps-environment = development`
  allowance; iOS carrying it (or tvOS carrying any other value) still fails.
- `scripts/release-check.sh`: entitlements check encodes iOS-exactly-four vs tvOS-four-plus-push.

## Gates (final code SHA filled at commit)

- Package: `swift test --package-path SpotterKit` exit 0 (incl. 3 new `SyncErrorCodeTests`).
- Hosted: `scripts/test.sh` 694 tests / 92 suites pass (exit 148 = owner-simulator mirror only, as usual).
- tvOS: `scripts/test-tv.sh` exit 0 on units (98 functions / 98 executions pass), UI 84/85 with one
  environmental flake: `TVPlayerUITests/testMenuOnTheChooserReturnsToThePlayer` stalled 5m01s on "controls did not
  return with the playing control" (player chooser; untouched by this change). Isolated rerun of the class:
  9/9 pass, 0 failed. Gated classes NOT RUN (spike, loopback, assistive), as usual.
- `release-check.sh`: 17 PASS. `rules-check.sh`: 22 PASS + 1 INFO (unchanged).
- tvOS Release build (via release-check) succeeds with the new exception-set members.
- v2+v3 re-verified the same way (package incl. `SyncErrorCodeTests`, hosted 695/92 with the unfingerprinted
  join test, release-check 17 PASS incl. final TV compile of the renamed probe, rules-check 22 + 1). The full tvOS
  UI suite was not re-run for v2/v3: the only TV-visible deltas are added rows rendered through the already-audited
  path, and disk pressure (see below) made a second 85-test run unsafe; next Xcode Cloud build covers it.
- v4 (same session): two rows added to the Key-Value Store section — "Last key-value signal" (the last raw system
  notification: reason name or `Unrecognized signal (code N)` / `No signal received yet`, key count, timestamp) and
  "Last sync request" (`Yes/No · timestamp`, `Not attempted yet`). Seams: `KVSNotificationRecord` (new, pure),
  `KeyValueSyncStoring.lastRawNotification` (default `nil`; real store records every notification pre-filter under
  a lock, in-memory fake records every emission), coordinator stamps `lastSynchronizeAt`, snapshot carries both,
  views render generically (no iOS/tvOS view change). Pins: stuck device shows request-stamped + no signal;
  joined device shows neither raw signal (synthesis bypasses the store); a delivered server change reads
  `server change · N keys`. Re-verified: package 382/29, hosted 696/92, release-check 17 PASS, rules-check 22 + 1.
  tvOS UI suite not re-run (same reasoning as v2/v3: rows only, audited path). Rejected alternative: `Logger`/
  `os_log` instrumentation — banned by `rules-check no-logging`, so the evidence surfaces in-app instead.

## Environment note (2026-12-05)

The disk filled twice during verification (`No space left`, 15 test failures + a dead simulator host, all
environmental). Causes: `scripts/test.sh`, `scripts/test-tv.sh` and `scripts/release-check.sh` leave their
`mktemp -d` derived-data dirs behind (3 × ~3.4 GB this session), and `xcodebuild` runs without `-derivedDataPath`
land in `~/Library/Developer/Xcode/DerivedData/Spotter-*`. Removed only session-created dirs
(`spotter-derived`/`spotter-rc`/`tmp.*` temps, one `Spotter-*` cache from this session's runs); owner's GUI
caches, `XcodeDistPipeline` artifacts and the harness `opencode` dir were left untouched. Hundreds of tiny
`spotter-sync-engine/state-*` test scratch dirs in `$TMPDIR` were left alone (8 KB each, not the problem).
Runners: always pass an explicit derived-data dir you delete afterwards.

## Owner checks (device)

1. On the stuck phone: Settings → Sync Diagnostics. Expected while stuck: Status `Syncing…`, account Signed in,
   handshake "Not seen yet", footer with the waiting help. Reboot the phone, relaunch, recheck: handshake Seen,
   keys present, Status "Up to date".
2. Copy review: every string in `SyncDiagnosticsPresentation` + the waiting footer is new and unreviewed.
3. VoiceOver pass over the new screen (iOS) and focus walk (tvOS): rows read as title + detail, in order.

## Probe outcome (same session): the channel is healthy, the gate is the bug

- DEBUG-only `-SpotterKVSSeedOnce` (commit `7595215`, `KVSSeedOnceFlag` + `seedCloudOnceLocked`, shared with tvOS
  via the `…0104` exception set; compiled out of Release entirely): writes seeded docs for keys with no known
  content, bypassing the gate, then synchronizes. Installed as dev builds on the iPhone (which already had the v4
  rows) and the Basement Apple TV; launched with the flag on the TV only.
- Result: the iPhone — whose build cannot seed itself — now reads **3/3 keys present** with **still no signal
  received**. TV → iCloud → phone disk, end to end, with zero notifications anywhere. The transport was never
  broken.
- Mechanism: the seed arrived while the phone app was away, so it is simply present at launch; the system posts
  no event for that, and our gate demands a fresh `.initialSync` on every launch — an event the system fires (at
  most) once per store lifetime, if ever against a virgin store. A self-sealing loop, fully consistent with
  zero-events-everywhere across builds, devices, networks, reboots and the Drive resync.
- No data at risk: both KVS copies hold the TV's empty seed; the phone's real library is intact locally and
  merges back over it (union) once the gate is fixed. Next: replace the wait-for-handshake gate (first-launch
  seed + contact-based readiness) and remove the probe flag. That is a sync-correctness design change, so it gets
  its own plan, not a drive-by edit.

## Gate fix (branch `fix/sync-gate-contact`, plan `docs/superpowers/plans/2026-12-06-sync-gate-fix.md`)

Code SHAs (local, unpushed): `1ad6ba8` contact gate, `562a85f` prefilled fake, `06c3346` engine gate + per-key
authorization, `603ffea` zero-stamp seeding, `123e5bc` scalar join rule, `8bdde6c` seeded pairs are not
placeholders, `50bdc5d` coordinator wake/barrier/probe removal, `64259d4` diagnostics row. The reviewer-approved
fixture-only exception (§6.3) added one `.initialSync` delivery line to `SyncEngineTests.newerSchemaKeyStaysByteIdenticalAndIsReported`.

- **Malformed-bytes finding:** the DEBUG probe wrote raw document bodies, not `SyncEnvelope`s, so both KVS copies
  held bytes no engine could read (`.malformed`). The fixed engine treats them as cache content (contact) and seeds
  over them; pinned by P10 (package) and H1b (hosted).
- **Probe removed:** `KVSSeedOnceFlag`, the `#if DEBUG` hook and `seedCloudOnce*` are gone. The exit-check grep over
  `Spotter SpotterTV SpotterTests SpotterKit Spotter.xcodeproj scripts` is empty, and `strings` over the Release iOS and
  tvOS apps finds `SpotterKVSSeedOnce` 0 and 0 times.
- **Gate counts (like with like):**
  - CloudSyncTests: 407 tests / 31 suites (baseline 382 / 29; +25 / +2 suites: gate 5, fake 1, one rewritten Round 2
    gate test split in two, 18 contact tests). Whole package: 1300 (baseline 1275), exit 0.
  - Hosted `SpotterTests`: 712 tests / 93 suites (baseline 696 / 92; +15 `SyncGateFixTests`, +1 diagnostics row test).
  - `scripts/test.sh`: tests passed; exit 148 only from the script's explicit post-success diagnostic "mirroring the app
    to the owner simulator failed" (owner simulator Shutdown), accepted per plan §8.
  - `release-check.sh`: 17 PASS (9 iOS + tv-*, plus entitlements). `rules-check.sh`: 22 PASS + 1 INFO.
  - TV hosted unit leg (`-only-testing:SpotterTVTests`): 77 executed, 0 failed, 0 skipped, exit 0. **Count
    correction (implementation review):** the plan's "98-function baseline" label was wrong. The reviewer's count is
    72 `@Test` functions under `SpotterTVTests/` + 5 shared `PrivacyManifestTests` = 77 functions, 98 executions
    (parameterized cases). `SpotterTVTests` is untouched by this work. The run here reports 77 test records in 24 suites
    (xcresult total 77; it does not reproduce a separate 98-execution figure), so the comparison is 77 functions /
    77 executed records, never "98 functions". `SyncCoordinator+ContactWake.swift` is in the compiled
    `SpotterTV.SwiftFileList`.
  - Not run (deferred per plan §8): the full 85-test TV UI suite.
- **Owner device checks (not executed by the agent):** plan §9 sequence. (1) Phone first: Sync Diagnostics shows Cloud
  contact "Found iCloud data on this device", Status "Up to date", 3/3 keys. (2) Then the TV: "Change received" or
  "Found iCloud data on this device" and the phone's sources, favorites and appearance appear. (3) Edit a favorite on
  each device. (4) Copy review of the new "Cloud contact" strings. (5) Credentials actually arrive on the TV (username
  autofill works), not just sources. Owner rollout mitigation: phone first, wait for "Up to date", then the TV.

### Review round 1 fixes (implementation reviewer: APPROVE WITH CHANGES, 5 items; rollout blocked until done)

1. **D4 fence (`71c6c4b`).** A switch outranks every write-capable engine call (`pendingSwitch`, drained inside
   `publishLocalLocked` before `localChanged`; a blocked delivery parks it instead of queueing it behind a write). An edit
   unreported at the switch stays local (`heldEditGeneration`; the engine is shown what it last saw); only a NEW explicit
   edit releases the hold. H4 pins zero writes with a dirty edit and with a blocked delivery. The earlier H4 flake had a
   test-side cause: a stray queued `.serverChange` detected the switch first, so the "switch handled" wait was vacuous
   (setup is now quiesced and the listener is the single delivery path).
2. **Outbound secrets fence (`d75b27d`).** `mayUploadSecrets` = sync on, no held push, real pair, and the live record with
   the SAME pair present in the current account's KVS cache. Local validation is unchanged. Pins: credentials reach the TV
   in the malformed-byte case; a held switch adopts the seed locally with zero uploads and zero KVS writes until the
   next explicit edit.
3. **Wake lifecycle (`859d4c7`).** A parked wake re-checks cancellation, token, epoch and consent when it runs; a wake
   that finds the new fingerprint leaves a successor; `settleContact` persists a switch it found before returning void.
   Pins: parked stop, parked switch (replacement epoch and hold on disk), self-discovered switch, blocked delivery.
4. **Partial cache (`1373ce0`).** Rule resolved: the wake arms whenever `engine.needsContactWake` (no contact, OR contact
   through a partial cache with a virgin sibling deferred), so production seeds the genuinely absent sibling.
   A delivered sibling is joined, never overwritten. Pins: P16 (package) and a hosted partial-cache case.
5. **P14 (`a1af7e6`).** Same source ID, divergent A/B names, an unpushed A edit; mutation-checked (keeping the base across
   a switch fails only this test).

Gate counts after the fixes: CloudSyncTests 408 tests / 31 suites (full package 1301); hosted 720 tests / 93 suites
(baseline 696 + 24 new); `test.sh` exit 148 only from the explicit post-success mirror diagnostic; release-check 17
PASS; rules-check 22 PASS + 1 INFO; TV unit leg 77 executed, 0 failed, 0 skipped; probe-removal grep empty and
`SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps.

**Rollout note (staged rollout, blocking for older peers):** peers still running `origin/main` classify EVERY zero-millis
pair as a local placeholder, so they treat this build's zero-stamp seeded pairs as placeholders and can revalidate old
credentials after a connection change. Keep older sync-enabled peers closed (sync off or app not running) until all
devices run this build; roll out phone first, wait for "Up to date", then the TV.

### Review round 2 fixes (implementation reviewer: DO NOT ROLL OUT until items 1-4 closed; P14 already closed)

1. **Switch barrier (`e9ceee7`).** `handleRemote` sets `pendingSwitch` and calls `engine.accountChangeAnnounced()` BEFORE
   waiting for the serial gate, so an already-queued write pass finds the switch first; the engine's write fence refuses any
   push once a switch is announced (same-fingerprint replacements included). The pre-switch edit is recorded durably without a
   pass (`SyncEngine.recordLocalEdit`: documents, baseline, disk; no cloud call, hold not lifted), which replaces the
   in-memory held-edit machinery: it survives a relaunch and only a NEW explicit edit releases the hold. H4 now samples after
   real handler completion over a single delivery path (the fake's `.accountChange` is injected through `handleRemote`, never
   emitted by a `deliverPending`, and the pair has no peer to echo): queued-pass, blocked-delivery and relaunch pins.
   H4 flake: the earlier root cause (a stray `.serverChange` made the wait vacuous) was plausible but not proven; the new
   structure removes the mechanism entirely instead of arguing it.
2. **Outbound secrets (`6ee8a0d`).** `SecretsOutbox` asks a fence for EACH record right before the save (`canSend`; refused
   records stay queued untouched, reported as `held`); the coordinator's `mayUpload` requires sync on, no parked or installed
   switch, and for a live record the published binding with exactly its pair, so publish/remove/flush all pass through it.
   `publish()` queues a validated edit even while its binding is unpublished (quota, closed gate, held switch) and the next
   flush sends it once the metadata is out. Remaining limit: the outbox is in memory, so a validated edit that has a prior
   watermark and is still unpublished at a relaunch is not re-published by the upload sweep.
3. **Wake (`3500710`).** `settleContact` takes an `isCurrent` veto (asked on entry and after the account check); the wake's
   secrets cycle runs only when that wake settled and is still ours. The parked-stop pin awaits the cancelled task's
   completion before asserting no effects.
4. **Partial cache (`2408084`).** Eligibility is what a completed pass processed (a stored document or its own delivery),
   not byte presence; a sibling that fills the cache silently after arming is still read and joined by the wake. The pins
   make the filling key the LAST missing sibling (a first version of the pin was vacuous because another absent key kept the
   wake needed; the mutation check caught it).

**Pre-existing flake (not from this work):** `SyncCoordinatorEditSafetyTests.aSourceAddRemoveAndRenameLandingMidPass...`
fails intermittently in full-suite runs (2 of 6 on the ORIGINAL base `7566b6e`, 2 of 5 on `0d91fde`), never in isolation
(8 of 8 pass). It is a two-device timing test that needs load to fail; left alone.

Gate counts after round 2: CloudSyncTests 414 tests / 32 suites (baseline 382 / 29; full package 1307, baseline 1275);
hosted 725 tests / 93 suites (baseline 696 / 92, +29 new); `test.sh` exit 148 only from the explicit post-success mirror
diagnostic; release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit leg 77 executed, 0 failed, 0 skipped; probe-removal
grep empty; `SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps; `SyncCoordinator+ContactWake.swift` and
`SyncOutboundFence.swift` are in the compiled `SpotterTV.SwiftFileList`.

### Review round 3 fixes (implementation reviewer: items 1-3 still open with narrower gaps; item 4 closed)

1. **Switch fence, restart and consume-once.** `handleRemote` now also persists the announcement (`SyncEngine.persistAnnouncedSwitch`, the
   same durable `pendingSwitch` marker sync-off uses) before it can park or return, and `SyncEngine.start` applies a marked switch (forced
   switch: hold, dropped bases, new epoch, untrusted cache) before anything can push. So a process that ends with the delivery still
   blocked restarts pull-only against a replaced cache with an UNCHANGED fingerprint. Each announcement is consumed exactly once: the
   handler no longer re-queues a switch an earlier queued pass already consumed (`PendingSwitch` carries an id; a newer announcement is
   never cleared by an older pass). Pins: package `aPersistedAnnouncement...` (with a no-marker control), hosted blocked-restart and
   consume-once (`contactEpoch == epoch + 1`).
2. **Outbound fence through the handoff, queued deletions, relaunch.** `pendingSwitch` is cleared only AFTER the engine installed the hold
   (the fence stays active through the edit's persistence), so `mayUpload` sees a fence at every point; a hosted pin samples it from the
   snapshot hooks of both engine calls with a queued tombstone, including the window before the hold exists, and a second pin walks a
   queued deletion through a parked switch and the hold. The owed-upload rule: `ensureUploaded` also re-publishes a source whose persisted
   local intent is newer than its last confirmed/applied record (from the Keychain), so a validated edit blocked by quota survives a
   relaunch (pin: relaunch between validation and quota recovery).
3. **Wake ownership at the last point before writing.** `settleContact`'s `isCurrent` is also the final check in `push` (after the account
   probe, before the first `kvs.set`). A wake that loses ownership in that window writes nothing: the pass is rolled back whole, the
   contact gate is restored to its pre-settle value, and the epoch still needs a wake. Package pin flips ownership inside `beforePush`.
   The coordinator now hands the engine the ownership check (`ours()`), not the "still needed" check, which the settle itself turns false.

Mutation evidence (each new pin fails alone when its fix is reverted): no durable marker -> blocked-restart pin; marker not applied at
start -> package restart pin; announcement re-queued -> consume-once pin; fence cleared before the hold -> handoff-window pin; `owed`
rule removed -> relaunch-recovery pin; ownership guard removed -> package ownership pin.

Gate counts after round 3: CloudSyncTests 416 tests / 32 suites (full package 1309); hosted 729 / 93 (baseline 696 + 33 new);
`test.sh` exit 148 only from the explicit post-success mirror diagnostic; release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit
leg 77 executed, 0 failed, 0 skipped; probe-removal grep empty; `SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps.

### Review round 5 fixes (owner-ordered; implementation reviewer: items 1-2 still open with two final gaps)

1. **Announcement identity (`764e0ac`).** The announcement id is carried through engine consumption: `accountChangeAnnounced(id:)`,
   `persistAnnouncedSwitch(id:)`, `remoteChanged(announcement:)`. A fenced in-flight push applies the switch and consumes every
   announcement known at that moment, so the coordinator's later forced application of the same announcement is a no-op: exactly ONE
   epoch bump per announcement, and a late persist of a consumed announcement never resurrects the durable marker.
2. **Credential replay (`2209129`).** The intent stamp is durable before it is sent (`publish(persistIntent:)`); after a crash
   `SecretSyncService.replay` confirms an intent CloudKit already holds (no rewrite), retries one that never landed with the SAME
   stamp, and never overwrites a peer's newer record. No newer stamp is minted for recovered work.

Mutation evidence (each new pin fails alone when its fix is reverted): engine ignores announcement identity -> package in-flight and
consume-all pins; consumed-marker guard removed -> consume-all pin; coordinator drops the id -> hosted in-flight pin (epoch +2);
`persistIntent` not called -> package durable-before-send pin; replay confirm removed -> package confirm pin; peer-newer check
removed -> package peer pin; replay replaced by a fresh-stamp publish -> hosted crash-after-save and never-landed pins. The hosted
peer-edit case is a regression guard only (the pull applies a newer peer record first, so the sweep is not even owed); the package
peer pin is the mutation-sensitive one. The in-flight-vs-crash staging window itself is only observable at package level (spy
transport), because the hosted device cannot crash between staging and send.

Gate counts after round 5: CloudSyncTests 423 tests / 33 suites (baseline 382 / 29; full package 1316, baseline 1275); hosted 733 tests /
93 suites (baseline 696 / 92, +37 new; the pre-existing edit-safety flake did not fire in the `test.sh` run); `test.sh` exit 148 only from the
explicit post-success mirror diagnostic; release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit leg 77 executed, 0 failed, 0 skipped
(4 consecutive clean runs after one flaky run); probe-removal grep empty; `SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps;
`SyncCoordinator+ContactWake.swift` and `SyncOutboundFence.swift` are in the compiled `SpotterTV.SwiftFileList`.

**Second pre-existing flake (not from this work):** the TV unit leg's purge/restore tests (`TVSyncPurgeRestoreTests`: the total purge,
files-only purge and sync-off purge cases) fail intermittently, with or without this branch: on the ORIGINAL base `7566b6e` 4 of 11 full
`-only-testing:SpotterTVTests` runs failed (an old device's background work rewrites `sources.json` after the simulated purge), and one of
five runs failed on this branch's tip while the next four passed. Left alone, like the edit-safety flake.

### Review round 6 fixes (owner-ordered; two gaps left)

1. **Sync-off consumption (`98f907b`).** The sync-off branch of `remoteChanged` now applies the announcement-consumed check: a switch
   received while off is remembered (durable marker) only if its announcement was not already consumed, so re-enabling never re-applies a
   consumed switch (one epoch bump on the same fingerprint) and a genuinely new one still survives. Package off/on sequence pin and a
   hosted toggle-off race (a newer announcement lands while the older parked switch drains).
2. **True write-ahead (this round's second commit).** `SecretSyncService.publish` stages the intent in memory and enqueues the record
   only after `persistIntent` reported a DURABLE save; `replay` persists the same stamp before it enqueues and leaves a source alone
   while its intent is being persisted. The coordinator no longer discards `SyncSecretStateFile.save`'s result. Pins: package
   (competing flush and sweep while the save is parked; failed save, then a same-stamp retry) and hosted (parked intent save with a
   competing `flushSecrets`/`secretsCycle`; an unwritable state file, then recovery with the exact stamp), all observable without killing
   the process.

Mutation evidence: sync-off consumed-check removed -> package off/on pin and hosted toggle-off pin; enqueue before persist -> package
competing-flush and failed-save pins and both hosted write-ahead pins; save failure ignored -> package failed-save pin and hosted
failed-disk pin; replay staging guard removed -> package competing-flush pin.

Gate counts after round 6: CloudSyncTests 426 tests / 33 suites (baseline 382 / 29; full package 1319, baseline 1275); hosted 736 tests /
93 suites (baseline 696 / 92, +40 new; one `test.sh` run hit the recorded pre-existing edit-safety flake and the immediate rerun was clean);
`test.sh` exit 148 only from the explicit post-success mirror diagnostic; release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit leg
77 executed, 0 failed, 0 skipped; probe-removal grep empty; `SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps; both new shared files
are in the compiled `SpotterTV.SwiftFileList`.

### Review round 7 fix (one ordering left in the credential write-ahead)

A replay that started first could capture intent A, park in the CloudKit fetch while a separate publisher advanced the same source's
intent to B (the source fence does not change), and then enqueue its captured A. Fixed: the write-ahead acknowledgement must match the
stamp being enqueued (`persistIntent` receives the stamp; `persistIntentDurably(id:stamp:)` refuses any stamp that is not the current
intent), `replay` re-checks that the captured intent is still THE intent after the fetch and after the save, `publish` re-checks after
its save, and the staging flag is a per-source count. Pins (package): replay parked in its fetch, replay parked in its save, publish
parked in its save, each with a newer publisher in between and `savedStamps == [newer]`; (hosted): the acknowledgement is given only for
the current intent. Mutation evidence: post-fetch recheck removed -> the fetch-park pin fails; post-save recheck removed -> the save-park
pin fails; publish recheck removed -> the publish-park pin fails; acknowledgement unchecked -> the hosted acknowledgement pin fails.

**Flake disposition (recorded outcomes, kept separate).** Round 6's first `test.sh` attempt ended in exit 65 because the pre-existing
edit-safety flake (`aSourceAddRemoveAndRenameLandingMidPass...`) was the SOLE failure; the one full rerun on the same SHA was clean
(hosted 736 / 93 passed) and ended in exit 148, which is a DIFFERENT outcome: the script's explicit post-success mirror diagnostic
(the owner simulator is shut down), not a test result. Rule applied: a rerun on the same SHA is allowed when the flake is the sole known
failure; recurrence on the rerun or any additional failure blocks; no quarantine.

Gate counts after round 7: CloudSyncTests 429 tests / 33 suites (baseline 382 / 29; full package 1322, baseline 1275); hosted 737 tests /
93 suites (baseline 696 / 92, +41 new; clean first attempt this round); `test.sh` exit 148 only from the explicit post-success mirror
diagnostic; release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit leg 77 executed, 0 failed, 0 skipped; probe-removal grep empty;
`SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps; both new shared files are in the compiled `SpotterTV.SwiftFileList`.

### Follow-up: device-observed "Re-enter this source's login" on both sources (build 6bfc798)

**Mechanism (reproduced in a hosted pin).** The two Xtream sources were added before this build's coordinator installed its credential
gate, so they had no connection pair. The first join (through cached content) gave every source its first pair via
`reconcilePairs`, which set the config revision but bound NO credential (it only rebound a source whose PREVIOUS pair was a local
placeholder; for a first pair the previous pair was `nil`). `CredentialBinding` then had `config` set and `credential` absent for
both: `mayRequest` false for good, persisted across relaunches. Nothing could heal it: the upload sweep needs an open gate (uploads 0),
nobody else had credentials to send (fetch 0 records), and `pair == current` made every later `reconcilePairs` a no-op. A password
re-entry rebinds only the edited source (and only through the real edit path), leaving its sibling blocked. The stuck field was
`CredentialBinding.credential[id]` / `credentialGeneration[id]` (absent) against a present `config[id]`.
**The flap** is the SourcesStore: `refreshChannels`/`refreshGuide` SET `credentialsMissing` whenever the gate denies (or the Keychain
has nothing) and CLEAR it (`commitChannels` / guide success) only when a refresh actually reaches the provider. A source whose verdict
opened (the re-entered one, via `scheduleCredentialRefresh` once `mayRequest` turned true) shows an auto-refresh success; a refresh of
the still-closed sibling re-sets the warning. That is why a live authenticated refresh and the warning coexisted.
**Fix.** `reconcilePairs` binds a first pair when the Keychain already holds the source's credentials, and heals a source already stuck
never-bound (`CredentialBinding.isNeverBound`) while credentials exist locally. Unchanged: a pair that CHANGES after binding blocks
until matching credentials arrive; an invalidated source stays blocked; a source without local credentials waits for CloudKit.
Residual risk (accepted, documented): a peer that changed a source's connection BEFORE this device ever bound credentials would have
the old password bound to the new pair; the credentials are then rejected by the provider like any stale password.
**Evidence limits.** The pre-fix run reproduced "both sources blocked after the first join, uploads 0, durable across relaunch, a
password re-entry fixes only the edited source". It did NOT reproduce the edited source re-blocking afterwards (it stayed bound in every
variant tried: seeded and joined, visible and password-only edits, peer rounds, relaunch), so that part of the device report is not
explained by this mechanism alone.

Gate counts after the follow-up: CloudSyncTests 429 / 33 (unchanged; baseline 382 / 29); full package 1323 (+1: `CredentialBinding.isNeverBound`); hosted
744 tests / 94 suites (baseline 696 / 92, +48 new; this round +7 in the new `SyncLegacyCredentialBindingTests` suite); `test.sh` exit 148 only
from the explicit post-success mirror diagnostic; release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit leg 77 executed, 0 failed,
0 skipped (the first attempt hit the recorded pre-existing `TVSyncPurgeRestoreTests` flake, `aPurgeWithSyncOffStaysOffAndTouchesNothing`, as its
sole failure; the one rerun on the same SHA was clean); probe-removal grep empty; `SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps.

### Follow-up correction (review): Keychain presence is not evidence

The heal described in the previous section (bind a never-bound source whenever the Keychain holds an item for its ID) was unsound: a peer
that changed a never-bound source from server A to B would have had A's password bound to B on the NEXT reconciliation pass (the pair
then equals the current one and the source is still never-bound), and a refresh builds its request from the synced server plus the stored
password, so the credentials would reach B before any rejection; the sweep could also have uploaded the old secret under B's pair. A
non-nil item does not even prove the secret is a password for an Xtream source.

**Final behavior.** `reconcilePairs` rebinds a FIRST (or placeholder) pair only when `credentialsBelong(to:id:)` holds: the local source
(whose stored credentials were validated against its own connection) projects to exactly the kind, server and username the record
names, and the Keychain holds the secret that kind needs (an Xtream password, an M3U address). The never-bound heal and
`CredentialBinding.isNeverBound` are REMOVED. A first pair that names a different connection stays gated: no provider request, no upload,
on the first or any later pass, until a matching synced record arrives or the user validates the credentials. **A source already stuck in
the never-bound state (the owner's phone, if it joined on 6bfc798) has lost the history that would prove its password, so it is NOT
healed: the owner must re-enter each affected source's password once (Edit Source, Save).** After that the source binds, its credentials
upload, and the warning clears.
Pins: peer-changed connection (zero provider requests AND zero credential uploads, first and second pass; a refresh is denied with the
warning); an item that is not the needed secret; an already-stuck source stays gated until explicit validation (the warning follows the
gate verdict in both directions: a refresh of a gated source sets it, a refresh that reaches the provider clears it, the sibling keeps it);
a bound receiver (a credential revision equal to its config revision, the password applied) blocks after the connection moves and keeps
its OLD bound revision; the re-entered NEW password is what reaches CloudKit; an offline relaunch proves the binding is persisted.
Mutation evidence: presence-only binding -> the peer-change and secret-kind pins; heal-by-presence on a matching pair -> the peer-change,
secret-kind and stuck-source pins; connection comparison dropped -> the peer-change pin; secret-kind check dropped -> the secret-kind pin;
first-pair rule removed -> the first-pair, join, secret-kind and changed-after-binding pins.

### OPEN, device-observed, NOT reproduced: the warning returning under the edited source after a manual refresh
Reviewer hypothesis (unconfirmed): a successful channel load followed by the guide check while credential sync briefly holds THAT source's
per-source lock. `mayRequest` is `holders[id] == nil && binding.mayRequest`, so the gate answers "denied" while a secrets operation
(`commitValidated`, `markValidated`, a `receive`) holds the source, even though the binding is valid; the guide row then sets
`guideProblem = credentialsMissing` separately from the channels row (`SecretSyncService.swift` mayRequest/acquire,
`SourcesStore.refreshGuide`, `SourceStatusLine`). It would be transient and self-clearing at the next refresh. No variant tried (seeded and
joined, visible and password-only edits, peer rounds, relaunch) re-blocked an edited source. **If the warning returns, the owner should
note: WHICH source, whether the channels row, the guide row or both, whether a channel refresh had JUST succeeded (the channel count/expiry
updated), whether it clears by itself on the next refresh, and whether it persists after a relaunch** (a persistent one points at binding
state; a self-clearing guide-only one points at the lock window).

Gate counts after the evidence fix: CloudSyncTests 429 / 33 (baseline 382 / 29); full package 1322 (the `isNeverBound` pin is gone with the API);
hosted 744 tests / 94 suites (baseline 696 / 92; the follow-up suite now has 7 tests); `test.sh`: the first attempt (exit 65) had the recorded
pre-existing edit-safety flake as its SOLE failure, the one rerun on the same SHA was clean (744 / 94 passed) and ended in exit 148, the script's
explicit post-success mirror diagnostic (two separate outcomes); release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit leg 77 executed,
0 failed, 0 skipped; probe-removal grep empty; `SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps.

### Follow-up round: restart evidence and the owner's recovery path

1. **Restart loses the evidence (fixed).** On the first A->B pass the reconciliation sees local A, rejects the bind and records B's pair in
   memory; the store then persists B BEFORE the binding file is saved. If the app exits in between (or the binding file is missing or
   unreadable), a restart sees local metadata B, no previous pair and A's password in the Keychain, and a projection match (B against B)
   proves nothing about which connection the stored password was validated against. Rule now: a source with no pair is bound as "credentials
   predate sync" only during the FIRST join of the install (`firstJoinOpen`: no synced sources document existed when the coordinator started
   and none has been reconciled yet). A relaunch with a document on disk never takes a missing pair as "predates sync". A legacy library
   whose very first join is interrupted between the engine's save and the reconciliation also stays gated (fail closed; the user re-enters).
2. **Re-entering the SAME password (fixed).** Edit Source -> Save with a password identical to the stored one and an unchanged connection used to
   skip validation, so `commitValidated` never ran and a gated source stayed gated. `SourcesStore.performUpdate` now treats a typed Xtream
   password (or any Save of an M3U, whose address IS the connection) on a source the gate denies as an explicit revalidation: it validates
   against the provider, commits through the gate (binds) and publishes the credentials. A blank Xtream password (a rename) never does.
   **Owner recovery for a source stuck since 6bfc798: Edit Source, type the password again (the same one is fine), Save. Do it per affected source.**
3. Pins (hosted, `SyncLegacyCredentialBindingTests`, 10 tests): server and username comparisons pinned independently; restart with a missing and
   with a corrupt binding file (zero provider requests, zero uploads); the exact same-password recovery (validated, bound, uploaded; the
   untouched sibling stays gated); blank-password Save does nothing; the saved file's persisted revisions checked before any relaunch;
   the bound-receiver proof (old password and matching revisions) for changed-after-binding. Mutation evidence: first-join restriction
   dropped -> the restart pin; server comparison dropped -> the server peer pin and the restart pin; username comparison dropped -> the
   username peer pin; same-password revalidation removed -> the recovery pin; blank-password Save also validating -> the blank-save pin.

Gate counts after this round: CloudSyncTests 429 / 33 (baseline 382 / 29); full package 1322 (baseline 1275); hosted 747 tests / 94 suites
(baseline 696 / 92); `test.sh`: the first attempt (exit 65) had the recorded pre-existing edit-safety flake as its SOLE failure, the one rerun
on the same SHA was clean (747 / 94) and ended in exit 148, the script's explicit post-success mirror diagnostic (two separate outcomes);
release-check 17 PASS; rules-check 22 PASS + 1 INFO; TV unit leg 77 executed, 0 failed, 0 skipped (the first attempt hit the recorded
pre-existing purge-test flake, `aFilesOnlyPurgeKeepsTheKeychainAndStillRestoresTheList`, as its sole failure; the one rerun was clean);
probe-removal grep empty; `SpotterKVSSeedOnce` 0 / 0 in the Release iOS / tvOS apps.

### Follow-up round: startup window (the gate was absent while the stores started concurrently)

Both apps start `SourcesStore` concurrently with sync, and an ABSENT gate allowed every request, so a stale source could refresh at startup
with the old password against a connection a peer had already changed, before reconciliation closed the gate. Fix: the app wiring calls
`expectCredentialGate()` (live coordinator only) before starting the stores; while a gate is expected but not installed the store's gate check
waits in the background (launch is not delayed), and the coordinator's `mayRequest` waits for the first reconciliation's verdict. The wait is
released by `stopExpectingCredentialGate()` once `coordinator.start()` returns. Pins: stale startup refresh with a missing and a corrupt binding
file (zero provider calls before AND after reconciliation, zero uploads, warning set); a bound stale source still refreshes at startup.
Mutation evidence: absent gate allows -> the stale-startup pin fails; no verdict wait -> the same pin fails.

**Hang found while building the pin (a real production deadlock in the first draft of this fix, fixed before commit).** The verdict was first
published after `apply` returned, but `apply` delivers the synced library to `SourcesStore`, which can start refreshes that ask the gate and
wait for the verdict, while `apply` waited on them: five suites hung forever. The verdict is now published right after `reconcilePairs`, inside
`apply`, before the library is delivered. No variant of this ships.

Gates: package 1322 / CloudSyncTests 429 in 33; hosted 749 / 94 clean on the FIRST run (exit 148 only the post-success mirror diagnostic);
release-check 17 PASS; rules-check 22 PASS + 1 INFO; probe grep empty; `SpotterKVSSeedOnce` 0 / 0. TV unit leg: NOT CLEAN. First run: sole failure
`aFilesOnlyPurgeKeepsTheKeychainAndStillRestoresTheList`; the one rerun: sole failure `aTotalPurgeRestoresTheListAndTheSecretsFromTheCloudWithNoDeletion`
(a different test of the same purge suite). `TVSyncPurgeRestoreTests` alone fails intermittently both at HEAD (2 of 3 runs) and at the previous tip
c6fbbf8 in a throwaway worktree (3 of 5 runs), so the flake predates this change and is not worsened by it, but under the flake rule this leg
did not reach a clean rerun.

### Follow-up round: aborted first pass, and the TV purge fixture

1. **An aborted first pass is not a verdict (fixed, `021bdcb`).** The unconditional `markVerdictReady()` after `apply` was redundant after
   success and unsafe on an early return: when the account changes after the engine's first pass, the outcome is stale, `apply(nil)` skips
   reconciliation, and with a missing binding file the unreconciled source is untracked (`mayRequest` permits it). The verdict is now published
   only inside `apply` after a real `reconcilePairs`; `settleStart()` merely releases waiters, and `mayRequest` denies while no reconciliation
   has succeeded (a later successful pass publishes the verdict). Pin: account change after the engine's pass (test seam
   `afterEngineStartForTesting`), stale source waiting, zero provider calls before the next real pass, warning shown, zero uploads. Mutation:
   marking the verdict at the aborted settle lets the startup refresh through (2 provider calls) and fails the pin.
2. **TV purge fixture (test-only, `cafa814`).** `purgeFiles` now quiesces the old coordinator (waits for its refreshes and source refreshes, then
   yields) before removing files, and `launch()` uses the apps' wiring (`expectCredentialGate()`, concurrent `sources.start()`). Evidence:
   the purge suite alone failed 3 of 5 runs on the pre-change tip c6fbbf8 and 2 of 6 with the new product code and the OLD fixture; with the fixed
   fixture it passed 5 of 5 completed runs (a sixth run failed to launch the simulator app, an infrastructure error, not a test result). The
   mutation is statistical (the race is timing-dependent), so it is evidence of a changed rate, not a deterministic reproduction.

Gates: package 1322, CloudSyncTests 429 / 33; hosted 750 / 94 clean on the first run (exit 148 only the post-success mirror diagnostic);
release-check 17 PASS; rules-check 22 PASS + 1 INFO; probe grep empty; `SpotterKVSSeedOnce` 0 / 0; TV unit leg, single full run: 77 executed,
0 failed, 0 skipped.

### Follow-up round: an empty outcome is not a verdict

`apply` published the gate verdict whenever the pass returned a current-generation outcome, but an unavailable account or a pass still waiting for
cloud contact returns an EMPTY one: `reconcilePairs` then returned at once (no readable sources document) and the untracked gate opened, so a
library on server B with A's password in the Keychain could refresh against B. `reconcilePairs` now reports whether a readable document was
reconciled; `apply` publishes the verdict only then, or when sync is off (nothing synced can have changed a connection); otherwise the waiters
are released in deny mode. Trade-off: with sync ON and no readable sources document (an unavailable iCloud account, a never-completed first
pass) the sources are denied until a pass reconciles one; with sync OFF nothing changes.
Pin: library on B (a real edit that kept A's password), Keychain on A's password, account unavailable, no readable document; an EXPLICIT
per-apply checkpoint awaits the startup refresh then appends the provider-call count (no yields, nothing overwritten), at least two follow-up
passes, a user refresh; zero provider calls, warning shown, zero uploads, `verdictReady == false`. Mutation: the unconditional verdict fails
the checkpoint, the verdict, the gate answer and the provider-call count.

Gates at 1c2800c: package 1322, CloudSyncTests 429 / 33; release-check 17 PASS; rules-check 22 PASS + 1 INFO; probe grep empty; `SpotterKVSSeedOnce`
0 / 0; TV unit leg, single full run: 77 executed, 0 failed, 0 skipped. HOSTED leg NOT CLEAN under the rule: 751 tests / 94 suites; the first run
and the one rerun on the same SHA each failed only on the recorded pre-existing `SyncCoordinatorEditSafetyTests.aSourceAddRemoveAndRename...` flake
(a recurrence). That suite run alone: 0 of 4 failures at this tip, 1 of 4 at the previous tip 5e98abd, so the flake is independent of this change.

### Test-only follow-up: the hosted mid-pass edit-safety flake (`89841e1`)

`aSourceAddRemoveAndRenameLandingMidPassAreKeptWhileTheRemoteChangesApply` failed intermittently in full-suite runs only: `deliver()` waits for a
fixed number of yields plus `waitForRefreshes()` (credential refreshes, not the listener's pass), so under load the assertions could run while the
pass was still applying. A `settled()` helper now awaits the coordinator's serial gate (held by a running pass) and every refresh task until quiet
(three rounds, since finishing a pass can start the next); the assertions are unchanged and no product code changed. Outcomes with the fix, full
suite: run 1 failed only on an UNRELATED test, `ScheduleStoreTests.gamesRevisionAdvancesForAcceptedCacheFullAndLiveUpdates` (a schedule-store test
that does not touch sync; not investigated here); runs 2, 3 and the final gate run were clean at 751 / 94 (exit 148 only the post-success mirror
diagnostic), and the target test passed in all four. Other gates on this tip: package 1322 / CloudSyncTests 429; release-check 17 PASS;
rules-check 22 PASS + 1 INFO; probe grep empty; `SpotterKVSSeedOnce` 0 / 0; TV unit leg 77 / 0 / 0.

### Follow-up round: unknown consent, and deny mode released before delivery

1. **Unknown consent is not an explicit OFF (fixed).** `SyncConsent.held` (the Keychain flag exists but cannot be read) mapped to `isEnabled == false`,
   and the gate's no-reconciliation readiness used `!isEnabled`, so a damaged toggle opened the untracked gate while the stored password was
   still readable. The coordinator now records `consentHeld` (cleared when a toggle writes the flag); only an explicit off grants readiness
   without a reconciliation. Pin (parameterized): library on B with A's password; `held` -> zero provider calls, gate denied, warning shown;
   explicit `off` -> the stale startup refresh goes through as before.
2. **Deny-mode release before delivery (fixed).** A pull-only pass can return a sources list although its final `sync.json` save failed; with no
   readable document readiness stays false, yet `apply` delivered the list, and delivering an added or changed source asks the gate, which waited
   for `settleStart()` that ran only after `apply` returned (a hang). `apply` now calls `settleStart()` right after `reconcilePairs`, before any
   delivery, whenever readiness is not granted. Pin: a first pull whose `sync.json` cannot be saved (a directory sits in its place): the list
   IS delivered (server B), no readable document, readiness false, zero provider calls, warning shown, zero uploads.
   Mutations: held treated as off -> the `held` case fails; no pre-delivery release -> the failed-save pin fails (hang, bounded by the test time limit).

Gates at 51cc3d9: package 1322 / CloudSyncTests 429 in 33; hosted 753 / 94 clean on two consecutive full runs (exit 148 only the post-success
mirror diagnostic); release-check 17 PASS; rules-check 22 PASS + 1 INFO; probe grep empty; `SpotterKVSSeedOnce` 0 / 0; TV unit leg 77 / 0 / 0.
Recorded, not chased: the single earlier `ScheduleStoreTests.gamesRevisionAdvances...` failure (proceed-noted by the reviewer); it did not recur.

### Follow-up round: no verdict before startup has read consent

`start()` marks the coordinator started before it waits for the sources store and takes the serial gate, so a background flush in that window
reached `apply` through the not-yet-started engine, which answers with an empty generation-0 outcome (equal to the engine's initial generation).
The initial `isEnabled == false` / `consentHeld == false` then granted a verdict that a later unreadable consent flag could not take back
(`settleStart` leaves an earlier verdict in place), so once the gate was installed a stale refresh could send A's password to B. `consentRead`
is set by `startLocked` the moment the flag has been read; every verdict grant and deny-mode release in `apply` requires it, so no verdict exists
before startup has read consent and completed the first pass. Pin (parameterized): a pre-start background flush while the sources store is still
loading, then startup with (a) an unreadable flag: zero provider calls, gate denied, readiness false, warning shown, zero uploads; (b) a readable
flag on a bound library: the later real verdict opens normally (both sources refresh, gate allows). Mutation: removing the guard fails (a) on the
sanity check, the gate answer, the call count and the warning (the early request is made). Code-path finding confirmed reproducible by the pin.

Gates at 657cfd2: package 1322 / CloudSyncTests 429 in 33; hosted 754 / 94 clean on two consecutive full runs (exit 148 only the post-success
mirror diagnostic); release-check 17 PASS; rules-check 22 PASS + 1 INFO; probe grep empty; `SpotterKVSSeedOnce` 0 / 0; TV unit leg 77 / 0 / 0.

## TestFlight upload of `fbbcafa` as build 14 (manual, owner-ordered)

- The owner explicitly ordered a manual archive/upload for this build, overriding the no-manual-TestFlight rule
  (2026-11-30) for this one shipment. No merge and no push happened: `main` and `origin/main` are untouched, and
  the branch `fix/sync-gate-contact` stays local.
- Built from the worktree at `fbbcafa` with `CURRENT_PROJECT_VERSION=14` (ASC max was 13): Release archives for
  `Spotter` (generic/platform=iOS) and `SpotterTV` (generic/platform=tvOS), exported with
  `method=app-store-connect`, automatic signing, `-allowProvisioningUpdates`, ASC API key `6L75VC7B9S`.
- Uploaded with `altool --upload-app -t ios`: Spotter.ipa delivery `0b9c49d8-d556-43e8-a24c-71919d3dafda`,
  SpotterTV.ipa delivery `9bd69124-de95-4611-8b58-de48c110aa28`. Both reported success with no errors.
- At upload time ASC still listed max build 13: build 14 was processing (normal; appears when Apple finishes).
  Beta groups auto-receive (`hasAccessToAllBuilds=true`).

## TestFlight upload of `3dd3532` as build 15 (manual, owner-ordered)

- Same owner order as build 14. Base: `3dd3532` (gate fix + iOS `aps-environment` + release-check
  expectation). `CURRENT_PROJECT_VERSION=15`. No merge and no push; `main` untouched.
- Archive initially failed: the App ID lacked the Push Notifications service, so the provisioning profile
  could not include `aps-environment`. Retried with `-allowProvisioningUpdates` + API key auth; Xcode enabled
  the service on the App ID and regenerated the profile, then both archives and both exports succeeded.
- Both IPAs uploaded with `altool --upload-app -t ios`, no errors.

## Push subscription `invalidArguments` resolved by zero-diff schema deploy (owner-verified)

- Symptom: `Last push subscription` read `Failed · CKError invalidArguments` on every production-signed
  launch (builds 14 and 15), while Development builds always said Registered and record fetch/save worked
  in production. CloudKit Console Logs showed `SubscriptionCreate`, PRIVATE, `USER_ERROR / BAD_REQUEST`
  in ~18 ms with no further message. `aps-environment=production` was proven in the binary, so this was
  never an entitlement problem.
- Root cause: the query-subscription *type* (`spotter-source-secrets` on `SpotterSourceSecret`) existed in
  Development (auto-created on first Dev save, visible under Development > Private Database > Subscriptions)
  but was never promoted to Production. Production > Private Database > Subscriptions was empty, and
  Deploy Schema Changes reported nothing to deploy. Researched via a research subagent (forum/SO evidence:
  identical Dev-OK/Prod-`BAD_REQUEST` cases fixed by deploying after creating the subscription in Dev).
- Fix: the owner clicked **Deploy** in the Confirm Deployment dialog **despite the empty Changes list**.
  The next phone relaunch recorded `Registered` with a fresh timestamp. No code change, no new build.
- Standing rule: the deploy dialog only counts record types/indexes/security roles, so a subscription-only
  delta shows as empty while still healing the server state. A zero-diff deploy is itself the test.
- Scope note for other users: the deploy is once per container, not per user. Every device creates its own
  per-user subscription instance at runtime once the type exists in Production; nobody else has to touch
  the Dashboard.

## Handshake row copy: "Not seen" → "Not needed" when contact exists another way (owner-ordered)

- Owner asked for the copy fix while testing favorites sync: `First iCloud handshake: Not seen` reads as a
  failure on a healthy device whose contact arrived via cache/signal/settled (the handshake is the record of
  one specific signal and may never come — by design, no code waits on it).
- `SyncDiagnosticsPresentation.handshakeText` is now contextual: Seen when `initialSyncSeen`, "Not needed"
  when contact exists another way, "Not seen" only with no contact at all (still beside the waiting help).
  One change covers iOS and tvOS (`TVSyncDiagnosticsView` renders the same sections). Plain constants kept:
  the repo has no String Catalog and this screen is owner-copy-reviewed English-only.
- Same run also repaired `SpotterTests/PrivacyManifestTests.swift`: the iOS `aps-environment` fix (`3dd3532`)
  had updated the entitlements file and `release-check.sh` but not the test pin, which still asserted
  "iOS must not carry it" — hosted tests were red since. The pin now allows `development` on both targets
  (Xcode maps to production at distribution) and the negative controls assert `production` is rejected.
- Verification (agent simulator `0F9489BB`, `xcodebuild test -only-testing:SpotterTests`): exit 0,
  754 Swift Testing passes, 0 failures; `SyncDiagnosticsTests` and `PrivacyManifestTests` suites pass.
  `scripts/rules-check.sh`: all PASS lines present. Package (SpotterKit) untouched by this change.

## End-to-end verified by owner (2026-12-06)

- TV: `Last push subscription` reads Registered (zero-diff deploy healed Production for both devices,
  no per-user action needed); library and credentials present with no TV re-entry.
- Sync proven both directions phone ↔ TV (favorites/library edits arrive on the other device).
- Remaining render item: the "Not needed" handshake copy rides the next app install (build 15 binary
  still shows "Not seen").
