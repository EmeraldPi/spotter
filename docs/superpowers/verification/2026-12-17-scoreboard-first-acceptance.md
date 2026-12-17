# Scoreboard-First Acceptance (#14) — End-to-End Freshness, Network Cost, Rollback

Independent acceptance of #03–#13 on `feat/scoreboard-first` @ `458e945`
(clean tree at start; only this record + its odd mirror are new in the worktree).
Acceptance only: no production/test changes, no new tests, no live ESPN runs.
Screen-level proof is #13's (cited, re-run once below); this record replays #03
at store/feed level across four configurations and runs the AGENTS cold gates.

## Reproducible inputs

- HEAD `458e945` (`test: prove hero and row updates render on iPhone and Apple TV`).
- Config A archive: `git archive b6005a3` (= base `2497bd2` + #03 tests/harness only,
  verified: `git log 2497bd2..b6005a3` is the single test commit) extracted to a
  `mktemp -d` scratch outside the worktree, never committed.
- Toolchain: Xcode 27.3 (27C47), Swift 6.4.4 (swift-driver 1.168.6).
- Platforms: agent iPhone `0F9489BB-B851-4084-BD4B-AD441DFB84C5` only (hosted suites);
  package suites on host. Timezone: host EST (America/New_York); planner tests pin a
  `newYork` calendar in code; hosted kickoffs are derived today-local (simulator TZ
  readout unavailable post-run — simulators auto-shutdown; not claimed beyond this).
- Harness: `GatedScheduleLoader` barriers (held/released queries, loader start/completion
  logs); no sleeps, no preset timings as assertions. Repetitions: timing/order-sensitive
  hosted suites ×3 identical results per config (below).
- Research data (read-only, main checkout `.scratch/live-score-freshness/research/`):
  `analyze.py`, `observations-ncaam{1,2}.jsonl`, `skipped-ncaam{1,2}.jsonl`,
  `sanitized-summary.json`, `02-freshness-report.md`, `replay.py`.

## 1. Four-configuration replay of #03 scenarios

Configurations map to the designed seams (`ScheduleStore.heroPrioritizationEnabled`
default `true`; `siteScoreboardEligibleLeagues` default `LeagueCatalog` 14 keys):

