# Phase 4 Plan — Adversarial Review

**Plan:** `docs/superpowers/plans/2026-11-20-phase-4-playback-multiview.md` (12 tasks)
**Baseline:** `a445adc`; plan commit `a7640b0`
**Reviewer:** `opencode-go/deepseek-v4.1-flash#max` — owner override for Phase 4. This review supersedes the plan's `opencode-go/gemini-4-argon` gate and satisfies it.
**Date:** 2026-11-20
**Verdict:** **APPROVE WITH CHANGES**

---

## 1. Verdict

**APPROVE WITH CHANGES.** The plan is unusually well grounded: nearly every interface claim in "Verified starting point" matches the code, the AetherEngine contracts match the pinned `docs/api.md` at `7.70.0` (revision `3cfe848…`), and the review focus list names the real failure modes. The test strategy is mostly sound, and the engine/lifecycle constraints are conservative in the right places.

It should **not** start implementation unchanged. Five changes alter public interfaces (the surface seam, admission ordering, audible-tile failure, the scene/suspension entry point, and the recovery ladder), and two more make required tests impossible as written (Tasks 8 and 11). Those are not polish items; implementing around them will produce churn or ship the exact bugs the plan is trying to prevent.

- Not APPROVE because LB-2 through LB-8 change interfaces or test seams that later tasks build on.
- Not REJECT because the plan's structure, task order and engine contracts are correct; the fixes are local to the plan and do not require a redesign.

**Gate:** amend the plan for LB-1…LB-11 (and decide LB-12/13), then obtain owner sign-off. Implementation may begin after that; Task 12 step 5 should name this review rather than commissioning a second reviewer.

### Review basis — claims checked against the tree

| Plan claim | Result |
|---|---|
| No `Playback` target/products in `SpotterKit/Package.swift` | True. Seven products, seven test targets, no remote dependency. |
| `Channel` has `id`, `sourceID`, `name`, `quality`, `logoURL`, secret-bearing `streamURL` | True, plus `normalizedName`, `tvgID`, `tvgName`, `group`, `number`, `isBackup`, `guideChannelID`. |
| `StreamMatch` does not carry a Source or alternate URL | True. It carries `channel`, `sourceName`, `sourceOrder`, `kind`, `score`, `network`, `programme`, `alsoIn`, `isPinned`. |
| `GameMatches.broadcast == national + local`; `list`, `best`, `firstNonEmptyKind`, `streamCount` exist and `best` is National→Local→Guide→Name | True (`GameMatches.swift`). |
| `SourcesStore.sources/statuses/contentRevision/hasLoaded/matchContent()/channels()` and source-scoped `SourceContent` | True. `matchContent()` omits a source whose cache read fails — relevant to Task 6. |
| `SourceStatus.maxConnections` is advisory | True; only displayed in `SourceStatusLine`. |
| `MatchStore.matches(for:)`, `results`; `ScheduleStore.game(id:)`; scores are optional `String` | True. |
| `setLiveContentVisible(_:)` owns one Boolean and restarts its polling task on every call | True (`ScheduleStore.swift:93-104`). Three call sites: `GamesView`, `LeagueGamesView`, `GameDetailView`, all with the 300 ms sleep. |
| `GameDetailView` owns `ComingSoonAlert?`; `GameStreamsSection` sends Watch/row/plus taps to it | True. |
| `StreamListSection.onAddToMultiview` takes no match argument | **True — the plan's warning is correct.** `StreamRow` has the same no-arg closure (`StreamRow.swift:9,64`), so the fix must bind the row's own match at the list or row level. |
| `WatchButton` already takes an action closure | True. |
| `SpotterApp` owns stores; `RootTabView` owns tab selection and supplies `openTab`/`openSearch`; Multiview is the placeholder | True. |
| `SpotterTests` is hosted; link package products to Spotter only | True: `TEST_HOST`/`BUNDLE_LOADER` are set, tests use `@testable import Spotter` and import package modules without linking package products. |
| DEBUG args: `-SpotterInitialTab`, `-SpotterDemoContent`, `-SpotterOpenGame`, `-SpotterInitialStreamKind`; demo uses `demo.invalid` and skips loading | True. `PreviewData.liveGame == games[0]`; the plan never names a concrete id for the `-SpotterOpenGame` capture. |
| AetherEngine 7.70.0, revision `3cfe848…`; `docs/api.md` contracts | True. Checkout present; version/revision match. All quoted contracts (`liveSourceReset`, `liveResumeClamped`, `retryLiveSourceRecovery`, roles, `volume`, registration counting, host-managed activation) were re-read in the checkout. |
| **Not mentioned:** AetherEngine is already a direct Xcode project dependency linked to the Spotter target | **Omitted.** `project.pbxproj` has an exact-7.70.0 `XCRemoteSwiftPackageReference`, a product link in the app's Frameworks phase, and `EngineInfo.swift` imports it. `SpotterKit/Package.resolved` does not exist; only the workspace resolved file is tracked. See LB-9. |

