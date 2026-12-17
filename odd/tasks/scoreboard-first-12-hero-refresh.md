# Live Score Freshness #12 — Publish Hero Results Before Unrelated Discovery Finishes

Ticket: `.scratch/live-score-freshness/issues/12-publish-hero-results-before-unrelated-discovery-finishes.md`
(main checkout only). Worktree `feat/scoreboard-first` at `5017ab5` before this change.
Predecessors: `scoreboard-first-05-reconciliation.md` (generation fences/`AcceptedTargeted`),
`scoreboard-first-07-targeted-fetch.md` (`fetchTargeted` phases), `scoreboard-first-11-hero-targets.md`
(owner-counted `heroTargetIDs` cache).

## Change

One owner-aware coordinator inside `ScheduleStore` — a single entry point,
`startHeroPollIfNeeded()`, that launches **one hero-scoped poll through the existing poll
machinery** (same `pollTask`, epoch fences, #05 generation reconciliation, incremental
`onQueryResult` sink, one snapshot save per completed poll). No second loop or timer;
discovery stays atomic by design (D1 known issues unchanged, pins not flipped).

- **Hero poll = poll core, scoped targets.** `refreshLive(targetGames:)` generalizes the
  poll core; `beginLivePoll(targetGames:)` takes an explicit target set. A hero poll targets
  `uncoveredHeroGames()`: stored poll-target games ∩ published `heroTargetIDs` ∩ not yet
  attempted this cycle ∩ not already in the active poll. Unsupported sports (tennis/MMA
  hard-excluded by the planner, unverified slugs) ride the same plan/`pollQuery` plumbing
  as any poll — never a generic site URL. Heroes ⊂ poll targets by construction (#11
  selection vs the poll window), so the intersection is the hero set in practice.
- **Cycle bookkeeping.** `heroAttemptedIDs` marks every hero included in any poll's targets
  at `beginLivePoll` (hero or regular). It resets at the two trigger boundaries: `refresh()`
  start (cached launch, manual pull, foreground ≥300 s) and `handleScenePhase(.active)`.
  Repeats coalesce through the set plus `isLivePolling`; `Task.immediate` makes the hero
  poll's synchronous begin (which sets `isLivePolling`) complete before any competing seam
  can launch a duplicate.