| Config | Definition | Vehicle |
|---|---|---|
| A original | route + scheduling as at `2497bd2`(+#03 tests) | archived `b6005a3` suites |
| B new route only | HEAD, hero prioritization off | `ScheduleReconciliationTests` disabled-hero tests (injected `false`) |
| C hero only | HEAD, heroes poll original header queries | eligible=`[]` injection tests + baseline `soccerHeaderEligibility` |
| D both | HEAD defaults | `ScheduleBaselineTests` + `ScheduleReconciliationTests` + `GamesScreenProofTests` |

Observed (exact counts; every run `TEST SUCCEEDED`, exit 0):

| Config | Package | Hosted iOS (agent iPhone) | Reps |
|---|---|---|---|
| A | `ScheduleBaselineTests` 5 passed, 2 known issues (D2 pins), ×3 | `ScheduleBaselineTests` 14 passed, 6 known issues (D1×2, D2×2, D3×2), ×3 → **#03 recorded baseline reproduced exactly** (93-test broader set in #03 used 9 more schedule suites; the 14 baseline tests are the #03 scenarios) | 3 |
| B | — (store seam is app-target) | `disabledHeroPrioritizationLaunchIsBaselineAtomic`, `disabledForeground299DoesNotPollEarly` passed in all 3 D-runs (47-test recon suite green ×3): launch stays atomic until held discovery releases, no early poll at 299 s, deadline poll intact — A-equivalent scheduling on the new route | 3 (embedded) |
| C | planner removal tests (below) pass | `disablingEligibilityRestoresOriginalHeaderPollPathForNCAAM` passed ×3 (exact original header URL, 0 site URLs); baseline suite runs soccer on header path via `soccerHeaderEligibility`; unverified-slug/MMA heroes poll header queries, never site (in recon suite ×3) | 3 (embedded) |
| D | focused 142 tests / 7 named suites passed (planner, catalog, merge×2, baseline, retry, client incl. coalescer) | Baseline+Reconciliation 61 tests (14+47) passed ×3, 2 known issues = D1 pins only (`manualFullRefreshWaitsForHeldUnrelatedSportBeforePublishingFinal`); note the baseline `seededStore` and #05 `gateStore` inject `soccerHeaderEligibility` (production minus soccer keys) — soccer-on-site at HEAD defaults is covered by the #10/#12 reconciliation tests and `GamesScreenProofTests`; `GamesScreenProofTests` 8/8 ×1 | 3 |

Per-scenario observables (asserted inside the tests above; A = #03 table, D = #12/#13 tables):

- **Trigger → accepted → correct visible state.** A: manual full refresh with held
  unrelated sport publishes nothing until release (D1 known issue); live poll publishes
  per completed query (held NBA peer: soccer FT accepted first, revision asserted
  mid-poll). D: hero poll publishes beside held discovery at launch / foreground 300 s /
  manual pull (store-visible before release; rendered on screen per #13, re-run 8/8);
  foreground 299 s is poll-only with stamp unchanged. Held-peer independence holds in
  both: changing/releasing the held peer never delays the accepted target (barrier-
  asserted before release in `livePollPublishesFinalWhileUnrelatedNBAQueryHeld`,
  #12 cached-launch and #08 mixed-poll tests).
- **Final treatment, earliest accept.** A poll: final accepted at its query completion.
  A full: final accepted only at full completion (D1). D: identical poll behavior plus
  hero-scoped poll accepts final beside held discovery; a later stale discovery copy
  cannot regress it.
- **Stale-rollback count (final → live revivals).** A: 1 in the stale-discovery scenario
  (D2 known issue: fresh FT poll regressed to live 0–2 and re-entered Featured).
  B/C/D: 0 — `staleDiscoveryAfterFreshFinalPollRegressesScore` and package
  `fullMergeShouldRetainFinalOverStaleLiveCopy` are now plain passes (no known issues);
  #12 stale-after-final both-order tests pass.

## 2. Source-lead rerun (offline, retained captures)

`python3 analyze.py` re-run on retained observations — reproduces #02 exactly:

- NCAAM-1: triple 77 → filtered 73 (4 tick-0 excluded). Site earlier than header **73/73**
  (header−site min 1, med 2, max 3 ticks); summary earlier than header 73/73 (med 2);
  site vs summary: site 9 / tied 62 / summary 2.
- NCAAM-2: triple 73 → filtered 70 (3 tick-0 excluded). Site earlier **70/70** (med 2,
  max 7); summary earlier 70/70; site vs summary: site 8 / tied 62 / summary 0.
  Outlier `401920754` (MISS 44–YSU 31): header tick 21 vs site/summary tick 14 (7-tick lag).
- Combined: site earlier 143/143, reversals (header earlier) **0**, missing selected IDs
  **0** per tick, site vs summary **17 earlier / 124 tied / 2 later**. Skipped (seen by
  <3 feeds): file rows 139 (NCAAM-1, = generation total) and 200 of 545 (NCAAM-2 sample).
  Errors: 0 undecodable, 0×429 at capture. Sampling resolution 30 s cadence (±30 s).
  This is **source lead** (which ESPN feed serves a score first), median 2 ticks (~60 s);
  it is not app latency and not network time (per-request medians from #02: header
  ~427 ms, site ~296 ms, summary ~270 ms — payload fetch times, separate quantity).
- Low-scoring clock milestones: **cannot be re-run to the ticket's same-milestone/
  same-period, breaks-excluded standard** — per-tick soccer bodies were not retained
  (only the sanitized aggregate `soccer2_colcopa` (no extra-time/penalty breakdown
  retained; live shootout timing remains unobserved per #02/#10): clocks_triple 30, discovery→summary
  med 2 ticks, league→summary med 1.5). Cited with provenance from #02 report §1/§5:
  site/summary ~1′ game-clock ahead of discovery/league live (ticks 6–9, match
  `401940752`), FT site/summary 2 ticks earlier on one finish (plus two earlier Copa
  finishes noted, no retained milestone dataset). Baseball inning/half progress: **no
  captures exist** — no source-lead measurement for MLB at all (see holds).

## 3. Network cost per configuration (decoded bytes at loader seam; wire only if measured — never measured here)

Discovery is retained in every config (full = 13 URLs / 11 queries; pinned by
`LeagueCatalogTests` `defaultQueries.count == 11` + retry-suite 13-primary-URL pin).

| Work | A original | B route only | C hero only | D both |
|---|---|---|---|---|
| Full refresh | 13 URLs / 11 queries | same 13 | same 13 | same 13 |
| Added hero work at launch/manual | 0 (atomic; polls only) | 0 | hero targets on original header poll query (1 URL per league query, shared coalesced) | +1 site request per hero (league, slate date), concurrent with discovery; same-URL coalesced to 1 attempt |
| Steady 30 s poll, covered | 1 URL per targeted league query | 1 site req per (league, date); ≤2 dates near slate boundary | 1 header URL per league query (unchanged) | = B |
| Steady poll, site miss (bounded fallback) | n/a (no site leg) | +1 original poll query (CFB: 2 per-day = 3 total) | n/a | = B |
| 429 / offline / cancelled | 1, no fallback | 1, no fallback | 1 | 1 |

- 1 hero vs multiple: planner dedups per (league, slate date) — 2 same-league games =
  1 request (asserted, exact URL); distinct leagues = 1 each (route-table tests, 10
  slugs + eng.1). Multiple heroes in one league add **zero** requests.
- Decoded body bytes (harness fixtures, not wire): baseline-live 1,476 B / baseline-final
  1,477 B; #08 steady-poll line printed by the suite: site **828 B / 1 request** vs
  header-equivalent **964 B / 1 request** (same 2 games; request counts equal — no
  count saving claimed). Research full-slate decoded medians (#02, NCAAM-2, labeled
  decoded-not-wire): header range 1,779,345 B vs site single-date 701,459 B vs summary
  282,019 B each. **No universal bandwidth-saving claim**: site bodies are smaller only
  where the single-date slate is smaller than the 4-day header range.
- Retries: `ESPNRetryTests` pass — one retry after 2 s for 5xx/timeouts (−1001) only;
  never 429, offline, TLS, decode, or cancellation.
- Confirmations: **no routine summaries** — no summary URL is constructed anywhere in
  production poll paths (grep of `SpotterKit/Sources` + `Spotter/`); **no background
  calls** — owner-gated (`heroPollDiscardedAfterLastOwnerLeaves`,
  `lastLeaseLossDuringOverlappedPollDiscardsIt` pass); **no duplicate URLs** —
  in-flight coalescer (`concurrentSameURLFetchesShareOneHTTPRequest` + cancel-one-
  consumer test pass; loader attempts == 1); **no overlapping polls** —
  `manualRefreshStartsHeroBesideDiscoveryAndCoalescesSecondPull` and the #12
  finish-time reconciliation tests pass (exactly one hero request per cycle; ≥30 s
  start spacing retained).

## 4. Rollback exercise

- Single-league removal (eligibility key): package `ScheduleRequestPlanningTests`
  pass — `removingOneRolloutKeyRevertsOnlyThatLeague` (loops all 10 #09 slugs: removed
  league falls back to its exact original `pollQuery`, peer league stays on site),
  `removingEng1FromEligibilityRevertsOnlyEng1` (also pins `esp.copa_del_rey` removal
  with eng.1 peer staying site), `removingMensCollegeBasketballFromEligibilityRestoresHeaderFallback`.
  Store-level: `disablingEligibilityRestoresOriginalHeaderPollPathForNCAAM` (exact
  original URL). Unaffected sports unchanged under each rollback: the peer-stays-site
  planner assertions above (removing one key leaves its peer on site with its exact
  URL). (Correction: an earlier draft cited the #08 mixed poll as NBA-on-header +
  NCAAM-on-site evidence; #09 rewrote that test — at HEAD NBA is site-eligible and
  the test asserts no `league=nba` header URL. No HEAD store test runs a mixed
  site+header poll; the rollback conclusion rests on the planner peer assertions
  and the NCAAM store test.)
- Hero scheduling off: `disabledHeroPrioritizationLaunchIsBaselineAtomic` +
  `disabledForeground299DoesNotPollEarly` pass (×3 embedded): disabled == pre-#12
  behavior (atomic launch, no early foreground poll); route eligibility untouched.
- Not individually pinned: per-key removal tests for `eng.league_cup` and `col.copa`
  (mechanism identical — same `subtracting([key])` planner path + 14-key eligible-set
  pin in `LeagueCatalogTests` — but no dedicated per-key test). Recorded as a gap.

## 5. Correctness sweep (existing suites only; no new tests written)

- Offline retention: `hasLoadedAfterCacheReadBeforeNetworkRefreshFinishes`
  (ScheduleStoreTests, in cold hosted 851), cached-launch baseline test (snapshot
  shown before any network completion), #12 snapshot-identity tests
  (saved == games; hero update persisted once per stage under the old stamp).
  Full-refresh omission no longer drops the stored game (`fullRefreshOmissionOfBradfordIsBaselineDeviation`
  plain pass — D3 fixed in #05).
- Channel-match preservation after targeted updates: `ScheduleMergeTeamIDTests`
  asserts `broadcasts == cached.broadcasts` across targeted merges (sparse site
  payloads never overwrite discovery broadcasts); suite passes in focused (142) and
  cold package (1,456) runs. Matching consumers `MatchEngineTests`/`BroadcastMatcherTests`
  pass in the cold package run.
- No team swaps: team-ID merge suite (`ScheduleMergeTeamIDTests`, reversed-side
  scoreboard payloads merged by team ID) passes.
- No final reversion: stale-after-final plain passes at package and hosted seams
  (counts in §1); final→live revival count 0 in B/C/D.

## 6. Cold final gates (fresh `mktemp -d` derived-data per gate, cleaned after log capture)

Toolchain: Xcode 27.3 (27C47) / Swift 6.4.4 (above). Every build/script heavy-gated
(`heavy.cjs wait` → `claim`) and sequential.

| Gate | Exit | Executed counts |
|---|---|---|
| `scripts/test.sh` | **148** | package 1,456 passed (95+28+14+49+49+11+323+84+158+216+429 across 11 target runs), 0 failed; hosted unit **851 passed** / 97 suites, 2 known issues (D1 pins), 0 failed/skipped; `ios-ui: passed=6 failed=0 skipped=0`. Exit 148 is the mirror leg only: `Invalid device: E4622C39-…` (owner iPhone simulator not present on this machine) — by counts, every test leg is green |
| `scripts/test-tv.sh` | 0 | `tv-unit: passed=116 failed=0 skipped=0` (95 functions / 116 executions); `tv-ui: passed=85 failed=0 skipped=0`; `tv-spike`, `tv-loopback`, `tv-assistive`: NOT RUN (gated by design, expected) |
| `scripts/release-check.sh "$(mktemp -d)"` | 0 | **17/17 PASS** (9 iOS + 6 tv-* + 2 entitlements), incl. `demo-strings`, `demo-strings-list`, `no-debug-parsers` — no DEBUG/demo leakage in Release products |
| `scripts/rules-check.sh` | 0 | 22 PASS + 1 INFO (force-unwraps count, pre-existing) |

Replay runs (warm derived data, scratch): A package 5×3 + hosted 14×3; HEAD package
focused 142; HEAD hosted 61×3 + screenproof 8 (agent iPhone). All logs captured in the
single scratch dir (cleaned after this record; see handoff).

## Go / hold by league group × refresh path

Mechanics (route, scheduling, merge, fallbacks, costs) are league-generic shared code
proven through representatives (soccer eng.1 screened; NCAAM/NCAAF-shape groups=50;
NBA header peer; tennis per-day shared URL; MMA/unverified header). **GO** below means
mechanics proven; source-lead proof is marked separately where it is league-specific.

| League group | Cold launch | Foreground <300 s | Foreground ≥300 s | Manual pull | Steady 30 s poll | Source-lead proof |
|---|---|---|---|---|---|---|
| NCAAM | GO | GO | GO | GO | GO | **GO** — 143/143, med 2 ticks (rerun above) |
| Other basketball (NBA/WNBA/NCAAW), football (NFL/CFB), hockey (NHL/NCAA), baseball (MLB) | GO | GO | GO | GO | GO | **HOLD** — no per-league source-lead measurement retained (#02: one window, 0 finishes each for hockey/NBA/NCAAF; baseball never sampled). Route ships on planner-generic + fixture provenance |
| Soccer four (eng.1, eng.league_cup, esp.copa_del_rey, col.copa) | GO (eng.1 screened) | GO | GO | GO | GO | **Partial** — preliminary only (site ~1′ ahead live, FT 2 ticks earlier, n=1 retained narrative + aggregate clocks_triple 30); same-milestone breaks-excluded rerun impossible from retained data → **HOLD** for the milestone claim |
| Tennis / MMA (excluded) | GO (header path unchanged) | GO | GO | GO | GO | n/a — hard-excluded from site routing by design (Wimbledon 188-2026, UFC 600061401 negative controls pass) |

Rollback holds/gaps (exact blocked scope):

1. Per-key removal test missing for `eng.league_cup`, `col.copa` — blocked scope:
   dedicated rollback *proof* for those two keys only (generic mechanism + set pin
   exist). Owner action: extend `rolloutLeagues` loop in a later test ticket.
2. Source-lead holds above (baseball wholly; soccer milestone claim; non-NCAAM
   basketball/football/hockey) — blocked scope: freshness-lead *claims* for those
   leagues, not the route mechanics. Owner action: owner-authorized live sampling
   windows (none run here, per instructions).
3. iPad screen rendering: no agent iPad simulator exists; owner iPad untouched —
   HOLD (from #13). Owner action: install + visual check at iPad width.
4. Apple TV same-process Home → reopen focus return: XCUI cannot express it
   (`launch()` terminates) — HOLD (from #13). Owner action: manual check on Apple TV.
5. D1 residual by design: full discovery itself stays atomic (non-hero games on a
   manual/≥300 s refresh wait for the slowest query); heroes are serviced before it.
   Recorded, not a regression — 2 known-issue pins remain intentional.
6. Mirror leg: owner iPhone simulator absent on this machine (exit 148) — in-place
   install to the owner simulator not performed; test-leg counts are the evidence.
