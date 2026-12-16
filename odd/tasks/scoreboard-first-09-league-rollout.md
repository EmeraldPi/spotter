# Live Score Freshness #09 — Verified Basketball, Football, Hockey and Baseball Rollout

Ticket: `.scratch/live-score-freshness/issues/09-enable-verified-basketball-football-hockey-and-baseball-leag.md`
(main checkout only). Worktree `feat/scoreboard-first` at `a0fac5c` before this change.
Baseline: #03; merge #04; reconciliation #05; planner #06; targeted fetch #07; NCAAM pilot #08; hero targets #11.

## Outcome

`LeagueCatalog.siteScoreboardEligibleLeagues` gains the verified basketball, football,
hockey and baseball slugs below. That set is the whole production change (catalog-only);
the planner (#06), targeted execution (#07), scheduler, cadence, merge (#04) and
reconciliation (#05) are untouched, and discovery (`defaultQueries`) is unchanged.
Eligibility stays an explicit key set — no sport-wide wildcard. Soccer (#10) is not enabled.

### Enabled slugs (exact)

| Key (sport/slug) | Slug provenance in-repo | Site URL shape |
|---|---|---|
| football/college-football | `LeagueCatalog.defaultQueries` (pre-#09) | `dates=<ET slate>&limit=500` |
| football/nfl | `LeagueCatalog.defaultQueries` | `dates=<ET slate>&limit=500` |
| basketball/nba | `LeagueCatalog.defaultQueries` | `dates=<ET slate>&limit=500` |
| basketball/wnba | `LeagueCatalog.defaultQueries` | `dates=<ET slate>&limit=500` |
| basketball/mens-college-basketball | `LeagueCatalog.defaultQueries` (#08) | `dates=<ET slate>&groups=50&limit=500` |
| basketball/womens-college-basketball | `LeagueCatalog.defaultQueries` | `dates=<ET slate>&groups=50&limit=500` |
| hockey/nhl | recorded fixture league entry (`header-hockey-discovery.json`) | `dates=<ET slate>&limit=500` |
| hockey/mens-college-hockey | recorded fixture league entry (`header-hockey-discovery.json`) | `dates=<ET slate>&limit=500` |
| hockey/womens-college-hockey | recorded fixture league entry (`header-hockey-discovery.json`) | `dates=<ET slate>&limit=500` |
| baseball/mlb | recorded fixture league entry (`personalized-baseball-offseason.json`) | `dates=<ET slate>&limit=500` |

Full URL template: `https://site.api.espn.com/apis/site/v2/sports/{sport}/{slug}/scoreboard?…`.
`groups=50` only for the two NCAA basketball slugs (planner rule, unchanged).

### Excluded / unproven (stay on their original poll paths)

| League | Reason |
|---|---|
| soccer (every slug) | #10 owns soccer; not enabled here. Planner keeps the original header/sport-wide poll query. |
| tennis | Hard-excluded in the planner regardless of injection. Evidence (#09 ticket): Wimbledon event `188-2026` has nested groupings (65 header matches vs zero generic site matches). |
| MMA / UFC | Hard-excluded in the planner regardless of injection. Evidence: UFC `600061401` generic site returns the wrong fighters. |
| hockey/PWHL | No slug exists anywhere in code or fixtures in this repo (only a lowercase prose mention in an old verification doc). Excluded-unproven per the derivation rule: do not invent slugs. |
| baseball/college baseball | No slug exists anywhere in code or fixtures in this repo. Excluded-unproven. |
| baseball/World Baseball Classic | No slug exists anywhere in code or fixtures in this repo. Excluded-unproven. |
| baseball/Dominican winter league | No catalog slug/entry found in this repo; not added (explicit non-inclusion). If discovered with any slug, the planner requires an explicit eligibility key, so it stays on its fallback poll query. |
| unknown/other slugs | No wildcard: fallback to the original `pollQuery` only. |

## Date policy (verified against #06, no behavior change)

The #06 table declares US leagues on the Eastern slate and NHL/MLB by sport default. In code,
`LeagueCatalog.scoreboardDatePolicy` already returned `.eastern` for every hockey/baseball
slug via its default branch, and `.utc` only for soccer/tennis — consistent with the table.
#09 makes the enabled hockey/baseball slugs explicit in the switch (same `.eastern` result),
so enabling a slug never silently inherits a midnight convention. The route table pins this:
a 02:00Z start plans onto the preceding Eastern date (`20261117`) for all ten enabled slugs.

## Request budget per poll shape

Unchanged from #07; eligibility only moves planned targets from the unplanned/fallback
columns into the site column:

| Scenario | Site | Unplanned poll | Fallback | Personalized | Total attempts (pre-retry) |
|---|---|---|---|---|---|
| Covered steady poll, one league/slate | 1 per (league, slate date); ≤2 dates per target near a slate boundary | 0 for planned targets | 0 | 0 | 1 per league/date |
| Site leg fails/decode-rejects (eligible classes) | 1 | 0 | 1 original poll query per shared fallback key (range = 1 URL; college-football per-day = 2) | 0 | 2 (3 for CFB) |
| 429 / offline / cancelled | 1 | 0 | 0 (never eligible) | 0 | 1 |
| Unplanned target (soccer, tennis, MMA, unknown slug) | 0 | original poll query | — | existing slug-less failure fallback only | unchanged |

Retry policy is the existing one (one retry after 2 s for 5xx/timeouts only), applied per
URL by the shared loader; attempts upper bound remains
`2 × (site + unplanned + fallback + personalized URLs)`.

## Rollback

Remove the league's key line from `LeagueCatalog.siteScoreboardEligibleLeagues`. The planner
then emits no site requests for that league and polls run its exact original poll query —
independent per key, independent of hero scheduling. Pinned data-driven in
`removingOneRolloutKeyRevertsOnlyThatLeague` (every enabled key reverted in turn; a peer
league stays on site) and, for the mixed store poll, by the #09 hosted test's URL pins.

## Tests

- Package route table (`ScheduleRequestPlanningTests.everyRolloutLeaguePlansExactSiteURLByDefault`):
  all ten slugs under DEFAULT eligibility — exactly one request, exact URL (NCAA basketball
  `groups=50`, others none), Eastern slate date, fallback == `LeagueCatalog.pollQuery`.
- Package negative controls (`wimbledonAndUFCNeverPlanSiteEvenWhenInjectedEligible`): literal
  `188-2026` tennis and `600061401` UFC targets never plan site even with injected eligibility;
  fallbacks are the tennis per-day and UFC header-range poll queries. Both remain header after rollout.
- Package preservation: discovery URL snapshot (13 requests) unchanged; decoder identity/state
  table per slug (synthetic payloads, shape from `scoreboard-cfb.json`, labeled synthetic in-test):
  league id/slug, team IDs, `in`→live / `pre`→scheduled / `post`→final, postponed-string→unknown.
- Package merge tables (`ScheduleMergeTeamIDTests`): per-sport clock-only changes (NBA/WNBA/
  NCAAW quarters, NFL quarter rollover, NHL period→intermission→OT, MLB inning/outs) adopt
  display fields and keep scores/team IDs/broadcasts/logos; pregame 0–0 suppression per
  sport (scheduled site scores never adopted as started, #04 rule).
- Hosted (`SpotterTests/ScheduleReconciliationTests`): new mixed-league poll — NBA site ok +
  NHL site 503 (retried once) → one bounded fallback → cached NHL kept verbatim with one miss,
  NBA clock-only update published while the NHL peer was held; exactly 4 requests
  (1 NBA site + 2 NHL site attempts + 1 fallback). The #08 NCAAM test's held peer is now the
  NBA site request (NBA is site-eligible; no `league=nba` header request).

## Verification (observed)

- RED (before production change): focused package
  (`ScheduleRequestPlanningTests|LeagueCatalogTests|ScheduleMergeTeamIDTests|ESPNScheduleClientTargetedTests`)
  — 83 tests, 48 issues against the old two-league eligibility set (new merge/decoder cases
  already passed on existing sport-agnostic behavior).
- GREEN focused package: 83 tests in 4 suites passed, exit 0.
- Full package `swift test --package-path SpotterKit`: exit 0, 1,434 tests passed
  (1,427 at #08 + 7 new; includes the unchanged discovery snapshot).
- Hosted iOS (agent iPhone `0F9489BB-…`, heavy gate clear): `ScheduleReconciliationTests`
  22 tests passed (21 prior + 1 new #09 mixed poll), exit 0.
- Hosted iOS affected suites: Diagnostics×3 + GamesPollDemand + ScreenLiveLease — 53 tests
  passed, exit 0. tvOS `TVGamesTimelineLeaseTests` — 15 tests passed, exit 0.
- Hosted fallout (parent-approved surface widening, same-repo test-only adaptations):
  enabling NBA site routing broke `ScheduleBaselineTests` (1 byte-count failure + 2
  sixty-second timeouts), `ScheduleLeaseTests` (2 clock/count pins) and
  `ScheduleStoreTests` (1 hang). Resolved per test intent, no assertion weakening:
  - Baseline harness adapted centrally (#09): `nbaSiteLeague` route + `nbaSitePayload`
    builder in `ScheduleBaselineHarness.swift`; the three NBA poll tests route/hold/wait
    on the site URL and byte pins count site bytes (discovery seeding stays header).
    The NBA seed date uses the harness's `easternSafeKickoff` so poll pins are
    wall-clock independent (one planned request at any time).
  - Store traces (`livePollPublishesCompletedQueryWhileSlowerQueryIsHeld`,
    `tracedUpdateThroughMissStaleAndFinal`, `acceptedUnchangedAndZeroZeroResultsResetMisses`,
    `liveOnlyFilterKeepsPollingDemandWhileOnlyStaleGameRemains`) and the two Lease
    scheduling tests (`twelveSecondFetch…`, `fetchLongerThanInterval…`) inject
    `siteScoreboardEligibleLeagues: []` via the #08 seam: their intent is store/poll-loop
    semantics on the header path, byte-for-byte as before; site routing is pinned by the
    planning/reconciliation suites. Lease URL pins added (header legs only, no `/sports/`).
  - Final affected gate (agent iPhone `0F9489BB-…`):
    `ScheduleBaselineTests + ScheduleLeaseTests + ScheduleStoreTests + ScheduleReconciliationTests`
    — 60 tests in 4 suites passed, 2 pre-existing known issues (D1, untouched), exit 0,
    no timeouts. Full package re-run after adaptations: exit 0, 1,434 tests passed.
- Verifier correction batch (test/harness only, no production change):
  - DST fall-back: both kickoff helpers' late clamp changed from `dayStart+20h` (absolute)
    to `nextDayStart−2.5h`. Daylight math: on the 25h Nov 1 day, `dayStart+20h` = Nov 1
    19:00 EST, aging to 5.5h at Nov 2 00:30 EST — past basketball's strict 5h ceiling, so
    the NBA game was never polled. `nextDayStart−2.5h` keeps late-branch age <3.5h and
    ≥2.5h from the next midnight on 23h/24h/25h days (spring-forward late branch likewise
    ≤4.5h). The early clamp deliberately stays exactly `dayStart−2h`: its branch implies
    now < dayStart+3h, so age <5h holds strictly and distance is exactly 2h (single
    request); a −2.5h early clamp ages to 5h10m at now = dayStart+2h40m (incl. the
    fall-back repeated hour) and would fail the strict pin. Boundary pin extended to
    26h probes (covers Nov 2 00:00–01:00 EST) asserting strict age <5h, ≥2h from both
    bracketing midnights, single request, and `easternSafeKickoff == ncaamKickoff`.
  - Mixed/hold diagnostic waits bounded (≤2000 yields, then recorded failure with
    diagnostics dump; held peers still released — no hang possible).
  - Slug coverage completed to 10/10: decoder identity/state rows added college-football,
    wnba, mens-college-basketball, womens-college-hockey; merge clock-only rows added the
    same four (final row mens-college-hockey period→intermission — 11 rows, 10 unique
    slugs); pregame 0–0 table now all ten slugs.

## Acceptance mapping (#09)

- [x] Central policy only; enabled slugs exact and provenanced; soccer/tennis/MMA/PWHL/
      college baseball/WBC/Dominican/unknown excluded with reasons; no wildcard.
- [x] Data-driven route/decoder/merge cases per enabled slug incl. NCAAW `groups=50`,
      pregame 0–0 suppression, unknown/postponed uncovered, per-sport clock-only display
      changes surviving merge with team-ID identity and rich metadata.
- [x] Mixed-league store poll: NBA publishes while NHL held; NHL fails → bounded fallback →
      cached kept, one miss; clocks update without new scores; one slow league cannot hold others.
- [x] Negative controls: Wimbledon `188-2026` and UFC `600061401` never site, even injected.
- [x] Independent revert per key (planner table; rollback instructions above).
- [x] Package full + reconciliation + all affected hosted suites green (see Verification,
      including the parent-approved Baseline/Lease/Store adaptations); request budgets above.

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directory named in the handoff.
