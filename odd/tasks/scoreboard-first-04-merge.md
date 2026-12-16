# Live Score Freshness #04 — Merge Live Updates by Team ID (After)

Ticket: `.scratch/live-score-freshness/issues/04-merge-live-updates-by-team-id-without-losing-broadcast-data.md`
(main checkout only). Worktree `feat/scoreboard-first` at `b6005a3` before this change.
Baseline: `odd/tasks/scoreboard-first-baseline.md` (#03, D1–D3 unchanged by this ticket).

## Change

One reusable pure merge in `SpotterKit/Sources/ESPNClient/ScheduleMerge.swift`:
`ScheduleMerge.mergingLiveUpdate(cached:incoming:) -> Game?`, wired into `mergingPoll` for games
already stored (new ids still append as discovery).

- Valid only when event id and league id match and both games carry the same two distinct,
  non-empty team keys. Wrong league, missing/duplicate keys, changed opponents, an `.unknown`
  incoming state, reopening a final, or regressing live→scheduled return `nil` (uncovered):
  `mergingPoll` keeps the stored game untouched instead of freshening the wrong fixture.
- A valid update adopts `incoming.status` (state + period/clock detail) and each score mapped by
  team key, so reversed home/away cannot swap scores. Downward corrections apply; a payload with
  a missing score keeping the cached score while adopting the clock.
- Discovery identity wins: cached league, start date, game name/shortName, competitor names,
  abbreviations, colors, light/dark logos, `isHome` orientation and broadcasts. Empty/nil cached
  fields are filled from the matching incoming competitor; broadcasts are adopted only when the
  cached list is empty. A no-op update returns a game equal to the cached one, so
  `ScheduleStore.publishGames` sees no change (no revision churn).
- While the incoming state is scheduled, cached scores are kept (never adopted): a scoreboard
  0–0 against missing scheduled scores manufactures neither a visible pre-game score nor a kickoff.
- `mergingPartialResult` (trusted full discovery) is unchanged: fresh copies replace wholesale,
  so legitimate schedule changes, final reopening (D2, still a known issue at that seam) and
  tennis pre-split drops behave exactly as before. Endpoint selection and persisted format are
  untouched; no rollout beyond the merge boundary.

## Tests

- `SpotterKit/Tests/ESPNClientTests/ScheduleMergeTeamIDTests.swift` (15 tests): synthetic
  MTSU–Auburn-style swap (asymmetric 24–10) with sparse payload at tick 48, recovery tick 49
  (MTSU 17), a swap built on the #03 `baseline-live.json` fixture (Bradford/Manchester City),
  wrong-team / wrong-league / duplicate-key / missing-key rejection, downward correction,
  clock-only update, sparse missing scores, scheduled 0–0, unknown state, live-cached +
  scheduled-incoming uncovered pin, no-op identity, pure-API nil contract,
  fill-only-missing metadata.
- `SpotterKit/Tests/MatchingTests/MatchEngineTests.swift`
  (`sparseSwappedLiveUpdateKeepsMatchesOverrideAndFavoriteIdentity`): real `MatchEngine` run
  before/after a sparse side-swapped update — national ESPN alias (pinned `Sports 1` override
  first), local `ABC 7 New York` affiliate, and favorite `TeamKey` identity are identical
  (`GameMatches` full equality), scores mapped by team (BOS 101, LAL 102).

Fixtures: `SpotterKit/Tests/ESPNClientTests/Fixtures/baseline-live.json` (swap test);
`baseline-final.json` covered by the pre-existing baseline suite. No network.

## Verification (observed)

RED (before production change, same new tests):
- `swift test --package-path SpotterKit --scratch-path $SCRATCH --filter 'ScheduleMergeTeamIDTests|MatchEngineTests'`:
  TeamID suite 12 tests failed (34 issues); matching target failed.
- `MatchEngineTests` alone on old code: 14 tests, new downstream test failed with 8 issues,
  13 pre-existing tests passed.

GREEN:
- Focused suites `ScheduleMergeTeamIDTests|ScheduleMergeTests|ScheduleBaselineTests|MatchEngineTests|BroadcastMatcherTests`:
  ESPNClient subset 27 tests in 3 suites passed (2 pre-existing D2 known issues);
  Matching subset 34 tests in 2 suites passed.
- `swift test --package-path SpotterKit --scratch-path $SCRATCH`: exit 0, 1,352 tests passed
  across 11 target runs (1,337 at #03 baseline + 14 team-ID + 1 downstream), 2 known issues (D2).
- `git diff --check`: clean (see subagent handoff for scoped `aft_inspect` result).

Correction batch (hosted breakage from independent verification; no production change):
`traceGame` seeds now carry the real header-nba team IDs for 401910007 (away "29", home "5";
placeholder IDs kept for trace-b/second-nba, whose ids never appear in a payload and are only
omission targets — `seededLiveGame` in ScheduleLeaseTests untouched, its test asserts request
counts only), and `ScheduleLeaseHarness.liveUpdatePayload()` mutates 401910007 to a valid live
90–84 update so `removingOneOwnerLeavesTheOtherOwnersNextTick` asserts the merged scores.
Hosted RED (pre-fix, heavy-gated xcodebuild on agent iPhone `0F9489BB-…`, exit 65): 64 tests /
7 suites, 18 issues incl. 6 known — ScheduleStoreTests 5 passed / 3 failed
(`livePollPublishesCompletedQueryWhileSlowerQueryIsHeld`, `tracedUpdateThroughMissStaleAndFinal`,
`liveOnlyFilterKeepsPollingDemandWhileOnlyStaleGameRemains`), ScheduleLeaseTests 15 passed / 1
failed (`removingOneOwnerLeavesTheOtherOwnersNextTick`), other 5 suites fully passed.
Hosted GREEN (same command/suites, ** TEST SUCCEEDED **): 64 tests in 7 suites passed with
6 known issues — ScheduleStoreTests 8, ScheduleLeaseTests 16, ScheduleBaselineTests 14
(11 passed + 3 expected-failure nodes = 6 known-issue expectations), ScreenLiveLeaseTests 3,
PlaybackScoreRefreshTests 4, PlaybackScoreDemandTests 9, GamesPollDemandTests 10.
Package after correction: exit 0, 1,353 tests passed (ESPNClientTests run 128, +1 pin test),
2 known issues (D2).

## Acceptance mapping (#04)

- [x] Swap with asymmetric scores reproduced, tick-49 recovery, wrong-team rejected, downward
  correction and clock-only update on same keys shown (`ScheduleMergeTeamIDTests`).
- [x] Scheduled missing scores vs scoreboard 0–0 does not manufacture kickoff/pre-game score.
- [x] Real matching downstream: `ABC 7 New York` local affiliate, ESPN national alias, existing
  pin override — identical `GameMatches` (channels/order/pin) and favorite identity before/after
  a sparse update; no-op update is an identity merge (no revision churn at the store seam).
- [x] RED → GREEN focused merge + matching suites, then full package suite. No endpoint or
  persisted-format change; new-game discovery, tennis compound ids (`~` supersession) and MMA
  grouping (builder-side `mergeDuplicates`) untouched.

## Gaps / follow-ups for later tickets

- `ScheduleStore` coverage still keys poll acceptance by game id presence before merge;
  wiring an uncovered (nil) merge to a poll miss belongs to the rollout tickets, not #04.
- Hosted suites now run (see correction batch above): the merge contract, not the tests, was
  kept; only fixture seeds/payloads in tests changed.
- D2 (`mergingPartialResult` final regression) deliberately unchanged here.

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directory named in the handoff.
