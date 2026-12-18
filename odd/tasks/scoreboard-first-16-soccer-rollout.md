# Live Score Freshness #16 — Remaining Soccer Competitions on Scoreboard Polls

Ticket: `.scratch/live-score-freshness/issues/16-verify-remaining-soccer-competitions-for-scoreboard-polling.md`
(main checkout only). Worktree `feat/scoreboard-first` fast-forwarded to `main` `0d0df41` before
this change. Evidence: Athena #06 Swift replay
(`.scratch/athena-espn-collector/research/06-swift-replay.md`: 41 slugs, 211/211 site events
decoded by the unmodified decoders, 211/211 merges accepted, 0 FAIL) over sweep payloads
`~/athena-sweep/site-*.json` (captured 2026-12-18, dates 20261218+20261219). Offline only:
no network, no live tests, no commits (parent commits).

## Outcome

`LeagueCatalog.siteScoreboardEligibleLeagues` gains the 39 swept-and-passing soccer slugs not
yet enabled — 53 keys total (was 14), 43 of them soccer. That set change plus its explicit
date-policy cases is the whole production change (catalog-only): planner
(`ScheduleRequestBuilder.swift`), targeted execution, scheduler, cadence, merge and
reconciliation are untouched, and all-soccer discovery (`defaultQueries`) is unchanged.
No wildcard, no new endpoint family, no shootout/UI redesign, QueryDates/builder untouched.

Per-slug rollback: remove that slug's key line from `siteScoreboardEligibleLeagues`. The
planner then emits no site requests for that league and polls run its exact original poll
query — independent per key (pinned for `eng.1`/`esp.copa_del_rey` in #10 and for cohort
`aus.1` in #16).

## Per-slug table (41 swept slugs)

Verdict/freshness from the Athena #06 report table verbatim. Freshness basis honesty: the
sweep grabs are point-in-time (2026-12-18) and prove **structure only, never live
freshness**; only `aus.1` (pilot: 21/21 site-first, median +60s) and `col.copa` (#02
live-sampled) have sampled freshness. Every other row is extrapolated-unsampled.

| Slug | #06 verdict | Freshness basis | #16 decision | Policy |
|---|---|---|---|---|
| arg.2 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| arg.trofeo_de_la_campeones | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| aus.1 | PASS-WITH-NOTES | pilot sampled: 21/21 site-first, median +60s | **Enabled** (new, cohort) | `.eastern` |
| aus.w.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new, cohort) | `.eastern` |
| bel.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| caf.champions | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| caf.confed | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| club.friendly | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| col.copa | PASS-STRUCTURAL | #02 live-sampled (401940752, site ~1m ahead) | Enabled since #10 (untouched) | `.utc` |
| crc.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new, cohort) | `.eastern` |
| eng.1 | PASS-WITH-NOTES | extrapolated — unsampled | Enabled since #10 (untouched) | `.utc` |
| eng.2 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| eng.3 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| eng.4 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| eng.5 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| eng.w.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| esp.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| esp.2 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| esp.copa_de_la_reina | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| fra.coupe_de_france | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| fra.w.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| ger.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| ger.2 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| gre.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| hon.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new, cohort) | `.eastern` |
| ind.2 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| ita.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| ita.2 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| jpn.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new, cohort) | `.eastern` |
| ksa.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| mex.w.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new, cohort) | `.eastern` |
| ned.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| ned.2 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| ned.w.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| por.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| rsa.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| sco.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| sco.2 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| slv.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new, cohort) | `.eastern` |
| tur.1 | PASS-STRUCTURAL | extrapolated — unsampled | **Enabled** (new) | `.utc` |
| usa.1 | PASS-WITH-NOTES | extrapolated — unsampled | **Enabled** (new, cohort) | `.eastern` |

Already-enabled, untouched, no #06 sweep row (not emitted by discovery in the sweep window):
`eng.league_cup`, `esp.copa_del_rey` — keys inert until a live game carries the slug;
enablement rests on prior #10/#02 evidence, unchanged by this replay.

### Excluded-unproven (stay header-only, negative controls pinned)

| Slug | Reason |
|---|---|
| concacaf.nations.league | In recorded discovery fixture; never swept in #06 — unproven |
| uefa.nations | In recorded discovery fixture; never swept in #06 — unproven |
| fifa.friendly | In recorded discovery fixture; never swept in #06 — unproven |
| uefa.champions_league | #10 unverified-slug control; never swept in #06 — unproven |
| usa.usl.1 | Named excluded; never swept in #06 — unproven |
| mex.1 | In-repo evidence but NOT swept — unproven (explicit parent instruction) |
| gua.1 | Pilot-sampled, no Swift sweep — unproven (explicit parent instruction) |

