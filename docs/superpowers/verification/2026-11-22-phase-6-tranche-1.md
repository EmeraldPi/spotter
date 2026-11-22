# Phase 6 Tranche 1 (correctness) verification record (2026-11-22)

Plan: `docs/superpowers/plans/2026-11-22-phase-6-tranche-1-correctness.md`. Evidence baseline: HEAD `6e41f85` (Tasks 1–9 landed) plus this record's commit. Tranche status: **landed, owner acceptance pending. Not Done until the owner accepts.**

Agent simulator `0F9489BB-B851-4084-BD4B-AD441DFB84C5` was the only clean-install target (uninstall + install + launch). The owner iPhone `E4622C39-E9F0-40EE-A185-74893B668F50` received only in-place `simctl install` mirrors of the identical Debug build (no uninstall, terminate, erase, launch or demo arguments). No live ESPN schedule or IPTV requests were made by any step here (demo-mode ESPN logo loads only). The Release build was not installed anywhere.

## Commands

| Command | Derived data | Result |
|---|---|---|
| `SPOTTER_DERIVED_DATA=<fresh> scripts/test.sh` (package tests, `build`, hosted `test -only-testing:SpotterTests`, in-place owner mirror) | `/private/tmp/claude-501/s/dd.AXvY` (fresh, removed afterwards) | **exit 0**, `** TEST SUCCEEDED **`, owner mirror succeeded |
| ↳ package `swift test --package-path SpotterKit` | n/a | ten test runs: 38+28+14+49+21+10+148+81+158+105 = **650** tests, 0 failures |
| ↳ hosted `SpotterTests` | as above | **447 tests in 59 suites** passed, 0 `✘` |
| `scripts/release-check.sh <fresh>` | `/private/tmp/claude-501/s/rel.*` (fresh, removed afterwards) | **exit 0**, every check `PASS` (table below) |
| Capture: clean install on the agent simulator of the test build, launch `-SpotterDemoContent -SpotterPlaybackDemo connection-limit`, 6 s wait, `simctl io screenshot` | test build above | `player-connection-limit.png` written and inspected |

Baseline comparison: ghost-guard baseline was 647 package / 416 hosted. The package gained 3 (647 → 650); the hosted total gained 31 (416 → 447). Per-task counts recorded in the task reports (418 after Task 1 … 447 after Task 9) are consistent with that. The package run count shows 14 tests in the third run where the ghost-guard record showed 15, and 158 in the ninth where it showed 152; these runs are per-target, and the net result is +3 (the exact per-target attribution was not reconciled).

## Release checks (`scripts/release-check.sh`)

The brief expected 7 `PASS` lines; the script as built prints 9 (the demo-strings and no-debug-parsers checks each have a second sanity/list leg). All 9 passed:

| Check | Result |
|---|---|
| `fixtures` (Phase-1 Preview Content JSON absent from Release) | PASS |
| `manifests` (app `PrivacyInfo.xcprivacy` and `AetherEngine_AetherEngine.bundle/PrivacyInfo.xcprivacy` present) | PASS |
| `demo-strings` (no `-Spotter*` demo flag literals in the Release binary) | PASS |
| `demo-strings-list` (all 12 `-Spotter*` literals in the tree covered by the pattern) | PASS |
| `ffmpeg-set` (one dynamic FFmpeg set, `AetherLib<name>.framework`) | PASS |
| `licenses` (9 bundled license texts) | PASS |
| `lockfiles` (workspace and `SpotterKit` `Package.resolved` tuples identical) | PASS |
| `no-debug-parsers` / `no-debug-parsers-sanity` (demo parsers return nil without `DEBUG`; with `DEBUG` they parse) | PASS / PASS |

A Release build proves neither live endpoint coverage nor real-stream acceptance.

## Images actually inspected

| File | Observed |
|---|---|
| `docs/screenshots/phase-6-tranche-1/player-connection-limit.png` | Full-screen player (dark) over a black surface titled "Demo Sports 1" with close, info and add-to-Multiview buttons, then the exact `.connectionLimit` copy "Your IPTV provider's connection limit was reached. Remove another stream or wait, then retry." with **Retry** and **Try next stream** buttons, play and volume controls below. Clean install on the agent simulator, 6 s wait. |
| `docs/screenshots/phase-6-tranche-1/prefill-plain-demo.png` | (Task 5) Search tab after tapping "Search Channels" on the demo no-match game "Hornets at Lakers": query "Hornets Lakers", "No matching channels". |
| `docs/screenshots/phase-6-tranche-1/prefill-reopen-1-detail-pushed-in-search.png` | (Task 5) the game detail pushed inside the Search stack. |
| `docs/screenshots/phase-6-tranche-1/prefill-same-query-reopen.png` | (Task 5) Search root again after a second "Search Channels", same query, no spinner. Nearly identical to the first by nature; the reopen proof rests on the describe-all excerpt `prefill-describe-all-excerpts.txt` (hand-trimmed from a real `idb describe-all` run) plus `SearchStoreTests.sameQueryReopen…`. |

