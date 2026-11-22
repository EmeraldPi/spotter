# Adversarial Plan Review — Phase 6 Tranche 1 (Correctness)

**Date:** 2026-11-22
**Reviewer:** `opencode-go/gemini-4-argon`
**Plan under review:** `docs/superpowers/plans/2026-11-22-phase-6-tranche-1-correctness.md`
**Spec:** `docs/superpowers/specs/2026-11-22-phase-6-hardening-design.md` (§5 Tranche 1 items 1–7, Done rule, fix boundary, verification matrix)
**Verdict:** **APPROVE WITH CHANGES**

The plan is tight, disciplined, and tracks the spec's seven Tranche 1 items and fix boundary closely. However, there are a few behavioral gaps and test defects that must be corrected before owner sign-off and execution.

---

## Findings (Ranked by Importance)

### 1. [High] Task 7: `addToMultiview` and `replace(tileID:with:)` still silently drop disabled-source requests
- **What is wrong:** Task 7 states: *"Today, `PlaybackCoordinator.play` / the transfer path set `problem = .sourceUnavailable` (lines 273 and 507) with no player, and no view reads `coordinator.problem` for that case, so the tap silently does nothing."* While `play(_:)` sets `problem = .sourceUnavailable` when `!admits(request)` (line 272–275), look at `addToMultiview(_:fromSingleID:)` (`PlaybackCoordinator.swift:346`) and `replace(tileID:with:)` (`PlaybackCoordinator.swift:474`):
  ```swift
  func addToMultiview(_ request: PlaybackRequest, fromSingleID: UUID? = nil) async {
      guard admits(request), isForegroundEligible else { return }
  ```
  ```swift
  func replace(tileID: UUID, with request: PlaybackRequest) async -> Bool {
      guard admits(request), isForegroundEligible, multiview.tile(id: tileID) != nil else { return false }
  ```
  In addition, inside `transfer(...)` (`PlaybackCoordinator.swift:497–511`), if `enabledSources` flips while waiting at `validationWaiters` or `waitForAudio()`, `isCurrent()` returns `false` because `admits(request)` is now `false`, and line 505 (`guard isCurrent() else { return false }`) exits *before* line 506 (`if rejectedTransfers.contains(token) { problem = .sourceUnavailable }`).
  Consequently, tapping the `+` ("Add to Multiview") button on a `StreamRow` (`StreamRow.swift:64`) or choosing a stream in `MultiviewStreamPicker` (`MultiviewStreamPicker.swift:52`) after its source was disabled will **still silently do nothing** without setting `problem = .sourceUnavailable`.
- **Why it matters:** Review Focus #5 and Spec §5 item 3 / item 5 require that *"Pushed detail/playback from a now-disabled source is refused by coordinator validation (`.sourceUnavailable`, no engine)"* and *"Tapping a stream whose source was just turned off: The user should see an explanation, playback should not silently do nothing, and no engine should start."* Leaving `addToMultiview`, `replace`, and mid-transfer source disable silent violates that requirement on Game page `+` taps and Multiview Swap taps.
- **What to change:**
  1. In `addToMultiview(_:fromSingleID:)` and `replace(tileID:with:)`, check `guard admits(request) else { problem = .sourceUnavailable; return ... }` before checking `isForegroundEligible` (matching `play(_:)`).
  2. In `transfer(...)`, when `!admits(request)` causes `isCurrent()` to fail after an `await`, set `problem = .sourceUnavailable` before returning `false`.
  3. Add unit tests in `SourceRefusalPresentationTests` covering `addToMultiview` and `replace(tileID:with:)` with a disabled source (both upfront and disabled while awaiting validation), and verify that when `singlePlayer != nil` (e.g., `addToMultiview` from the full-screen player), either the refusal is surfaced or `singlePlayer` state is explicitly defined (note: if a user taps `+` on a game page while `singlePlayer == nil`, `sourceRefusalMessage` is non-nil and presents the root alert).

---

