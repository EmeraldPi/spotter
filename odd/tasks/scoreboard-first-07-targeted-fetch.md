# Live Score Freshness #07 — Targeted Fetch With Bounded Fallback (After)

Ticket: `.scratch/live-score-freshness/issues/07-fetch-targeted-scores-with-bounded-fallback-for-uncovered-ga.md`
(main checkout only). Worktree `feat/scoreboard-first` at `498af1e` before this change.
Baseline: #03; merge #04 (`scoreboard-first-04-merge.md`); reconciliation #05; planner #06.

## Outcome

`ESPNScheduleClient.fetchTargeted(plan:cachedGames:...)` executes a #06
`ScheduleRequestPlanner` plan for live polls, and `ScheduleStore` uses it only when the plan
yields site requests. When the planner yields none — every non-college-football poll today —
the original poll path runs byte-for-byte as before. Default eligibility is unchanged:
college football only. No allowlist expansion, no settings/flags, no retry-policy change.

## How execution works

| Phase | What runs | Publishes |
|---|---|---|
| S — site | One request per unique planner key (explicit planner URL; adjacent dates already bounded by the planner, ≤2 per target, deduped) | Each completed request via `onQueryResult` immediately; never waits for slow peers |
| U — unplanned | Original poll queries for targets the planner did not place, concurrent with S | Per completed query, as before |
| F — fallback | At most one original poll query per shared fallback key, for still-uncovered *eligible* planned targets only | After S/U; IDs already delivered by S/U are excluded |
| P — personalized | Existing personalized fallback for failed slug-less header queries from U/F, once per sport, separately | After F; never recursive |

- **Validation is acceptance, not presence.** A decoded game for a targeted ID is delivered
  (callback and final batch) only when `ScheduleMerge.mergingLiveUpdate(cached:incoming:)`
  accepts it against the cached copy — event, league, both participant identities and usable
  status — or, with no cached copy, when it matches the expected sport/slug with a non-unknown
  status and distinct teams. Unchanged valid data validates (and merges to a no-op downstream).
  Non-target slate games pass through, preserving poll append behaviour; partial site data
  never becomes a full replacement, and the store's existing incremental publish + #04/#05
  acceptance decides what lands. Both feeds failing keeps cached data; the store's
  `evaluatePollCoverage` gives each targeted ID exactly one outcome (covered or one miss).
- **Precedence.** Final batch merge order is S-U-F-P, first deliverable occurrence wins, and
  F/P callbacks exclude already-delivered IDs — a fallback can never overwrite an
  already-covered ID in a callback or the final batch, even with an older score.
- **Fallback eligibility (per target, from its covering site legs).** Eligible when any leg
  decoded (absent/invalid data), failed to decode, timed out, or returned a non-429 HTTP
  failure. Never eligible on 429, offline/network, or cancellation — and never started once
  the task is cancelled. Retry policy is the existing one (one retry after 2 s, 5xx/timeouts
  only), applied per URL by the shared loader; no recursive fallback.
- **Diagnostics stay truthful and redacted.** Every phase row appears in
  `ScheduleFetchReport` in S-U-F-P order. The client enriches each row with per-leg
  matched/missing/failed target counts (site rows vs their request's event IDs, fallback rows
  vs the still-uncovered subset they were run for); the store preserves those counts in
  targeted mode and only adds publication time. Labels are the existing canonical redacted
  forms (no raw URLs beyond them, no bodies, no IPTV data, nothing persisted).
- **Calendar.** The store passes its existing `.current` calendar convention into the planner
  and the fetch; all URL building stays in `ESPNClient` (`ScheduleRequestPlanner` /
  `ScheduleRequestBuilder`). Nothing is built in the store or views.

## Request budget (observed attempts, scripted/gated loaders)

Attempts count loader calls; a URL under the existing retry policy makes 1 attempt, or 2 for
5xx/timeout. Upper bound per refresh:
`2 × (site URLs + unplanned poll URLs + fallback URLs + personalized URLs)`, where site URLs
= `plan.requests.count`, fallback URLs = builder fan-out per unique fallback query
(`.range` 1, `.perDay` 2), personalized ≤ 1 per failed slug-less sport.