The three prefill images were inspected during Task 5 (not re-captured here). Nothing else was rendered.

## Error and empty-state proof matrix (spec §5 item 5)

Every named test was confirmed to exist (by name, in the source) and the suites were part of the green P and A runs above. Copy is read from the source.

| State | Exact copy (source) | Proof |
|---|---|---|
| Schedule complete failure, with cache | "Couldn't reach ESPN. Showing schedule from \<relative\>." (`ScheduleRefreshOutcome`) | package `ScheduleRefreshOutcomeTests.completeFailureKeepsCacheWithRelativeMessage` |
| Schedule complete failure, no cache | "Couldn't reach ESPN." | package `ScheduleRefreshOutcomeTests.completeFailureWithoutCacheHasShortMessage` |
| Schedule partial failure | "Some leagues couldn't load." | package `ScheduleRefreshOutcomeTests.partialFailureMergesAndReports`; hosted `GamesEmptyPresentationTests.fetchedWithPartialProblemIsPlainEmpty`; Task 8 `DiscoveryFallbackStoreTests.sustainedOutageKeepsBannerAndGamesAcrossRefreshes` |
| Empty schedule | "No games \<today/tomorrow\>" (`GamesEmptyState`, `.empty`, no description) | hosted `GamesEmptyPresentationTests.fetchedWithPartialProblemIsPlainEmpty` (a fetched empty feed resolves to `.empty`) and `hidesInlineProblemFootnote` (`.empty` keeps its footnote). Rendering is an owner check. |
| Filtered empty | "No live games right now" / "No games \<day\>", "Try clearing your filters.", "Show all" | hosted `GamesEmptyPresentationTests.fetchedWithFiltersIsFiltered` |
| Never loaded / offline first launch / Retry in flight | "Loading games…" (`.loading`); "Couldn't load games" + message + "Retry" (`.unavailable`) | hosted `GamesEmptyPresentationTests.neverFetchedAndFailingIsUnavailableNotEmpty`, `neverFetchedWhileRefreshingOrBeforeStartIsLoading`, `offlineFirstLaunchResolvesToUnavailable`, `hidesInlineProblemFootnote` (includes the Retry-in-flight case). **The `#Preview("Empty – couldn't load")` was not rendered (owner check).** |
| No-source game page | "Add an IPTV source to find streams" (`SourcesBanner`) | hosted `StreamsStatusTests.noSourcesWinsOverEverything` |
| None-enabled game page | "Turn on an IPTV source to find streams" | hosted `StreamsStatusTests.allSourcesDisabledAsksToTurnOneOn` |
| No-match game page, with prefill | "No streams found" / "None of your channels seem to show this game." / "Search Channels" | hosted `StreamsStatusTests.enabledSourcesPendingThenNoStreams`; `SearchPrefillTests` (5: `usesBothShortNames`, `blankShortNameFallsBackToDisplayNameThenAbbreviation`, `identicalNamesAppearOnce`, `allBlankFallsBackToGameNameThenEmpty`, `trimsWhitespaceAndNewlines`); captures `prefill-plain-demo.png`, `prefill-same-query-reopen.png`; `SearchStoreTests.sameQueryReopenAfterPushedDetailReusesCachedChannels`, `sameQueryReopenAfterCancelledDebounceCompletes` |
| No-match game page, without prefill | button hidden when the query is empty | `SearchPrefillTests.allBlankFallsBackToGameNameThenEmpty` (query `""`). The view's hiding branch itself is not hosted-tested (one-line `if !query.isEmpty`). |
| Empty search / prompt / channel problem | "Search teams, games, channels" (prompt); "No Results" + "Try different words…" ; "Search Failed" + the problem message | hosted `SearchPresentationTests.noProblemKeepsTheOrdinaryStates`, `channelErrorWithNoTeamsOrGamesShowsTheProblemNotNoMatch`, `hitsStillShowResultsAlongsideAProblem` |
| Disabled-source refusal (`.sourceUnavailable`, no engine) | alert "Stream unavailable" / "OK"; message "This stream is no longer available from an enabled source." | hosted `SourceRefusalPresentationTests` (9: `refusedDisabledSourcePresentsAndAcknowledgeClears`, `disablingAPlayingSourceRaisesNoRefusalAlert`, `acknowledgeIsNoOpWithoutRefusal`, `addToMultiviewWithDisabledSourceIsRefusedVisibly`, `addToMultiviewRefusalPrecedesForegroundCheck`, `replaceWithDisabledSourceIsRefusedVisibly`, `addToMultiviewDisabledWhileAwaitingValidationIsRefusedVisibly`, `replaceDisabledWhileAwaitingValidationIsRefusedVisibly`, `refusalWhileSinglePlayerIsUpIsNotAlertedAndCloseClearsIt`); existing `SearchPlaybackEntryTests.disabledSearchSourceIsRefusedWithoutEngineStart`, `PlaybackReconciliationTests.requestWithDisabledSourceStartsNoEngine`. The alert's rendering/tap is not UI-tested (owner check). |
| Connection cap | "Your IPTV provider's connection limit was reached. Remove another stream or wait, then retry." | package `PlaybackProblemTests` (`classification` cases incl. `sourceRateLimited`/`sourceRefused` + 509 → `.connectionLimit`; `fixedCopy` pins the exact string) plus `player-connection-limit.png` |
| Sources tab empty state | "No sources yet" (`SourcesEmptyState`) | **No test and no capture** in this tranche (unchanged code; preview-only). Recorded honestly; not a Tranche 1 change. |