Tennis/MMA unchanged and hard-excluded by the planner (existing pins untouched).

## Slate-date cohort decision (route (b) — deviation from ticket wording, read this)

**Deviation (prominent):** the #16 ticket text asks for an explicit `.utc` date-policy case
per enabled slug. The parent task's scope item 2 authorized either (a) holding missed
cohort slugs unenabled, or (b) a planner/policy adjustment scoped to soccer, preferring (a)
unless (b) is clearly small+safe. #16 took **(b) in its catalog-only form**: the 8 cohort
slugs get an explicit `.eastern` case in `LeagueCatalog.scoreboardDatePolicy`; all other
soccer slugs keep explicit `.utc`. No `QueryDates.swift` or builder change was needed (the
`.eastern` policy already exists and is DST-correct via the named timezone), and no other
sport's policy changed (NBA Eastern and eng.1 UTC pins pass untouched).

Planner mechanics verified against `ScheduleRequestBuilder.slateDates`: primary = policy
date of the kickoff, plus the previous date iff the kickoff is **strictly** inside 2h after
policy midnight (or the next date iff strictly inside 2h before it). The 9 cohort events
(kickoff 00:00–04:00Z on UTC date D+1, filed by the site under slate date D):

| Event | Kickoff (Z) | Site slate | `.utc` primary+adjacency | `.eastern` primary+adjacency |
|---|---|---|---|---|
| aus.1 401892121 | 2026-12-19T04:00 | 20261218 | **MISS** (4h>2h) | 20261218 (+20261219 adj) |
| aus.w.1 401913217 | 2026-12-20T02:00 | 20261219 | **MISS** (exactly 2h, strict) | 20261219 |
| crc.1 401915248 | 2026-12-20T02:00 | 20261219 | **MISS** (exactly 2h, strict) | 20261219 |
| hon.1 401942478 | 2026-12-20T00:00 | 20261219 | covered (adjacency) | 20261219 |
| jpn.1 401877501 | 2026-12-19T04:00 | 20261218 | **MISS** (4h>2h) | 20261218 (+20261219 adj) |
| jpn.1 401877498 | 2026-12-19T04:00 | 20261218 | **MISS** (4h>2h) | 20261218 (+20261219 adj) |
| mex.w.1 401944637 | 2026-12-19T02:00 | 20261218 | **MISS** (exactly 2h, strict) | 20261218 |
| slv.1 401943428 | 2026-12-20T01:30 | 20261219 | covered (adjacency) | 20261219 |
| usa.1 401938809 | 2026-12-19T02:00 | 20261218 | **MISS** (exactly 2h, strict) | 20261218 |

Why (b) is small+safe here: (1) sweep-wide, the site slate date equals the **Eastern** date
for 211/211 events vs 202/211 for UTC (computed over all 82 sweep files), and the cohort
slugs' non-window events are covered identically under either policy — Eastern misses 0/23
cohort events in simulation vs 7/9 UTC misses on the discriminating instants; (2) the #06
odd doc records `soccer=.utc` as a documented convention, "not live-validated" — the sweep
is the first live filing evidence, and it favors Eastern in the discriminating window;
(3) downside is bounded: a future kickoff whose site filing contradicts the Eastern primary
misses the site response and degrades to the existing one-shot bounded header fallback
(correctness preserved, freshness for that game only); holding the slugs (route (a)) would
instead forfeit site freshness for **every** game of those leagues, including midday games
and pilot-proven `aus.1`; (4) change surface is 8 switch cases in one allowed file.