---

## 2. Load-bearing issues

### LB-1. The review gate names the wrong reviewer (process blocker)

**What's wrong.** Plan line 5 and Task 12 step 5 require `opencode-go/gemini-4-argon` and `openai/gpt-6-luna#max`; `AGENTS.md` repeats those assignments. The owner override for Phase 4 makes `opencode-go/deepseek-v4.1-flash#max` the required gate. This review is that gate.

**Why it matters.** The controller may block waiting for a model that is no longer the gate, or treat this review as not satisfying the plan's own rule ("Do not start implementation merely because the plan file is committed"). Task 12 step 5 would commission a redundant review with the wrong authority.

**Concrete fix.** Record the override in the plan header and Task 12 step 5, and in `AGENTS.md`'s model table (a Phase-4 note is enough). Keep the owner sign-off requirement. This review satisfies the adversarial gate; owner approval is still required for the six Phase decisions.

**Blocks.** The plan gate and Task 12 step 5. No code.

---

### LB-2. `PlaybackSurface` cannot reach the engine through the seam as specified

**What's wrong.** `PlaybackEngineDriving` exposes no `AetherEngine` and no surface. `AetherPlayerSurface(engine:)` requires the concrete `AetherEngine` (verified: `Sources/AetherEngine/View/AetherPlayerView.swift:330-344`). `PlaybackSurface` is public and must mount that view, but the plan only says "mounts the driver's `AetherPlayerSurface`" and "a non-production driver uses an explicitly non-video placeholder". A downcast to the internal `AetherPlaybackEngine` happens to work inside the same module, but it is unspecified and makes the fake path awkward; `AnyView` is banned by the repo conventions, and leaking the engine into app views contradicts "Views never observe `AetherEngine` directly."

**Why it matters.** Task 2's central deliverable (rendering a real surface and a labelled fake) cannot be implemented exactly as written without inventing an accessor. Implementers will either add an ad-hoc internal accessor or reach for `AnyView`.

**Concrete fix.** Add one explicit seam: `var surfaceEngine: AetherEngine? { get }` on `PlaybackEngineDriving` (fakes return nil), or an internal `PlaybackController.surfaceEngine` that downcasts its driver. `PlaybackSurface` branches on nil: `AetherPlayerSurface(engine:)` or a small placeholder. No `AnyView`. Test that the production adapter exposes the engine and the fake yields the placeholder. If the placeholder is a nested type in the same file, amend the "one type per file" statement rather than hiding it.

**Blocks.** Task 2; the surfaces in Tasks 7 and 9.

---

### LB-3. Single→Multiview admission, ordering and audio demand

**What's wrong.** (a) `MultiviewSession.add` starts a tile's engine when the session is active ("Active nonempty session has one primary; every other engine is secondary"). Therefore the coordinator cannot satisfy "stops the single engine **before** starting the tile" (Phase decision 5) without stopping the single *before* calling `add`. If `add` then returns `.full(limit:)` — the portrait limit can be 2 even when the assignment count is below 4 — the single is already gone and the player is dismissed. (b) `addToMultiview` is `async`; if it awaits anything between stopping the single and adding the tile, iOS can suspend first. (c) The aggregate audio demand can reach zero between the single's stop and the tile's first load, deactivating and reactivating the session (an audible pop; on a capped account, a re-dial).