| Scenario | Site | Unplanned poll | Fallback | Personalized | Total |
|---|---|---|---|---|---|
| Two games, one site response | 1 | 0 | 0 | 0 | 1 |
| Partial site + fallback (older score for covered game) | 1 | 0 | 1 | 0 | 2 |
| Absent IDs in empty HTTP 200 | 1 | 0 | 1 | 0 | 2 |
| Wrong opponent / wrong league / unknown state / malformed | 1 | 0 | 1 | 0 | 2 |
| Timeout or 5xx (existing retry, then fallback) | 2 | 0 | 1 | 0 | 3 |
| 429 / offline — no fallback storm | 1 | 0 | 0 | 0 | 1 |
| Pre-cancelled | 0 | 0 | 0 | 0 | 0 |
| Unchanged valid data | 1 | 0 | 0 | 0 | 1 |
| Both feeds fail (site invalid, fallback 503×2 attempts) | 1 | 0 | 2 | 0 | 3 |
| Adjacent-date plan, covered by second date | 2 | 0 | 0 | 0 | 2 |
| No site requests (direct client call, original poll query) | 0 | 1 | — | 0 | 1 |
| Hosted CFB recovery (wrong opponent → fallback) | 1 | 0 | 2 (per-day legs) | 0 | 3 |

Exact request order is asserted where phases serialize the order (site URL first, fallback
second); concurrent same-phase requests are asserted by URL set and per-rule counts.

## Carried #05 decisions

- **Empty-teamID rule (chosen: carry/merge on matching key sets).** Identity is the competitor
  key set. When both sides' sets match exactly with distinct keys, an empty teamID still
  identifies its slot by elimination, so `mergingLiveUpdate` maps scores by key and
  `carryingAcceptedPlay` carries accepted play onto discovery metadata. This supersedes #04's
  non-empty clause for the both-sides-matching case only: a one-sided empty teamID changes the
  key set and stays uncovered (existing pins unchanged). Consistency is deliberate — targeted
  validation, poll merge and discovery carry all use the same identity rule. Production
  decoders never emit empty teamIDs (`makeCompetitor` requires a non-empty id), so the delta
  covers synthetic/legacy copies only. Pinned in `ScheduleMergeTeamIDTests`.
- **Retention boundaries.** Covered scheduled games are retained through successful broad
  omission inside −6 h…+15 min with both boundaries inclusive, dropped one second outside
  either, and `.unknown`-state covered games are never retained — pinned at the pure
  `mergingDiscovery` seam.
- **Score forms.** `"-"`, `"."`, `"+3"`, `"1.2.3"`, `"3a"` are rejected (cached score kept,
  clock adopts); `"17"` and `"21.5"` are adopted — table-pinned through `mergingPoll`.

## Tests

- Package (`ESPNScheduleClientTargetedTests`, new): two games one response; partial +
  fallback-older-score precedence (callback and final batch); absent-in-200; wrong opponent,
  wrong league, unknown state; malformed; timeout; 5xx (500/503); 429; offline; pre-cancelled;
  unchanged-valid covered with no fallback and no churn; both-feeds-fail keeps cached;
  adjacent-date bound (2 requests, no fallback); fast site request publishes while its
  adjacent-date peer is held; no-site-requests uses the original poll query. Each asserts
  exact request URLs/counts, intermediate deliveries, final accepted state/coverage, and
  per-row diagnostic counts. No sleeps (manual test clock), no live network.
- Package (`ScheduleMergeTeamIDTests`): retention-boundary table, unknown-covered, score-form
  table, empty-teamID merge + carry pins above.
- Hosted (`SpotterTests/ScheduleReconciliationTests`): through the real store + client +
  merge over the gated loader — a CFB poll whose site response carries the wrong opponent is
  rejected by the merge, then the same refresh runs exactly one bounded fallback (3 requests
  total, planner URL first) and accepts by team ID with zero misses and exactly one revision;
  a covered site poll makes no fallback request (1 request); a soccer poll with no site
  requests preserves the original path (exactly the eng.1 header request, no `/sports/` URL).

## Verification (observed)

RED (before production change):
- Merge pins first: `ScheduleMergeTeamIDTests` — 30 tests, empty-teamID test failed with
  5 issues (merge nil, carry wholesale-live); retention/score pins already passed.
- Targeted tests: build failed — `ESPNScheduleClient` has no member `fetchTargeted` (exit 1).

GREEN:
- Focused package (`ScheduleMergeTeamIDTests|ESPNScheduleClientTargetedTests|ESPNScheduleClientTests|DiscoveryFallbackTests|ESPNRetryTests`):
  86 tests in 5 suites passed, exit 0. The pre-existing planner snapshot, retry-policy and
  discovery-fallback suites pass unchanged — the old fetch path is preserved.