- **Seams (all call the same entry point):** `refresh()` start (concurrent with discovery,
  before the fetch await), `refresh()` defer (late arrivals at refresh end),
  `handleScenePhase(.active)` (foreground trigger: <300 s services hero demand due-at-trigger
  via the poll-only path; ≥300 s goes through `refresh()`), first-owner lease arrival,
  hero publish (`setHeroTargets` union change), and `finishPoll` (chaining heroes that
  arrived mid-poll). Owner presence is required everywhere (`liveOwners` non-empty): cached
  hero presence alone starts nothing while suspended/backgrounded (#11 advisory), and
  last-owner loss fences in-flight hero callbacks through the existing epoch.
- **Deadlines.** A hero poll's start re-anchors `lastCoveringAttemptStartedAt` like any poll
  start, so subsequent polls keep ≥30 s start spacing — due-at-trigger overrides only the
  *current* wait, never bursts, and skipped ticks are not caught up (one poll per trigger).
- **Truthful stamps.** `lastFullFetch`/`refreshProblem`/`isRefreshing` are still written
  only by the discovery path; hero acceptance publishes in memory immediately and persists
  at poll completion under the still-current (old) `lastFullFetch` until discovery lands.
  Diagnostics keep the #01/#05 generation semantics: a hero poll launched during discovery
  takes the newest diagnostics generation, so discovery rows are fenced out of the log and
  the last report is the poll's — the same overlap behavior #05 pinned.
- **Rollback.** `heroPrioritizationEnabled` (init seam, default `true`, no setting/UI):
  disabled, the coordinator is inert and every trigger is the pre-#12 path exactly
  (hero cache still publishes, selection only). Pinned below.

## Same-URL sharing (point 5) — client-level, proven

`ESPNScheduleClient` gained an in-flight transport coalescer
(`InFlightRequestCoalescer`, actor-nested): concurrent loads of the identical URL share
exactly one HTTP attempt; each consumer still decodes the shared body with its own query
and records its own attempt diagnostics in its own report. The shared task is unstructured
on purpose — cancelling one consumer cannot cancel the other's request; the cancelled
consumer discards via its existing `Task.isCancelled` checks in `load`. Sharing covers one
concurrent attempt: a consumer retrying after a transient failure makes a fresh attempt
once the shared one finishes and is removed by token, so sequential loads are never
coalesced and non-overlapping paths are byte-identical (all pre-existing client suites
pass unchanged). The overlap is reachable in production routings: the per-day tennis
`pollQuery` *is* the tennis discovery query, and college-football site dates can coincide.

## Timing / order evidence (same feed, held vs unheld)

Seed feed throughout: cached Bradford 39′ 0–2 (hero), discovery copy 66′, site copy 68′/69′
unless stated. "Starts" are gated-loader recorded URLs.

| Run | Discovery | Hero/site starts | Feed before release | Revisions | Snapshots |
|---|---|---|---|---|---|
| Cached launch, discovery held 31 s (manual clock) | `sport=soccer&dates=` ×1, held | site ×1, after discovery start | Bradford 68′ 0–3 at rev 2; second game still 39′; `isRefreshing == true`; `lastFullFetch` == seeded stamp | 1 seed → 2 hero → 3 discovery (second game 41′ applies; accepted 68′ protected) | 1 write at hero completion (old stamp, 68′ inside), 1 at discovery completion |
| Manual refresh, discovery held; 2nd pull mid-flight | +1 | +1 | 69′ published beside held discovery; 2nd pull adds **zero** starts | 2 after both complete (discovery merge protected, no-op) | saved == games |
| Foreground 299 s | +0 | +1, no clock advance | 70′ published poll-only | 2 | stamp unchanged (seam) |
| Foreground 300 s, discovery held | +1 | +1 | 68′ visible while `isRefreshing`; stamp still seam value | 2 | — |
| Unheld cached launch (race free) | ×1 | ×1 | converges to 68′ either order | 2 or 3 | saved == games |
| Tennis hero + discovery, soccer discovery held | tennis per-day ×2 shared | same ×2 (joined, not duplicated: count stays baseline+2) | tennis v2 at rev 2 while soccer held; then 66′ soccer lands rev 3, tennis retained | 1 → 2 → 3 | — |
| Disabled rollback, launch held | ×1, held | 0 until release | still 39′ before release; 66′ atomic after; deadline poll (+30 s clock) then services 68′ | baseline | — |

Diagnostics row pinned in the held-launch run: before release, exactly one soccer
site-scoreboard `queryFinished` summary (matched 1, `eng.1`); discovery generations are
fenced by the hero poll's newer diagnostics generation, per #05 overlap semantics.

## Tests

- Package (`ESPNScheduleClientTests`, +2): concurrent same-URL fetches share one HTTP
  request (loader attempts == 1, both decode); cancelling one shared consumer discards
  only its result (survivor unaffected, count stays 1).
- Hosted (`SpotterTests/ScheduleReconciliationTests`, +17 `[#12]`, +4 correction below = 21): cached launch
  hero-before-held-discovery with exact starts/order/diagnostics rows, 31 s held window,
  per-stage snapshot identity + fetchedAt honesty; empty cache zero fan-out; manual refresh
  + second-pull coalescing; foreground 299 s vs 300 s; no/removed heroes zero targeted
  starts (deadline poll still fires at +30 s); last-owner cancellation discarded (no
  publish/miss/revision/snapshot churn, no restarts after +60 s); stale-after-final both
  orders through the coordinator; late hero arrival mid-refresh; chain at poll end for a
  hero arriving mid-hero-poll; unchanged (stale-from-server) hero response covers with zero
  churn and no snapshot write; unverified-slug + MMA heroes on poll queries, never site;
  unheld convergence; disabled rollback at launch and at 299 s foreground; tennis
  same-URL sharing through the real store. Harness: `Baseline.makeStore` forwards the
  rollback switch; `TwoGateLoader` gained a tennis gate; site-count pins use
  `Baseline.soccerKickoff()` (UTC-safe single planned request).

## Verification (observed)

RED:
- Package: both sharing tests failed pre-change — loader attempts == 2 (no sharing).
- Hosted: build failed (exit 65) — `heroPrioritizationEnabled` / `setLastFullFetchForTesting`
  did not exist.

GREEN:
- Focused package sharing suites: 2 tests passed; neighboring client suites
  (85 tests, 6 suites) passed unchanged.
- Full package `swift test --package-path SpotterKit`: exit 0 — 1,456 tests across 11 runs, 0 failures.
- Hosted iOS (agent iPhone `0F9489BB-…`, per-suite `-only-testing`): ScheduleReconciliation
  47 passed (43 + 4 correction tests); ScheduleBaseline 14 passed (2 known issues = D1 pins, unchanged);
  GamesPollDemand 21; ScheduleStore 8; ScheduleLease 16; ScheduleDiagnostics 18;
  ScheduleDiagnosticLog 3; ScheduleDiagnosticsPresentation 8; ScreenLiveLease 3;
  GamesLeaseScope 3 — all `TEST SUCCEEDED`.
- Hosted tvOS (agent TV `8D12AB7B-…`): TVGamesTimelineLeaseTests 15 passed, exit 0.
  No TV/view files touched; full `test-tv.sh` not run (store-shared sanity per gate plan).
- `git diff --check` clean (see handoff); scoped `aft_inspect` in handoff.
- PRESERVE differential: base archive (`git archive HEAD`, scratch) vs new code on the
  shared-code suites (ScheduleLease/ScheduleStore) — counts in handoff.

## Acceptance mapping (#12)

- [x] Cached launch hero-before-held-discovery with exact starts/order/diagnostics;
      snapshot renders first (rev 1) before any network completion.
- [x] Empty cache / no heroes / removed heroes: zero targeted starts; discovery only.
- [x] 299 s vs 300 s foreground with hero demand; manual refresh; second pull coalesced.
- [x] 31 s-held full fetch: hero feed-visible before release, exact counts, no burst.
- [x] Same-URL sharing count == 1 per URL (package + hosted tennis); cancellation of one
      consumer discards only its own result (package + hosted epoch discard).
- [x] Stale-after-final in both completion orders via the coordinator; later discovery
      final/correction still applies (row 4 of #05 table exercised through hero path).
- [x] Late target arrival mid-refresh and mid-hero-poll serviced promptly, chained once.
- [x] Snapshot reload shows hero update persisted once per completion stage under the old
      stamp; final snapshot == games.
- [x] Rollback disabled == baseline (atomic launch; no early foreground poll; deadline intact).
- [x] Target stale-from-server: coverage verified, data/revision/snapshot unchanged —
      faster scheduling is not reported as fresher data.
- [x] Held vs unheld same-feed comparison in the table above, kept separate from the
      site-vs-header source comparison (unsupported-route test).
- [x] D1 untouched: full discovery remains atomic; `ScheduleMerge.swift` needed no change
      (hero publish reuses `mergingPollWithCoverage`/`mergingDiscovery` as-is).

## Correction (verifier blocker, post-review)

**Blocker:** `refresh()` and `handleScenePhase(.active)` cleared `heroAttemptedIDs`
unconditionally, including while a poll was in flight; `beginLivePoll` recorded targets
only at start, so `finishPoll` saw the finished poll's hero targets as unattempted and
launched an immediate duplicate targeted poll (violating no-duplicate/30 s spacing).
Variant: a game becoming a hero while an in-flight poll already targeted it was never
recorded attempted, causing an immediate refetch at finish.

**Fix semantics (finish-time authoritative):** `finishPoll` now reconciles the finished
poll's actual targets (`targetsByQuery` ∪ `siteTargetsByQuery`) against the CURRENT
`heroTargetIDs` before the coordinator re-evaluates: completed and superseded polls union
their targets into `heroAttemptedIDs` (supersession counts as serviced — the newer
discovery already covered the heroes); a poll discarded by cancellation subtracts its
targets instead, so renewed demand (owner/foreground return) re-services promptly at the
next seam rather than waiting out the deadline. Resets at refresh/foreground stay
unconditional (intended new-cycle trigger behavior when idle) because finish-time
reconciliation is authoritative regardless of intervening clears. `refreshLive` tracks
the discard reason (`discardedByCancellation`) into `finishPoll` via its defer.

**Regression tests (+4 hosted, gated harness):** slow hero poll + manual refresh during
flight → exactly one hero request until the 30 s deadline (superseded discard, stamp and
revision pinned); slow hero poll + background→foreground during flight → same exact
count; game becoming hero mid-regular-poll → no refetch at finish, deadline poll only;
cancelled hero poll → owner return re-services promptly with no clock advance.

**Re-verification:** ScheduleReconciliationTests 47 passed; ScheduleBaselineTests 14
passed (2 D1 known issues unchanged); ScheduleLeaseTests 16 passed (agent iPhone);
full package `swift test --package-path SpotterKit` exit 0, 1,456 tests, 0 failures
(one intermediate run was killed by the shell wrapper mid-CloudSync-target and showed a
truncated-run artifact; the clean re-run passed — this batch touched only app-target
`ScheduleStore`, which the package does not compile); `git diff --check` clean.

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directory named in the handoff.
