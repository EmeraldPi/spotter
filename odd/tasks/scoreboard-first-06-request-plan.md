# Live Score Freshness #06 — Deduplicated Single-Day Request Plan (Planner Only)

Ticket: `.scratch/live-score-freshness/issues/06-plan-deduplicated-single-day-scoreboard-requests-for-live-ta.md`
(main checkout only). Worktree `feat/scoreboard-first` at `e2b3244` before this change.
Baseline: `odd/tasks/scoreboard-first-baseline.md` (#03); merge #04; reconciliation #05.

## Change (no production route changes)

A pure, testable planner in `ESPNClient` (`ScheduleRequestPlanner` in
`ScheduleRequestBuilder.swift`) turns known live targets into unique single-day site-scoreboard
requests. Nothing in production calls it: discovery, poll queries and fetch execution are byte-for-byte
unchanged (pinned below). Execution/wiring is #07.

- **Input:** `Target(eventID, sport, leagueSlug, scheduledStart)` + injected `Calendar`.
- **Output:** `ScheduleRequestPlan` — sorted unique `Request`s (sport, slug, single `yyyyMMdd`,
  URL, sorted covered event IDs) plus `fallbackQueriesByEventID`, the original
  `LeagueCatalog.pollQuery` for **every** target (planned or not). A missing expected ID in a
  planned response therefore retains its target→fallback mapping for #07.
- **Dedup:** duplicate targets (hero + row + simultaneous demand) collapse by event ID; identical
  (sport, slug, date) keys collapse into one request listing all covered IDs.
- **URL shape** (reuses the builder's site branch via extracted `siteScoreboardURL`):
  `https://site.api.espn.com/apis/site/v2/sports/{sport}/{league}/scoreboard?dates={yyyyMMdd}&limit=500`,
  with `&groups=50` inserted before `limit` **only** for men's/women's college basketball.
  Single date only — never a range, never league-less, no summary calls.
- **Eligibility (central, reversible):** `LeagueCatalog.siteScoreboardEligibleLeagues`
  (`Set<ScoreboardLeagueKey>`), used only by the planner. Default contains only
  `football/college-football` — the one slug whose site/v2 single-date route is already proven in
  production. Every unvalidated slug defaults OFF → fallback only. Tests inject eligibility
  (e.g. NBA) to pin URL shapes without enabling any league. Tennis and MMA are hard-excluded
  from site planning regardless of the set (their header paths are preserved).
- **NCAAF unchanged:** production `collegeFootball` (`siteScoreboard`, `.perDay`) is untouched;
  the planner additionally derives its single event-date key for that already-site league.

## Date policy (derived from existing builder code)

Existing discovery formats `dates` in the injected calendar's timezone
(`ScheduleRequestBuilder.format` → `VerbatimFormatStyle` with `calendar.timeZone`). The planner
makes the timezone an explicit per-league declaration instead of inheriting the device's:

`ScoreboardDatePolicy` (`QueryDates.swift`) + `LeagueCatalog.scoreboardDatePolicy(sport:slug:)`:

| Leagues | Policy | Consequence |
|---|---|---|
| NFL, college football, NBA, WNBA, men's/women's college basketball (NHL/MLB/UFC by sport default) | `.eastern` (America/New_York slate) | 02:00Z belongs to the **preceding** Eastern slate; DST handled by the named timezone; device timezone/calendar irrelevant |
| Soccer (any slug), tennis | `.utc` | UTC calendar date of the scheduled instant |
| (none by default) | `.deviceLocal` (injected calendar) | Available per league; currently unused by the catalog |

Rules pinned by tests:

- **Event's own slate date, never device "today":** a game started yesterday but still live plans
  onto yesterday's key; tomorrow's game onto tomorrow's.
- **UTC midnight / local midnight / non-US devices:** an 00:30Z start is Nov 18 for UTC-policy
  soccer but Nov 17 (19:30 EST) for Eastern-policy NBA — even when the injected calendar is
  Asia/Tokyo (`deviceLocal` is the only policy that reads the injected calendar).
- **DST:** spring-forward instants either side of the 02:00 jump stay on the Mar 8 Eastern slate;
  both repeated-hour fall-back instants (01:30 EDT and 01:30 EST) stay on Nov 1.
- **Adjacent-date ambiguity (bounded):** a start within 2 hours of its policy-midnight boundary
  (either side) also covers the neighbouring slate date — at most two dates per target,
  deduplicated across targets. 21:00 EST (3h before midnight) plans a single key; 23:30 EST and
  01:30-local starts plan two. Missing-ID → fallback mapping is retained regardless (#07 executes).

## Tests

`SpotterKit/Tests/ESPNClientTests/ScheduleRequestPlanningTests.swift` (22 tests): two same-league
heroes share one exact URL (also validated through `ScheduleRequestLabel`); duplicate targets
dedupe; one league across two dates → two keys; two sports; `groups=50` iff NCAA basketball;
ineligible/missing/unsupported slugs → original poll fallback only; tennis/MMA never site even
when injected eligible; college football default-eligible single-date with per-day fallback
preserved; Eastern-slate derivation (02:00Z), yesterday-live, UTC-midnight split by policy,
non-US (Tokyo) injected calendar, `.deviceLocal` injection, tomorrow, near-midnight adjacent
bound, DST spring/fall; URL invariants (exact host/path, single 8-digit date with no range,
`limit=500`, no `sport`/`league` params); catalog policy/eligibility pins.

**Preservation pins:** `discoveryURLSetIsUnchanged` snapshots all 13 discovery URLs at fixed
now/calendar (range `20261116-20261119`, CFB per-day, tennis per-day, NCAA `groups=50` on header),
and eligibility-off targets assert fallback == `LeagueCatalog.pollQuery` — planner-unused-by-
production behavior is covered by the snapshot plus the pre-existing builder/catalog suites.

## Verification (observed)

RED (before production code, same new tests):
`swift test --package-path SpotterKit --scratch-path $SCRATCH --filter ScheduleRequestPlanningTests`
failed to build — `ScheduleRequestPlanner`/`ScoreboardLeagueKey` not in scope (exit 1).

GREEN:
- Focused `--filter 'ScheduleRequestPlanningTests|ScheduleRequestBuilderTests|LeagueCatalogTests'`:
  33 tests in 3 suites passed, exit 0.
- Full package, `git diff --check`, scoped `aft_inspect`: see subagent handoff.

## Acceptance mapping (#06)

- [x] Testable plan without production route changes; discovery intact; endpoint types reused
      (site URL built by the existing builder); no URL building duplicated in views/store.
- [x] Real slug + single ESPN date + `limit=500`; `groups=50` only men's/women's college
      basketball; identical URLs coalescible; no all-sport site, summary calls or date ranges.
- [x] Yesterday-live, UTC midnight, local midnight, tomorrow, non-US devices, DST and
      adjacent-date ambiguity handled via explicit per-league date policy (table above);
      adjacent work bounded; missing-ID → fallback mapping retained in the plan structure.
- [x] Central reversible eligibility, default OFF for unvalidated slugs; no tennis/MMA site
      migration; NCAAF unchanged; no new settings/flags/dependencies; no league enabled.
- [x] Table-driven URL/coverage tests with exact hosts/paths/params/counts; discovery snapshot
      and eligibility-off poll fallback pinned.

## Gaps / follow-ups for later tickets

- #07 owns execution: issuing planned requests, missing-ID fallback, and per-league live
  validation before any slug joins `siteScoreboardEligibleLeagues` (NBA etc. need real-payload
  proof of Eastern-slate filing and full-slate coverage at `limit=500`).
- The 2h adjacent window and `soccer=.utc` / sport-default `.eastern` declarations are
  documented conventions, not live-validated facts; validate per league during #07 rollout.
- `ScheduleRequestLabel` already accepts single-date site URLs; no label change was needed.

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directory named in the handoff.