### 2. [High] Task 2: `streamToFile` cancellation and mid-stream failure cleanup / `cancel()` contract is underspecified for the chunk loop
- **What is wrong:** Task 2 Step 3 specifies calling `stream.cancel()` on non-2xx status and on file-creation/write errors, and says: *"A transport error before the response, a non-2xx status (call `stream.cancel()` first), or an error thrown while iterating the stream becomes `SourceProblem.unreachable`."* It omits two critical details of the chunk-iteration loop (`for try await chunk in stream`):
  1. When `for try await chunk in stream` exits via a thrown error (mid-body network failure, e.g. `midBodyFailureFallsThroughToNextGuideURL`, or cancellation), `stream.cancel()` should be called on every early exit (Review Focus #1: *"and the stream should be cancelled on every early exit"*). While `HTTPByteStream.Iterator.next()` attaches `onCancel` to task cancellation *during* `nextChunk()`, a task cancelled *between* loop iterations (during `fileHandle.write(contentsOf:)`) or a mid-body transport error or a `.storage` write error will not call `stream.cancel()` unless `defer { stream.cancel() }` (or explicit `stream.cancel()` on every throw path) is used.
  2. When url 1 fails mid-body after writing partial bytes to `directory.appending(path: "download")`, `loadGuide` must ensure `downloadedAny` remains `false` (it does, because `downloadedAny = true` is after `streamToFile` returns) AND the partial file is removed before trying url 2 (it is, because `directory` is created per-URL inside `for url in urls` with `defer { try? FileManager.default.removeItem(at: directory) }`).
- **Why it matters:** Review Focus #1 explicitly demands that *"the stream should be cancelled on every early exit"*. If `stream.cancel()` is only called on non-2xx and `.storage`, a mid-body error or a cancellation caught between reads won't cancel the underlying `URLSessionTask`.
- **What to change:**
  1. In Task 2 Step 3, specify that `streamToFile` calls `stream.cancel()` on **every** thrown exit after `loader.bytes(for:)` returns (or unconditionally via `defer` if `cancel()` is safe after normal EOF, or in the `catch` block of the read/write loop before rethrowing `.unreachable`, `.storage`, or `CancellationError`).
  2. In `SourceLoaderTests`, add an assertion (or extend `guideNon2xxCancelsStream` / `midBodyFailureFallsThroughToNextGuideURL`) verifying `stream.cancel()` is also invoked when a write fails (`.storage`) or when cancelled mid-stream.

---

### 3. [Medium] Task 6: `GamesView` uses `scheduleStore.hasLoaded`, not just `lastFullFetch != nil`, on first launch before cache load finishes
- **What is wrong:** Task 6 defines:
  ```swift
  static func resolve(hasFetched: Bool, isRefreshing: Bool, problem: String?, filter: FeedFilter) -> Self
  ```
  with `hasFetched` meaning `scheduleStore.lastFullFetch != nil`.
  Consider what happens when a user has a cached schedule snapshot that happened to contain **0 games** (e.g., an empty offseason day or all games filtered/hidden, where `lastFullFetch != nil`), OR consider the transition in `ScheduleStore.start()`:
  1. In `ScheduleStore.start()` (`ScheduleStore.swift:75–82`):
     - If a cached snapshot exists, `lastFullFetch` becomes non-nil (`snapshot.fetchedAt`), `hasLoaded = true`, and then `await refresh()` runs (`isRefreshing = true`).
     - If no cached snapshot exists, `lastFullFetch` is `nil`, `hasLoaded = true`, and `await refresh()` runs (`isRefreshing = true`).
     - If `refresh()` fails on first launch (offline, no cache), `lastFullFetch` stays `nil`, `isRefreshing` becomes `false`, and `refreshProblem` becomes `"Couldn't reach ESPN."`. Rule 2 (`!hasFetched`, with a problem → `.unavailable(problem)`) triggers as intended.
  2. **However**, what if `refresh()` on first launch returns an **empty** schedule (`games == []`), or what if **all 11 queries fail except one, or a partial problem occurs**?
     - If 1 of 11 queries succeeds with 0 games and 10 fail, `result.isCompleteFailure` is `false`! Then `ScheduleStore.refresh()` sets:
       - `refreshProblem = "Some leagues couldn't load."`
       - `lastFullFetch = now` (`hasFetched` becomes `true`!)
       - `games = []`
     - With `hasFetched == true`, `feed.isEmpty == true`, and `refreshProblem == "Some leagues couldn't load."`, Task 6 Step 3 says: *"Hide the inline `refreshProblem` footnote only when `feed.isEmpty` and the presentation is `.unavailable`."* So for partial failure with 0 games, the inline footnote `"Some leagues couldn't load."` stays visible above `"No games today"`. That works.
  3. **What if the user taps "Retry" in `.unavailable("Couldn't reach ESPN.")`?**
     - While `scheduleStore.refresh()` is in flight: `hasFetched` is `false`, `isRefreshing` is `true`, `problem` is STILL `"Couldn't reach ESPN."` (because `ScheduleStore.refresh()` does not clear `refreshProblem` at the start of `refresh()`; it only overwrites `refreshProblem = outcome.problem` at line 100 after `client.fetch` finishes!).
     - Under Task 6's rule order:
       1. `!hasFetched && isRefreshing` → `.loading`
       2. `!hasFetched`, with a problem → `.unavailable(problem)`
       Because Rule 1 precedes Rule 2, tapping Retry immediately switches from `.unavailable` to `.loading` (`ProgressView("Loading games…")`), AND while `.loading` is shown (`feed.isEmpty` is true, presentation is `.loading`, NOT `.unavailable`), look at Task 6 Step 3:
       *"Hide the inline `refreshProblem` footnote only when `feed.isEmpty` and the presentation is `.unavailable`."*
       That means **while Retry is in flight** (presentation == `.loading`, `refreshProblem == "Couldn't reach ESPN."`), the inline footnote `"Couldn't reach ESPN."` will suddenly pop back into view above `"Loading games…"`!
- **Why it matters:** When the user taps "Retry" on the "Couldn't load games" empty state, having `"Couldn't reach ESPN."` appear as a footnote above the `"Loading games…"` spinner during the retry is a visual glitch caused by hiding the footnote *only* for `.unavailable` instead of hiding it whenever `!hasFetched` (or for both `.loading` and `.unavailable`).
- **What to change:**
  In Task 6 Step 3, hide the inline `refreshProblem` footnote when `feed.isEmpty` and the presentation is `.unavailable` **or `.loading`** (i.e. whenever `!hasFetched`, since the empty state itself owns the status until a fetch has succeeded). Add a unit test in `GamesEmptyPresentationTests` (or a boolean property `presentation.hidesInlineProblemFootnote`) asserting that both `.loading` and `.unavailable` suppress the duplicate top footnote.

---

### 4. [Medium] Task 3: `scripts/release-check.sh` check #3 (`demo-strings`) and check #7 (`no-debug-parsers`) miss other DEBUG launch-argument literals and under-test parser behavior
- **What is wrong:**
  1. In Task 3 Step 1, check #7 (`no-debug-parsers`) only runs `swiftc -typecheck` on the three pairs (`InitialPhase5Argument`, `InitialPlaybackArgument`, `InitialMultiviewArgument`). In Phase 5 (`docs/superpowers/verification/2026-11-21-phase-5.md` line 16) and Ghost Guard (`docs/superpowers/verification/2026-11-22-ghost-guard-discovery-fallback.md` line 42), the Release recipe compiled the parsers with no `-D DEBUG` **and executed a small assertion program** verifying that `parse(...)` actually returns `nil` when passed the demo flags (proving the parser doesn't accidentally parse flags in Release). `-typecheck` alone only proves it compiles without `DEBUG`, not that `parse` returns `nil`.
  2. In check #3 (`demo-strings`), the grep pattern is:
     `SpotterDemoContent|SpotterPhase5Demo|SpotterPlaybackDemo|SpotterMultiviewDemo|Phase5PreviewData|GhostGuardPreview`
     What about the other DEBUG-only launch argument strings in `Spotter/App/` and `Views` (`-SpotterUnitTestHost`, `-SpotterInitialTab`, `-SpotterInitialDay`, `-SpotterOpenGame`, `-SpotterInitialStreamKind`, `-SpotterProgressDemo`, `-SpotterChromeRevealDemo`)? Spec §3 says: *"DEBUG launch flags stay compiled out of Release (`swiftc` no-DEBUG check pattern)."*
- **Why it matters:** If `scripts/release-check.sh` is the canonical encoded Release recipe ("encodes the Release recipe once"), weakening check #7 from "returns `nil` without `DEBUG`" to just `-typecheck`, and omitting the other `-Spotter*` DEBUG launch flags from the `strings` check, makes the script weaker than the manual recipe documented in `AGENTS.md` and prior verification records.
- **What to change:**
  1. Expand check #3's `strings -a "$APP/Spotter"` pattern to include all `-Spotter*` debug launch flags (`SpotterDemoContent|SpotterUnitTestHost|SpotterInitialTab|SpotterInitialDay|SpotterOpenGame|SpotterInitialStreamKind|SpotterPhase5Demo|SpotterPlaybackDemo|SpotterMultiviewDemo|SpotterProgressDemo|SpotterChromeRevealDemo|Phase5PreviewData|GhostGuardPreview`).
  2. In check #7, either run the small host/macOS `swiftc` assertion snippet (or `swift -e` / compiled binary) confirming `InitialPhase5Argument.parse(["-SpotterDemoContent", "-SpotterPhase5Demo", "search"]) == nil` (and likewise for Playback and Multiview), matching the Phase 5 and Ghost Guard verification records.

---

### 5. [Medium] Task 4: `disablingSourceDuringInFlightScanNeverPublishesItsRows` test has a subtle timing assumption on `channelGate`
- **What is wrong:** Look closely at the first test in Task 4 Step 1:
  ```swift
  @Test func disablingSourceDuringInFlightScanNeverPublishesItsRows() async {
      let rig = Rig()
      let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
      await rig.sleepGate.open(); await rig.channelGate.close()
      let first = rig.start("lakers", enabled: [sourceA, sourceB], sources: sources)
      await rig.channelGate.untilEntered(1)                    // scan of {A,B} is running
      let second = rig.start("lakers", enabled: [sourceA], sources: sources)   // same revision
      await rig.channelGate.open()
      await first.value; await second.value
      #expect(names(rig.store.results) == ["Lakers A"])
      #expect(await rig.channelScans.value == 2)
      #expect(rig.store.isSearching == false)
  }
  ```
  Trace what happens when `second = rig.start("lakers", enabled: [sourceA], sources: sources)` is called:
  - `rig.start` spawns an unstructured `Task { @MainActor in await store.update(...) }`.
  - On the very next line of the test (`await rig.channelGate.open()`), `second`'s unstructured `Task` **has not necessarily started running yet**!
  - If `await rig.channelGate.open()` runs on the actor/executor before `second`'s `Task` enters `store.update(...)`, then `first` will wake up from `channelGate.wait()`, finish `searchChannels`, and **publish `["Lakers A", "Lakers B"]`** before `second` even begins! Then `second` will run and overwrite it with `["Lakers A"]`.
  - That means the test would pass even if `first` *did* publish its rows, AND `second` would not actually be testing disabling a source *during* an in-flight scan!
- **Why it matters:** `rig.start(...)` returns an unstructured `Task`. Without awaiting a gate inside `second` (such as closing `sleepGate` before `second` and awaiting `rig.sleepGate.untilEntered(2)`, or awaiting `rig.channelGate.untilEntered(2)` before `rig.channelGate.open()`), `rig.channelGate.open()` races ahead of `second` entering `store.update`.
  Even better: if `sleepGate` remains open, `second` will debounce immediately, load content, and enter `channelGate` as entry #2 (`await rig.channelGate.untilEntered(2)`) — or if `channelGate` is still closed, `first` is cancelled when `second` calls `applyEnabledChange([sourceA]) -> cancelChannelWork()`, which cancels `first`'s `channelWork.task` (and `SearchTestGate.wait()` throws `CancellationError` on task cancellation!).
- **What to change:**
  In `disablingSourceDuringInFlightScanNeverPublishesItsRows`:
  1. Wait for `second` to actually enter `channelGate` (`await rig.channelGate.untilEntered(2)`) — or close `sleepGate` before `second`, `await rig.sleepGate.untilEntered(2)`, verify `first` was cancelled and `store.results.channels` is empty, and then open `sleepGate` and `channelGate`.
  2. Also test with `Rig(swallowCancellation: true)` (or assert intermediate state before `second` finishes) so that even if the in-flight scan ignores task cancellation and returns `[Lakers A, Lakers B]`, the `self.channelWork?.id == id` / `gen == generation` fence prevents `first` from ever publishing `Lakers B`.

---

### 6. [Low] Task 10: Error/empty-state matrix verification should explicitly cite existing or new tests for every Spec §5 item 5 state
- **What is wrong:** Spec §5 item 5 lists: *"Error/empty-state pass: schedule failures, empty schedule, no-source banner, no-match game page, empty search, disabled-source playback refusal (`.sourceUnavailable`, no engine), connection-cap messaging."*
  Tasks 6 and 7 add code/tests for empty/unavailable schedule and disabled-source playback refusal, and Task 10 Step 2 captures `player-connection-limit.png` and lists a 12-row matrix in the verification record. However, the plan doesn't list which existing test suites prove the remaining matrix rows (e.g., `StreamsStatusTests` for no-source / none-enabled / no-match game page, `SearchPresentationTests` for empty search / prompt / problem, `ScheduleRefreshOutcomeTests` for schedule partial/complete failure, `PlaybackProblemTests` for connection-cap copy) so the implementer can verify none are missing before writing Task 10's matrix.
- **Why it matters:** Naming the exact existing test suites in Task 10 Step 3 prevents the implementer from discovering at Step 10 that a matrix row lacks a cited test or capture.
- **What to change:** In Task 10 Step 3, cite the exact test suites backing each of the unchanged Spec §5 item 5 states (`ScheduleRefreshOutcomeTests`, `GamesEmptyPresentationTests`, `StreamsStatusTests`, `SearchPrefillTests`, `SearchPresentationTests`, `SourceRefusalPresentationTests`, `PlaybackProblemTests` + `player-connection-limit.png`).
