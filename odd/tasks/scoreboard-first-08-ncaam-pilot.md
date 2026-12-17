# Live Score Freshness #08 — NCAAM Scoreboard Polling Pilot (After)

Ticket: `.scratch/live-score-freshness/issues/08-pilot-scoreboard-polling-for-ncaam-without-changing-cadence.md`
(main checkout only). Worktree `feat/scoreboard-first` at `e86791f` before this change.
Baseline: #03; merge #04; reconciliation #05; planner #06; targeted fetch #07; hero targets #11.

## Outcome

Men's college basketball (`basketball/mens-college-basketball`) joins college football as the
second site-scoreboard-eligible league. Discovery is unchanged. No other league is enabled:
women's college basketball and the NBA stay on their original header poll queries.

This is source-side freshness, not an app speedup: #02 found the site scoreboard first on
143/143 matched post-start scores across two windows (median 2 ticks earlier). The client-visible
claims below are measured honestly — request counts for a same-league poll are equal before/after.

## Change

- **`LeagueCatalog.siteScoreboardEligibleLeagues`** gains
  `ScoreboardLeagueKey(sport: .basketball, slug: "mens-college-basketball")`. That single set is
  the one local rollback switch (see below); nothing else in the catalog changes — in particular
  `defaultQueries` (discovery) still polls NCAAM through the header range query with `groups=50`,
  pinned by the unchanged discovery URL snapshot.