- Full package `swift test --package-path SpotterKit`: exit 0, 1,408 tests (1,387 baseline
  + 18 targeted cases + 3 merge pins).
- Hosted iOS (agent iPhone `0F9489BB-…`, 11 suites incl. ScheduleStore, ScheduleReconciliation,
  ScheduleLease, Diagnostics×3, Baseline, ScreenLiveLease, PlaybackScore×2, GamesPollDemand):
  107 tests passed, 2 known issues (pre-existing D1), exit 0.
- Hosted tvOS (agent TV `8D12AB7B-…`): `TVGamesTimelineLeaseTests` 10 tests passed, exit 0.
- `git diff --check` clean; scoped `aft_inspect` in the handoff.

Correction (verifier blocker, test determinism only — no production change): the two hosted
CFB tests derived kickoff as plain `now−1h`. Between roughly 23:00 and 03:00 Eastern that
instant sits inside the planner's 2h adjacent-date window (college football plans on the
Eastern slate), so the plan held two site requests instead of one and the request-count pins
failed at those wall-clock times. Both tests now derive kickoff from `cfbKickoff()`: now−1h
normally, clamped to 21:30 ET the previous evening / 20:00 ET the same day near an Eastern
midnight — always ≥2h from both Eastern midnights (exactly one planned request) and always
inside football's strict 6h live ceiling. A new pin,
`cfbKickoffStaysSingleRequestAtEasternBoundaries`, proves this at nine fixed Eastern instants
(including both DST transition nights) by asserting the single-request plan directly. No
other test in the file uses a plain `now−1h` kickoff: the soccer tests use
`Baseline.alignedKickoff()` and soccer never plans site requests under default eligibility,
so the adjacent window cannot affect them. Re-verified heavy-gated on the agent iPhone:
`ScheduleReconciliationTests` + `ScheduleStoreTests` — 23 tests in 2 suites passed, exit 0;
`git diff --check` clean.

## Acceptance mapping (#07)

- [x] Planner executed through `ESPNScheduleClient` on existing transport/decoders/
      cancellation/diagnostics; one request per unique key; event/league/participant/status
      validation; unchanged-valid vs absent-in-200 vs empty/undecodable vs transport failures
      distinguished in rows and behaviour. Partial site success publishes immediately
      (held-peer test); partial data never becomes full replacement.
- [x] At most one original poll-query fallback per shared key for still-uncovered eligible
      targets, inside existing retry/timeout rules; adjacent dates bounded by the planner and
      executed as planned; no fallback on 429/cancellation/offline; no recursion, no routine
      summaries, no live calls from tests. Discovery/personalized fallback preserved separately
      (phase P + untouched `fetch`).
- [x] Both feeds fail → cached kept, exactly one coverage outcome per targeted ID (hosted
      recovery asserts zero misses on recovery; both-fail package test pins matched=0 rows and
      cached equality; the store's one-miss accounting is unchanged).
- [x] Fallback never overwrites an already-covered ID in callback or final batch (partial test).
- [x] `ScheduleFetchReport` truthful/redacted; retry policy unaltered; empty games never
      success for a target. Default eligibility unchanged (CFB only); old path preserved when
      the planner yields no site requests.
- [x] Uncovered-merge recovery: rejected site poll (wrong opponent) → exactly one bounded
      fallback in the same refresh, accepted by team ID; no fallback when covered (package +
      hosted).
- [x] Retention-boundary, empty-teamID (decision above) and score-form carried pins.
- [x] RED → GREEN; maximum requests per scenario recorded in the budget table; stopped before
      activation/allowlist expansion.

## Gaps / follow-ups

- Activation is a later ticket: no league joins `siteScoreboardEligibleLeagues` here. NBA and
  peers still need per-league live validation (Eastern-slate filing, full-slate coverage at
  `limit=500`) before enablement.
- For college football the fallback is the original per-day site query (today/tomorrow by the
  fetch clock); a yesterday-slate event whose site request fails may still miss in fallback.
  Bounded (≤2 URLs) and unchanged from the pre-#07 poll shape for those dates.
- Adjacent-date site requests run concurrently; a covering first leg does not cancel its peer
  (bounded by the planner at ≤2 per target).
- Fallback-eligibility classes (eligible vs 429/offline/cancelled) are pinned client policy,
  not live-probed provider behaviour.

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directory named in the handoff.