**Why it matters.** The plan's own Task 6 step 1 test ("Successful single→tile transfer stops single before first tile load … never has five active engines") is not achievable with a side-effecting `add` and no preflight. The handoff is the most common Multiview entry point, and a lost single on a full/portrait-cap add is a data-loss-style UX bug.

**Concrete fix.** Add a pure `canAdd`/`previewAdd(_:) -> MultiviewAddResult` to the session (no engine actions, no allocation). The coordinator's admission sequence becomes: preflight capacity/duplicate → compute and publish aggregate demand **including the pending tile** → stop the single synchronously → `add` synchronously → if add failed, resume the single. For a full session, keep the single playing until `confirmReplacement`; on confirm, stop the target, then the single, then add. Tests: `singleToMultiviewHandoffNeverDropsDemandToZero`, `fullSessionConfirmLeavesSinglePlayingUntilConfirm`, `portraitCapAddFailsWithoutStoppingSingle`.

**Blocks.** Tasks 4, 6, 7, 10.

---

### LB-4. A terminally failed audible tile silences the whole session

**What's wrong.** Task 4 step 2 covers a failed secondary ("never mutes/stops healthy peers") and a failed primary (promote one survivor). It never covers a failed **audible** tile. Every non-audible tile is at volume 0; the failed audible tile's engine is stopped on terminal failure (Task 2's `failedAndEndedEnginesAreStopped`). The result is three healthy pictures and no sound. Task 4 step 4's hedge — "not a promise that a failed/video-only source produces sound" — does not address a *known* failure.

**Why it matters.** This is precisely Review Focus 2's scenario (a capped/failed tile next to healthy ones), and it breaks "exactly one tile has audio" in the only way a user will notice immediately.

**Concrete fix.** On terminal failure or removal of the audible tile, promote the first eligible survivor in session order to audible, mute-all-then-unmute-one, and do not reload survivors. Keep the failed tile's overlay with Retry/Next. Tests: `audibleTileFailureMovesAudioToSurvivor`, `failedTileEngineIsStoppedOnce`, `failedPrimaryAndAudiblePromoteIndependently`.

**Blocks.** Task 4 (Task 9 renders the overlay that depends on this).

---

### LB-5. The background/inactive stop path is `async`, and `.inactive` is too aggressive

**What's wrong.** `PlaybackCoordinator.setContext(selectedTab:scenePhase:visibleLimit:)` is the only context entry point and is `async`. A scene change that awaits anything before `stop()` can lose the race with iOS suspension, leaving engines holding provider connections. Separately, the plan suspends on `.inactive`, which fires for Control Center, notification banners, the app switcher and some system alerts. Pulling Control Center to change volume would stop and reload up to four engines — four fresh provider connections, exactly the 509/429 case the plan guards against.

**Why it matters.** "Background stops all engines" is a lifecycle guarantee, not a best effort; and `.inactive` churn is a retry storm by another name.

**Concrete fix.** Split the entry point: a synchronous `applyContext(...)` on the main actor that performs every `stop()`, volume zeroing and active-flag change with no `await`, plus the existing `async` reconcile for channel snapshots. Call `applyContext` directly from `.onChange(of: scenePhase)` and the tab binding; no `Task` and no `await` before the stops. Suspend on `.background` and audio interruptions; treat `.inactive` as suspend only while an interruption is active or after a short grace interval (owner decision). Never auto-resume from `.active` without retained intent and eligibility. Add a test with a fake suspension barrier that asserts no `await` precedes `stop()`.

**Blocks.** Task 6 (Task 5's runtime demand; Task 11's leases).

---

### LB-6. Recovery ladder: `retryLiveSourceRecovery()` returning true can mean "no-op"

**What's wrong.** The docs define true as "the retained session accepts the request, or has a retry in flight". In the source, a retry on a running session "is a successful no-op" (`HLSVideoEngine+LiveReopen.swift:213-215`). The plan's `acceptedButNotMovingUsesWatchdog` advances 45 s and "consumes the next bounded rung", but `backoffIsOneTwoFourEightThenStops` counts "four host actions" without saying whether a rung is another `retryLiveSourceRecovery()` or a full load. `resetRetriesRetainedSourceBeforeFullLoad` ("no fresh load when recovery accepts") then contradicts the need to escape an accepted-but-dead retry.

**Why it matters.** A stuck parked session can return true indefinitely; burning four rungs on no-op retries ends in `.recoveryExhausted` without ever attempting the fresh load that would have worked. An implementer could also loop true forever.

**Concrete fix.** Pin one rule: reset → wait rung → `retryLiveSourceRecovery()`. True → wait for *new moving-phase evidence* up to 45 s. On timeout, `stop()` then a full load — never a second `retryLiveSourceRecovery()` on the same stuck session. False → full load. A transient full-load failure waits the next rung. After four attempts, stop with `.recoveryExhausted`. Adjust the three tests to `acceptedThenStalledStopsAndReloads`, `acceptedNoOpWhilePlayingIsNotARecovery` and `watchdogNeverRepeatsRetryOnStuckSession`.

**Blocks.** Task 3.

---

### LB-7. Error-kind mapping is incomplete and its default is transient

**What's wrong.** The plan maps "unknown kinds → `.unavailable`" and treats `.unavailable` as transient. `PlaybackErrorInfo.swift` defines ~24 kinds. Task 2's list covers rate limits, refusals, TLS, storage and unknown, but not `.hlsFormatUnsupported`, `.hlsIngestFailed`, `.noPlayableTrackWithinBudget`, `.masterPlaylistRejected`, `.dolbyVisionRequiresHardware`, `.demuxedAudioLiveUnsupported`, `.sourceFabricatesRanges`, `.softwarePipelineFailed`, `.audioBridgeProducedNoOutput`, `.nativeItemFailed`, `.reloadFailed`, `.liveReloadNeverReady`, `.audioSessionFailed` or `.liveSourceUnavailable`. An implementer will guess, and the safe default currently retries terminal codec/format failures four times.

**Why it matters.** Retrying an unsupported or undecodable source is a bounded but pointless hammering of the provider, and it delays the honest error the user needs.

**Concrete fix.** Add a complete kind→problem table and make the default **terminal** (`.unsupported`). Explicitly transient: `.liveSourceUnavailable`, `.sourceRefused` with a non-401/403/404 5xx, `.reloadFailed`, `.liveReloadNeverReady`. `.audioSessionFailed` → `.audioSession`; `.storageExhausted` → `.storage`; `.sourceCertificateRejected` → `.certificateRejected`; `.sourceRateLimited` by code. Test every kind in one table-driven test.

**Blocks.** Tasks 2 and 3.

---

### LB-8. Production bridge event tagging can fail the successor attempt

**What's wrong.** The bridge subscribes once per engine lifetime and tags events with the attempt ID "captured at emission". The docs allow a superseded load to publish a brief `.error` "on the way" during cancellation. If the next `load()` has already installed a new attempt ID, that late `.failed` is tagged with the **new** attempt and fails the successor. The fake-driven controller tests cannot catch this because the fake emits the old ID explicitly.

**Why it matters.** Review Focus 1's "superseded load cannot change successor" is guaranteed only at the controller; the production bridge can defeat it, and the failure will look like the new channel is bad.

**Concrete fix.** Add an explicit load epoch in `AetherPlaybackEngine`: increment on every `load`/`stop`; a sink forwards only when its captured epoch is current; a load completion for epoch E cannot clear a newer epoch. Expose an internal `handle(engineEvent:epoch:)` seam and test that a late `.failed` from epoch E−1 is dropped after epoch E starts. Also add a pure `PlaybackPhase`→`PlaybackStatus` mapping test, including `.stalled(reconnecting: true/false)`, `.seeking`, `.ended` and `.error`.

**Blocks.** Task 2.

---

### LB-9. AetherEngine is already linked to the app; a second resolution file can drift

**What's wrong.** The plan's starting point omits that the Xcode project already has `XCRemoteSwiftPackageReference "AetherEngine"` (exact 7.70.0), links the product into the Spotter target, and `EngineInfo.swift` imports it. Adding AetherEngine to `SpotterKit/Package.swift` creates a second dependency graph. `SpotterKit/Package.resolved` does not exist today; only the workspace file is tracked. AetherEngine's own FFmpegBuild and LibDovi pins are `upToNextMinor`, so the two resolutions can diverge on a patch release even with AetherEngine exact.

**Why it matters.** Task 2 step 6's "only one engine/FFmpeg dependency graph" is at risk; `swift test` and Xcode can build different FFmpeg revisions; duplicate product links can produce confusing link behavior.

**Concrete fix.** State the existing app-level link explicitly. Decide whether `EngineInfo` keeps its direct link (it must unless `Playback` exposes the version) and keep both requirements identical. Commit `SpotterKit/Package.resolved` with the same revisions as the workspace file. Task 2 and Task 12 should check that both files agree, that the checkout is one, and that a clean `swift test` plus `xcodebuild -resolvePackageDependencies` succeed.

**Blocks.** Task 2; Task 12 verification.

---

### LB-10. Task 8's row-selection test cannot test the view wiring

**What's wrong.** `GamePlaybackEntryTests` is listed as a unit suite, but the behaviour it claims to protect — "plus on second row adds that row, not best/first" — lives in `StreamListSection`/`StreamRow` closure wiring. Swift Testing can construct views but cannot tap them; `idb` is broken; there is no UI-test target. The suite would end up re-testing `PlaybackRequest.selected` (Task 1).

**Why it matters.** The exact bug the plan flags (`onAddToMultiview` takes no match) would ship untested, and the plan would claim coverage it does not have.

**Concrete fix.** Extract a pure `GamePlaybackEntry` (or `GameStreamsRouting`) with `watch(game:matches:)` and `add(game:match:matches:)` returning `PlaybackRequest?`; the view calls it in one line. Test the entry type with fixtures: second Local, second Guide, duplicate channel, empty watch. Keep the actual tap as an owner/manual check, as Task 8 step 4 already does for idb.

**Blocks.** Task 8 acceptance.

---

### LB-11. Task 11's lease integration is in a view modifier and is not unit-testable

**What's wrong.** `PlaybackDriver` is a `ViewModifier`. Its visibility-lease computation ("current single game or visible Multiview live games, only in a foreground rendered context") and its one-owner-per-screen behaviour cannot be unit-tested by Swift Testing as written. `PlaybackScoreRefreshTests` would end up testing `ScheduleStore` again.

**Why it matters.** Review Focus 5 — "one screen cannot cancel another's polling demand" — is mostly this logic; a modifier is not a test seam. The phase would claim integration coverage it cannot produce.

**Concrete fix.** Extract a `@MainActor` `PlaybackScoreDemand`/`PlaybackVisibilityLease` helper (owner UUIDs, visible games, foreground, single/multiview selection) that the modifier calls; test it with fake sessions/coordinators. Keep the modifier a thin `onChange`/`.task` adapter. `ScheduleStore` lease tests remain separate.

**Blocks.** Task 11 acceptance.

---

### LB-12. A 100k-channel scan on the main actor (medium)

**What's wrong.** `SourcesStore.matchContent()` returns every enabled source's channels — up to six figures. Task 6 says "retain lookup entries only for requested queue IDs", which means scanning that array. If the scan runs on the main actor (where the driver/coordinator live), it can hitch during a rematch or guide refresh. `AGENTS.md` explicitly warns that plain `nonisolated async` runs on the caller's actor and heavy work must be `@concurrent`.

**Why it matters.** A visible hitch while four streams play is the kind of defect this phase exists to avoid.

**Concrete fix.** Build the `[ChannelID: Channel]` lookup for the requested IDs in a `@concurrent` free function over the `Sendable` `[Channel]`, then apply on the main actor under the revision/generation guard. Add a correctness test with a large synthetic array (no timing assertion).

**Blocks.** Task 6 (performance; can land during the task if tracked).

---

### LB-13. Portrait capacity is measured only where the Multiview tab renders (medium)

**What's wrong.** `MultiviewViewport`/`.onGeometryChange` lives in `Spotter/Features/Multiview`, but `setContext(visibleLimit:)` needs a limit even when the Multiview tab has never been rendered — for example, adding from a game page in landscape. The "conservative 2 until measured" prevents a portrait violation but caps landscape adds at 2 until the tab is visited; if the limit is only refreshed while the tab is visible, a tab switch can use a stale value.

**Why it matters.** Phase decision 2's capacity rule should hold for adds from any screen, not only the Multiview tab.

**Concrete fix.** Measure at a container that exists for every tab (the root), or make the conservative default explicit and test adds-before-first-visit. Expose `session.visibleLimit` for the chooser. Keep the pure `MultiviewViewport` function testable.

**Blocks.** Tasks 6 and 9 (can be resolved during the task if tracked).

---

## 3. Minor issues / nits

### Interfaces and model

1. **`PlaybackRequest.queue` mutability.** Task 1 lists `queue: PlaybackQueue` but the controller must advance its cursor. Make it `var` (or store a separate cursor) and state whether the queue retains items before `selected` (they can never be reached, but they affect `next()`/identity).
2. **`MultiviewAddResult.added(UUID)` is ambiguous.** There are three UUIDs in play: `PlaybackRequest.id`, `PlaybackController.id`, and `MultiviewTile.id`. `added`/`existing` should return the **tile** ID; rename or document. `closeSingle(id:)` uses the controller ID.
3. **`PlaybackController.suspend()` status.** `suspend()` stops the engine but retains intent; it must set a visible status (`.paused` or a dedicated suspended state), not leave `.playing`. Define it and test it.
4. **`PlaybackStatus` has no `.seeking`.** `PlaybackPhase.seeking` exists. Map it explicitly (probably `.rebuffering` or ignore) and test.
5. **`.existing` duplicate add semantics.** If the existing tile is hidden/stopped, does the add select it as audible and make it visible? Phase decision 5 says "select the existing tile"; pin what that means for audio/visible pair and for the originating single.
6. **`pendingAddition` is single-valued.** A second add while a chooser is pending is unspecified. Define latest-wins or reject, and test it.
7. **`MultiviewSession` needs read-only `visibleLimit`/`capacity`.** Task 10's chooser must identify the current 2/4 limit; `MultiviewAddResult.full(limit:)` is not available before an add.
8. **`PlaybackProblem.refused`/`.unsupported`/`.storage`/`.audioSession` copy is not pinned.** Task 3 step 5 pins only 509, other rate limits, TLS, reconnecting and exhaustion. Pin every fixed string in one test so no raw error can slip in.
9. **`notice` lifetime.** "Playback resumed at the current live position." needs a clear/expiry rule; otherwise it sticks for the session.
10. **`PlaybackRequest`/`PlaybackCandidate` should not gain `CustomStringConvertible`/`debugDescription`.** A default struct dump would print the secret-bearing URL. Add to the Task 12 audit.

### Views and UI

11. **`PlayerView`'s `fullScreenCover(item:)` can keep stale content when the item changes.** A→B replaces `singlePlayer`; SwiftUI may reuse the presented content. Key the content with `.id(controller.id)` or dismiss/re-present, and test A→B presentation.
12. **`PlaybackSurface` hit-testing in a tile.** Ensure the video representable does not swallow the tile's tap/long-press; put `.allowsHitTesting(false)` on the surface and the gestures on the tile container. Verify by preview/manual check.
13. **`MultiviewScoreOverlay.text(game:timeZone:)` should also take a locale** (or use a fixed locale in tests) so formatted start times are deterministic. Drop the "tennis composite IDs remain unchanged" assertion — a score formatter does not parse ids.
14. **`PlayerControls` accessibility.** Explicit VoiceOver labels/values for play/pause, mute/unmute, Add, Info and Close; the plan mentions 44-point targets but not labels.
15. **Demo mode should inject a no-op runtime.** `-SpotterPlaybackDemo` with the real `PlaybackRuntime` would activate `.playback` audio for a fake surface. Inject a fake audio runtime so screenshots and previews never touch AVAudioSession.
16. **`MultiviewStreamPicker` empty state for a game with no matches** is specified, but a game that has aged out of the schedule should fall back to the tile's retained `Game`, not an empty picker.
17. **`-SpotterOpenGame <live demo id>` never names the id.** `PreviewData.liveGame == games[0]`; either add a `-SpotterOpenDemoGame live` parser or print the fixture id in the plan so the capture is reproducible.

### Process / verification

18. **`scripts/test.sh` and `set -euo pipefail`.** To mirror on test failure while preserving the original status, capture the `xcodebuild test` exit code explicitly, mirror, then exit with the captured code. The plan requires the mirror "even when tests fail after installation" (recipe A) but the script's `set -e` would exit first.
19. **Swift Testing parallelises functions in-process.** `-parallel-testing-enabled NO` does not serialize Swift Testing functions. The global `EngineLog` registration suite must be `@Suite(.serialized)` or use unique values per test (the plan says unique values; add the trait too).
20. **Screenshot command needs the directory and destination.** `mkdir -p docs/screenshots/phase-4` before `simctl io screenshot`; the S recipe should state the build `-destination` explicitly (by UDID).
21. **Task 2 and Task 6 are very large.** Consider splitting Task 2 into "seam + controller" and "production bridge + privacy" and Task 6 into "routing" and "lifecycle/reconciliation". Each task's commit stays reviewable.
22. **Task 12 step 5 model name** — update per LB-1.

---

## 4. Missing tasks or tests

### Package tests

- **`PlaybackPhase` → `PlaybackStatus` mapping**: `.stalled(reconnecting: true)` → `.reconnecting`, `.stalled(reconnecting: false)` → `.rebuffering`, `.seeking`, `.ended`, `.error`, `.idle`, `.paused`, `.loading`, `.playing`.
- **Lazy engine creation**: `PlaybackController.init` creates no engine; `start` creates exactly one; `stop` releases it; a second `start` after `stop` creates a new one.
- **Controller deinit stops the engine** (isolated-deinit safety net) — a weak-reference test.
- **Channel removed during an in-flight load** cancels the load, stops the engine and keeps `.sourceUnavailable`; a late success cannot revive it.
- **Audible-tile failure moves audio** (LB-4) and the failed engine is stopped once.
- **`PlaybackProblem` table-driven copy test for every case**, asserting no URL/error interpolation.
- **Short (<4 byte) credential values**: assert the documented fallback, and the owner-review escalation path when redaction cannot cover a supported shape.
- **Recovery**: `acceptedThenStalledStopsAndReloads`, `watchdogNeverRepeatsRetryOnStuckSession`, `pauseDuringFullLoadRungCancels`, `sourceSwitchDuringRecoveryDropsLateEvents`, `liveResumeClampedNoticeClears`.
- **`PlaybackLoadOptions`**: `httpHeaders` empty, no subtitles/scrub readers, role/autoplay mapping (partially listed; make it exhaustive).
- **`MultiviewSession`**: `setVisibleLimit` invalid input; primary stays visible after a limit shrink; hidden audible selection; remove-while-loading; `stopAll` stops every engine before clearing; second add while pending.
- **`PlaybackQueue`**: pre-selected items retained/dropped behaviour; `advance(excluding:)` when every remaining candidate is excluded; URL replacement for the same ID.

### App tests

- **Handoff demand never zero** (LB-3), including full-session confirm.
- **`fullScreenCover` A→B content replacement** (minor issue 11).
- **`GamePlaybackEntry` pure entry tests** (LB-10).
- **`PlaybackScoreDemand`/lease tests** (LB-11): single game, visible Multiview live games, tab/background release, two owners, duplicate-true no deadline reset, late tick.
- **Source re-enable does not resurrect a pruned open queue** — document as intended (snapshot) and test it.
- **Demo mode never creates a production engine or activates audio** — a fake-factory test.
- **`StreamInfoView` pure info-row test**: only channel/source/quality, never the URL.

### Verification / process

- **Clean dependency resolution**: a clean `.build`, `swift test`, and `xcodebuild -resolvePackageDependencies`; both `Package.resolved` files agree (LB-9).
- **Release build** with `-SpotterPlaybackDemo`/`-SpotterMultiviewDemo` proving the DEBUG scenario code is not a Release dependency.
- **Clean-room check** in Task 12: no AetherEngine `Examples/` code, no Rivulet code; record it in the review checklist.

---

## 5. Open questions for the owner

1. **Six Phase decisions.** Confirm all six approval defaults, especially portrait retention/admission, stopping Multiview on other tabs/background, the separate primary-output role, and the explicit-replacement rule.
2. **Swap Stream scope.** Other games' matched streams, or only alternate matches of the current game? (Plan recommends other games.)
3. **Xtream `.ts`/`.m3u8` fallback.** Design §6.2 says the Xtream stream URL is `.ts` with an `.m3u8` fallback; Phase 2 selects one URL at load and Phase 4 decision 6 forbids rewriting. Is "no fallback" acceptable for providers whose account advertises `ts` but whose stream only serves `m3u8`? If not, this is a Phase 2/4 follow-up, not a playback tweak.
4. **`.inactive` behaviour.** Suspend on Control Center/banners (strict "visible foreground") or only on `.background` and audio interruptions (normal video-app behaviour)? A strict rule means four reloads after a volume change.
5. **Primary role vs. spec.** §6.4 says each tile uses the secondary role; the plan uses one `.primary` for display criteria/Now Playing. Confirm the deviation is intentional and record it in the decision log.
6. **Multiview on other tabs.** Stop engines and retain assignments (plan default) or keep audio playing? Confirm.
7. **Full-session plus from a game page.** Open the replacement chooser, or disable the plus in portrait when the limit is 2? The plan says "not on full/cancel", which leaves the chooser path implicit.
8. **Four tiles on a 2-connection account.** Admit four and show the 509 message, or warn before the fourth (using the advisory `maxConnections`)? The plan does the former.
9. **Real-stream acceptance.** Which source/device can the owner provide for the Task 12 codec/audio/recovery checks? A refused check remains an explicit gap.
10. **Reviewer override.** Confirm `opencode-go/deepseek-v4.1-flash#max` is the Phase-4 gate and that this review satisfies it; update `AGENTS.md` accordingly.

---

## Appendix — what is already sound (do not regress)

- The engine contracts are accurately stated: roles, `volume`-only audio switching, stop-before-release, `liveSourceReset` before first load, `hostRetriesExhaustedLiveReplay == false`, host-managed activation, `registerSecret` counting, `true` = accepted not recovered, `$playbackPhase` for chrome.
- The privacy model is right: memory-only requests, no URL/credential interpolation, engine log registration, no handlers, no persistence.
- The AetherEngine pin and revision are correct; the checkout is reachable.
- The simulator rules are followed (agent UDID for clean installs, in-place owner install, both iPhones, no owner uninstall, no name/`booted` destinations).
- The plan correctly flags the missing `StreamListSection` match argument, the single-Boolean polling API and the 300 ms workaround.
- The test strategy (fakes, manual clock, gated loaders, no live network) is the right one; the gaps above are about seams, not about using live services.