- **Planner already did the rest (#06):** NCAAM targets plan onto their Eastern slate date with
  `&groups=50&limit=500` on the single-date site URL; the per-target fallback remains the original
  header poll query. **Store already executed it (#07):** `beginLivePoll` feeds the existing
  leased targets (`pollTargetGames`, including delayed recovery demand — verified, no new target
  source) into the planner, and `refreshLive` runs `fetchTargeted` whenever the plan has site
  requests, with unplanned targets (e.g. NBA) on their original queries in the same poll.
- **Rollback seam:** `ScheduleStore` now takes
  `siteScoreboardEligibleLeagues: Set<ScoreboardLeagueKey>` (default: the catalog set) on both
  initializers and hands it to the planner. Production never overrides it; tests inject `[]` to
  exercise the disable path through the real store. This is an internal test seam only — no
  settings UI, no persisted flag, no remote switch.
- Scheduler, cadence, merge (#04), reconciliation (#05), coverage/miss accounting and diagnostics
  fences are untouched. One snapshot save at most per completed poll and no revision churn on
  identical results remain the existing store behavior (asserted by the suites below).

### Rollback

Remove the men's-college-basketball key from `LeagueCatalog.siteScoreboardEligibleLeagues`
(one line). The planner then emits no NCAAM site requests, `beginLivePoll` falls back to the
original poll path (`usedTargeted == false`), and polls run the exact header range+`groups=50`
query as before — independent of hero scheduling. Exercised two ways: planner-level
(`removingMensCollegeBasketballFromEligibilityRestoresHeaderFallback`, package) and store-level
(`disablingEligibilityRestoresOriginalHeaderPollPathForNCAAM`, hosted, asserting the exact
original poll URL and no `/sports/…` request).

## Before / after (steady poll, 2 NCAAM games; discovery excluded)

Measured through the real store + client over the #03 gated loader (synthetic 2-game payloads;
request counts are loader-observed, bytes are decoded-body counts at the loader seam):

| Path | Requests per steady poll | Decoded bytes (harness fixture) | Time to correct state (harness) |
|---|---|---|---|
| Before: header range + `groups=50` poll query | 1 | 964 B (header-shaped equivalent of the same 2 games) | Update visible when that query completes; per-query incremental publication already existed |
| After: site single-date + `groups=50` | 1 | 828 B (payload actually served; `responseBytes` delta asserted equal) | Clock-only update published while the held NBA peer was still in flight (asserted mid-poll) |

Honest reading:

- **Request counts are equal (1 vs 1)** for a same-league two-game poll. No network-count
  reduction is claimed for the pilot configuration; the win is which copy ESPN serves first.
- The 828 B vs 964 B harness delta only reflects synthetic envelope shapes for the same two
  events. Full-slate decoded sizes were measured by #02 research (gzip-decompressed bodies,
  median per poll: header range ≈1.78 MB vs site single-date ≈0.70 MB) — research numbers,
  not harness numbers.
- **No client wall-clock speedup is asserted.** Both paths publish per completed query; the
  harness proves the site result lands before a held peer releases. Freshness improvement is
  source-side per #02 (site first on 143/143 matched scores, median 2 ticks / ~60 s earlier).
- Miss polls cost 2 requests (1 site + 1 bounded original-poll fallback, #07 policy) until a
  valid response recovers coverage; covered steady polls cost 1.

## Tests

- Package (`ScheduleRequestPlanningTests`, `LeagueCatalogTests`): default eligibility is exactly
  {college-football, mens-college-basketball}; two default-eligible NCAAM games share one request
  with the exact URL `…/basketball/mens-college-basketball/scoreboard?dates=20261117&groups=50&limit=500`;
  fallback stays the original header query; women's college basketball stays header-only under
  default eligibility; removing the key restores the header fallback (rollback); discovery URL
  snapshot unchanged (13 requests, NCAAM header `groups=50` range intact).
- Hosted (`SpotterTests/ScheduleReconciliationTests`, real store + gated loader, deterministic
  Eastern-boundary derivation like #07's `cfbKickoff`): two NCAAM games share one site query
  with exact `groups=50` URL while an NBA peer is held — clock-only changes publish before the
  peer releases, NBA then applies through its original header query in the same poll (mixed
  planned+unplanned poll, #07 advisory R3-MIXED-POLL), no fallback request when covered;
  tipoff (scheduled → live) and final arrive through the site scoreboard; three completed
  miss polls (empty site + empty bounded fallback = 2 requests each) flip the game to Update
  delayed (`staleLiveGameIDs`) with zero revision churn, then a valid response resets misses
  and clears the treatment; a cancelled poll discards its held site response (no publication,
  no miss, no reset — a seeded miss survives); eligibility-disabled store reproduces the exact
  original header poll path. Kickoff/tipoff derivations are pinned at every 30 min probe across
  a normal Eastern day and both DST transition days (single planned request, inside the 5h
  basketball ceiling and the −6h…+15min poll window).

## Verification (observed)

RED (before production change):

- Package focused (`ScheduleRequestPlanningTests|LeagueCatalogTests`): 3 failures — both
  eligibility-set pins and `mensCollegeBasketballIsDefaultEligibleWithGroups50`
  (`plan.requests.count == 0` under the old CFB-only default).
- Hosted (`ScheduleReconciliationTests`): build failed — `Extra argument
  'siteScoreboardEligibleLeagues' in call` (the store seam did not exist), exit non-zero.

GREEN:

- Focused package: 29 tests in 2 suites passed, exit 0.
- Full package `swift test --package-path SpotterKit`: exit 0, 11 target runs, 1,427 tests
  passed, 0 failures (includes the unchanged discovery snapshot and soccer/CFB preservation pins).
- Hosted iOS (agent iPhone `0F9489BB-…`, heavy-gated): `ScheduleReconciliationTests` 21 tests
  passed (** TEST SUCCEEDED **), byte line printed by the shared-query test:
  `site 828 bytes/1 request; header-equivalent 964 bytes/1 request`.
- Hosted iOS affected suites (ScheduleStore, ScheduleLease, ScheduleDiagnostics×3,
  ScheduleBaseline, GamesPollDemand, ScreenLiveLease): 91 tests in 8 suites passed, 2 known
  issues (pre-existing D1), exit 0.
- Hosted tvOS (agent TV `8D12AB7B-…`): `TVGamesTimelineLeaseTests` 15 tests passed, exit 0.
  No TV files touched; the shared store compiles into the TV target with the defaulted seam.
- `git diff --check` clean; scoped `aft_inspect` in the handoff.

## Acceptance mapping (#08)

- [x] Only `basketball/mens-college-basketball` enabled; discovery unchanged; women's/NBA/other
      leagues unchanged (planner pins + mixed-poll NBA header assertion).
- [x] Targets from existing leased `pollTargetGames` path (verified, no new source); #04 merge
      and #05 protections via the existing `fetchTargeted` execution; scheduler/cadence untouched,
      no new timer, no unleased/background polling.
- [x] Two games share one site query while a different sport is held; incremental publication
      before held release; clock-only change, tipoff, final, first-3-misses → Update delayed,
      recovery reset, cancellation discard (no miss/no reset) — all through the real store with
      exact URLs/counts asserted; no stale overwrite; one save per poll / no-churn semantics
      unchanged (revision assertions).
- [x] Disable path exercised at planner and store seams; rollback documented above.
- [x] Before/after table recorded (requests, decoded bytes, time-to-correct; discovery excluded)
      with the equal-count caveat stated plainly.
- [x] RED → GREEN; package + affected hosted iOS/tvOS suites run; no other league rollout.

## Gaps / follow-ups

- No live-probe validation in this ticket (no live network in tests): the #02 two-window
  evidence (143/143, full-slate coverage at `limit=500` with `groups=50`, Eastern-slate filing)
  is the activation basis, as scoped.
- Adjacent-date plans (starts within 2h of an Eastern midnight) issue up to 2 site requests per
  target — bounded #06 behavior, unchanged here.
- Women's college basketball, NBA/WNBA and soccer remain candidates for later tickets (#09/#10)
  after their own per-league validation; this pilot enables none of them.
- Personalized-targeted phase (phase P) is NCAAM-irrelevant (slug-scoped query) and was already
  pinned in #07/#09-era suites; no new test added here.

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directory named in the handoff.