Honest limits: one December (EST) window; no discriminating-window samples exist for the
other soccer slugs, so universal-Eastern for soccer is **not** claimed — they keep
`.utc`+adjacency (the #10 eng.1 precedent) with the same bounded-fallback downside.
`hon.1`/`slv.1` are placed under `.eastern` with the rest of the cohort for one consistent
per-league filing hypothesis, not because their sampled instants required it (adjacency
covered them), and their future 02:00–04:00Z games carry the same residual hazard as any
`.utc` slug's. Live validation of the cohort filing across a DST boundary remains a
follow-up; per-key rollback bounds any surprise.

Pinned: `slateCohortSlugsPlanSiteSlateDateAtActualSweepInstants` (all 9 instants, exact
planned date sets, fallback map, pair dedup, aus.1 one-key rollback with jpn.1 peer).

## Tests (RED → GREEN)

- RED (before catalog change): focused package
  (`LeagueCatalogTests|ScheduleRequestPlanningTests|ESPNScheduleClientTargetedTests|ScheduleMergeTeamIDTests`)
  exit 1 — 115 tests, route/catalog pins failing (e.g. `tur.1 URL → nil`); new
  decoder/merge pins already passed on existing sport-agnostic behavior, as in #09/#10.
- GREEN focused package: **115 tests in 4 suites passed**, exit 0.
- Catalog: exact 53-key set pin (43 soccer) in `LeagueCatalogTests`; `.utc` policy for all
  35 non-cohort soccer slugs; `.eastern` for the 8 cohort slugs; excluded slugs OFF with
  header `pollQuery` fallback asserted at the catalog seam for the full excluded set.
- Planner: route table for all 35 `.utc` soccer slugs (exact URL
  `…/soccer/<slug>/scoreboard?dates=20261215&limit=500`, UTC date, header fallback map,
  `.utc` policy — the catalog-generated table, no 39 hand-written URLs beyond the pinned
  slug lists); cohort instants above; excluded-slug loop (7 slugs, never site, header
  fallback); existing #10 eng.1/uefa.champions_league/dedup/rollback pins untouched.
- Decoder pins from minimized **recorded sweep captures** 2026-12-18 (provenance in test
  comments; fields stripped to the decoder surface, IDs/teams/kickoffs/status verbatim):
  `scoreboard-soccer-fra-coupe-pens.json` (live Pens 401937562 1–1, FT-Pens 401937597 2–2,
  regulation preserved), `scoreboard-soccer-crc-postponed.json` (401915248 final/Postponed
  0–0), `scoreboard-soccer-aus-slate.json` (401892121 scheduled, 2026-12-19T04:00Z).
- Merge pins: fra FT-Pens progression over live Pens copy (regulation 2–2, broadcasts
  survive); crc postponed terminal-final (scheduled→final/Postponed covered, stale live
  cannot revive — **deviation note:** the sweep event is `post`/`STATUS_POSTPONED` →
  `.final` accepted/terminal per #06 hazard 4, *not* the #10 unmodelled-`postponed`-string
  → `.unknown` uncovering, which stands); `ger.1` clock-only adoption + broadcast/logo
  preservation for a newly enabled slug (#10 eng.1 pattern).
- Client seam: `esp.1` bounded-fallback representative (empty site 200 → exactly
  `[site esp.1 20261215, header league=esp.1 range]`, recovered by team ID);
  `gua.1` excluded execution pin (header poll only, no `/sports/` URL).

## Harness check

`ScheduleBaselineHarness.soccerHeaderEligibility` is derived by sport
(`filter { $0.sport != .soccer }`, #10 parent correction), so with 43 soccer keys enabled it
still removes **all** soccer keys and yields the 10 non-soccer production keys — header-path
semantics intact, no harness edit needed, assertions unweakened. Hosted proof below.

## Verification (observed)

- Full package `swift test --package-path SpotterKit`: exit 0, **429 tests in 33 suites
  passed**, 0 failures.
- Hosted iOS (agent iPhone `0F9489BB-…`, `-only-testing` suites, one temp derived-data dir):
  `ScheduleReconciliationTests` + `ScheduleBaselineTests` + `ScheduleLeaseTests` —
  **77 tests in 3 suites passed**, 2 pre-existing known issues (Baseline D1, untouched),
  exit 0. `ScheduleStoreTests`/`GamesPollDemandTests` inject `[]`/pure demand logic and were
  not run (unchanged seams, per #10 precedent); tvOS not run (catalog-set-only production
  change; lease suite injects `[]` eligibility) — parent may run tvOS in the branch gate.
- `git diff --check`: clean (see handoff).

## Request budget

Unchanged from #07/#09/#10; eligibility only moves planned targets into the site column:
1 site request per (slug, slate date), ≤2 dates per target inside the 2h adjacency window;
site failure/decode-reject → exactly 1 bounded header fallback (the slug's `pollQuery`);
429/offline/cancelled → no fallback; excluded slugs → original header poll only.

## Limits / follow-ups

- Freshness for 37 of 41 swept slugs (incl. already-enabled `eng.1`) is extrapolated from
  the aus.1/col.copa pilots + #02, not per-slug live measurement — the #06 bar the owner
  accepted for this rollout. Live shootout *timing* remains unobserved (fra.1 pens phase
  caught score-safe in the sweep; FT-Pens terminal pinned).
- Cohort Eastern filing rests on one EST window (9 discriminating events); a DST-boundary
  live check is a follow-up. If a future cohort game files UTC, the bounded header fallback
  covers that poll; flip that slug's case back to `.utc` or remove its key.
- Broadcast abbreviations in site payloads (eng.1/eng.2/ger.1 sampled) remain merge-safe
  only while discovery stays the broadcast owner (unchanged #04 behavior).
- Excluded-unproven slugs enable only when individually swept/live-verified, then add the
  key + policy case + route pin — the rollback machinery already supports it per slug.