## Task 1 privacy audit (outputs and observations)

- Required-reason API grep: the only hit is `ESPNScheduleClient.swift:17` (`systemUptime` monotonic clock), covered by the new app `Spotter/PrivacyInfo.xcprivacy` (no tracking, no collected data, `NSPrivacyAccessedAPICategorySystemBootTime` reason `35F9.1`). AetherEngine and FFmpeg ship their own manifests (confirmed by `release-check.sh` `manifests`).
- URL-literal grep hosts: `demo.invalid`, `example.com`, `old.example.com`, `github.com` (source link), `site.api.espn.com`, `site.web.api.espn.com`. Nothing else.
- Observation: `TeamLogoView` uses `AsyncImage`, so ESPN logo traffic goes through the shared `URLCache` (allowed ESPN traffic; recorded, not changed). Channel logos stay on the private no-cache `ChannelLogoCache` loader.
- Task 2 follow-on: `HTTPDataLoading.download(for:)` removed; guides stream through `bytes(for:)` into the swept work directory; credential-bearing requests are `bytes(for:)` or `data(for:)` only.

## Accepted risks and owner checks to carry

- **Task 2 (accepted risk):** guide bodies are iterated through `URLSession.AsyncBytes` byte by byte into the work file, which may be slower than a bulk download on large real guides. Unit tests prove correctness (a >1 MB, >150-chunk, 6000-programme guide is byte-identical) but not throughput. **Owner check: time a real Xtream guide refresh with a large guide.**
- **Task 5 deferred minors:** the one-side-blank prefill case (uses the other side) has no test; `PreviewData`'s demo still builds the prefill query by hand (DEBUG-only drift risk); the describe-all excerpt is hand-trimmed.
- **Task 6:** test temp-file cleanup and an unused import are optional hygiene; visuals and the new copy ("Couldn't load games", "Retry") are owner checks.
- **Task 7:** `SourceRefusalPresentationTests.disablingAPlayingSourceRaisesNoRefusalAlert` pins nothing alone; the refusal branch after the audio wait is untested; the shared `problem` slot can be overwritten by a later problem, and a background-triggered refusal can alert when the user returns (notes for the copy review). Alert rendering and tap are not UI-tested.
- **Task 8 (not provable offline, non-gating):** real header-discovery 5xx while personalized recovers; whether real personalized tennis rows carry `competitionId` (otherwise the tennis fallback honestly yields `Games: 0`); the real offseason baseball envelope; behavior under a real multi-hour outage.
- **Task 9 (accepted, not fixed):** a lightning delay plus extra time can exceed the 4 h soccer window and lose live treatment; a rendered screen re-evaluates only on its next body update (no clock driver).
- **Formal Instruments run** for the 100k-channel search remains not done; the owner's field report (Phase 5 record) stands in. Unchanged by this tranche.
- **New copy for owner review at sign-off:** "Couldn't load games", "Retry", "Stream unavailable", "OK".

## Pending owner checks

- Render `#Preview("Empty – couldn't load")` (light, dark, large text) and confirm "Retry" refreshes.
- See the "Stream unavailable" refusal alert on a real disabled source (and confirm it does not appear over the player).
- Run a real Xtream guide refresh after Task 2 (correctness and throughput).
- Check iPad, VoiceOver and About link taps (Tranche 2 scope).
- Phase 5 pendings are unchanged.

The tranche is **not Done** until the owner accepts.
