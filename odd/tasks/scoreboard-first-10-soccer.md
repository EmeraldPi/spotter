# Live Score Freshness #10 — Soccer Clocks, Extra Time and Shootouts on Scoreboard Polls

Ticket: `.scratch/live-score-freshness/issues/10-handle-soccer-clocks-extra-time-and-shootouts-on-scoreboard.md`
(main checkout only). Worktree `feat/scoreboard-first` at `eef8198` before this change.
Baseline: #03 (`scoreboard-first-baseline.md`, Bradford case); merge #04; reconciliation #05;
planner #06; targeted fetch #07; NCAAM pilot #08; league rollout #09; hero targets #11.

## Outcome

`LeagueCatalog.siteScoreboardEligibleLeagues` gains the four ticket-verified soccer slugs:
`eng.1`, `eng.league_cup`, `esp.copa_del_rey`, `col.copa` (14 keys total, incl. #09). That set
change (plus its explicit `.utc` date-policy cases) is the whole production change
(catalog-only): the planner
(#06), targeted execution (#07), scheduler, cadence, merge (#04) and reconciliation (#05) are
untouched, and all-soccer discovery (`defaultQueries`, the sport-wide header query) is
unchanged. Eligibility stays an explicit key set — no sport-wide wildcard. No settings/UI, no
new shootout UI or model redesign.

### Enabled / excluded slugs (exact)

| Key (sport/slug) | Decision | Provenance / reason |
|---|---|---|
| soccer/eng.1 | **Enabled** | Slug spelled exactly as in the recorded fixtures (`baseline-live.json`, `baseline-final.json`, `personalized-soccer-mixed.json`) and the #03 baseline harness. (`header-soccer-discovery.json` contains only `concacaf.nations.league`/`uefa.nations`/`fifa.friendly` — correcting an earlier draft of this table.) |
| soccer/eng.league_cup | **Enabled** | Named as verified in the #10 ticket (parent record of the 157-game compatibility sweep; no in-repo record or fixture is claimed for it). Eligibility keys match decoder-emitted league slugs dynamically, so the key is inert until such a game occurs. |
| soccer/esp.copa_del_rey | **Enabled** | Live-observed in #02 research (Sevilla–Cartagena `401938072`; site FT-Pens sampled, headers two ticks later). Live polling for this league now plans onto the site scoreboard by default; live shootout *timing* still unobserved (see Limits). |
| soccer/col.copa | **Enabled** | Live-sampled in #02 research (`soccer2_colcopa` in the sanitized summary; Colombia match site-vs-header ticks). No in-repo fixture is claimed (inert until a game occurs). |
| soccer/uefa.champions_league (and every other soccer slug) | Off (unverified) | Used as the unverified-slug control: never plans site under default eligibility; coherent original header poll query only. No wildcard. |

Site URL shape (all four): `https://site.api.espn.com/apis/site/v2/sports/soccer/<slug>/scoreboard?dates=<UTC date>&limit=500` (never `groups=`). Provenance honesty: only `eng.1` has in-repo fixture spelling; `esp.copa_del_rey` and `col.copa` have #02 live observations in the research record; `eng.league_cup` rests on the ticket's verified-slug list (parent record, no in-repo evidence) — no additional in-repo fixture claim is made for them, and synthetic unit payloads are labeled synthetic wherever used.

Per-slug rollback: remove that slug's key line from `siteScoreboardEligibleLeagues`. The
planner then emits no site requests for that league and polls run its exact original poll
query — independent per key. Pinned data-driven in
`ScheduleRequestPlanningTests.removingEng1FromEligibilityRevertsOnlyEng1` (peer NBA stays site).

## Date policy (verified against #06, no behavior change)

Soccer stays `.utc` (#06): the slate date is the UTC calendar date of the scheduled start,
independent of the device calendar/timezone. #10 makes all four enabled soccer slugs explicit in
`scoreboardDatePolicy` (same `.utc` result as the sport default, so enabling the slug never
silently inherits a convention). Pinned: a 00:30Z start belongs to the new UTC date (with the
bounded adjacent previous date inside the planner's 2h window), even under a Tokyo injected
calendar (`eng1EarlyUTCStartUsesUTCDateNotEasternSlate`).

## Regression cases (through real decoders / merge / store / feed)

All payloads are synthetic reconstructions built to the #03 baseline spec and the recorded
site-scoreboard envelope (`scoreboard-cfb.json` shape), labeled synthetic in-test — no live
network, no recorded live soccer site sample exists in this repo. The phone's original Bradford
cause remains unknown (#03); these pins prove the current seams handle the reported patterns.

1. **Bradford–Manchester City `401932185`** (cached live 39′ 0–2):
   - Package targeted fetch: site FT 0–5 for both games of the competition/date in ONE
     deduped request, no fallback; merge covered both, correct team IDs (901/902), cached
     broadcasts and logo survive (`soccerSiteFTAcceptedForBradfordPairInOneDedupedRequest`).
   - Hosted store: site FT publishes while a broad full discovery is still held on its hockey
     leg; the held discovery then completes with the stale 39′ copy and a later poll delivers
     another stale live site copy — the final is terminal both times (no revived live badge,
     `featured` excludes Bradford), teams/broadcasts unchanged
     (`bradfordSiteFTPublishesWhileDiscoveryHeldThenStaleLiveCopiesCannotRevive`).
   - Merge seam: stale live copy after an accepted FT cannot revive live play
     (`soccerStaleLiveCopyAfterFinalCannotReviveLivePlay`).
2. **Colombia pattern** (synthetic teams; the merge/client behavior is sport-agnostic):
   - Halftime discovery vs site 86′ same score: clock-only advance accepted, delivered,
     covered, published; stoppage clocks (`45+2′`, `90+3′`) adopt as opaque display strings
     and the game stays live — minute strings are never compared and FT is never inferred
     from elapsed wall time (package client + merge + hosted store pins).
   - Site FT accepted on its own payload before/without any header copy; a stale fallback
     copy cannot overwrite it (precedence S-U-F-P from #07, soccer pin).
   - Real breaks: a stationary halftime clock is valid unchanged data (merge no-op, covered,
     no fallback) — never a failure.
   - Postponement: unmodelled `postponed` state string decodes to `.unknown` → uncovered at
     both merge and targeted seams; bounded fallback recovers with its valid copy.
   - Legitimate correction: downward score correction (2→1) at 86′ on the same team IDs is
     adopted by team ID.
3. **Shootouts `401938072` (Sevilla–Cartagena) and `401938087` (Villarreal–Antequera):**
   synthetic site payloads (fixture `scoreboard-soccer-shootout.json`, labeled synthetic;
   team IDs are stand-ins) decode through the real `ESPNScoreboardDecoder`: `post` state →
   `.final`, `FT-Pens` shortDetail and `Full Time - Penalties` detail preserved verbatim,
   regulation goals stay 1–1. Extra-time live play (120′) progresses to the FT-Pens final
   through `ScheduleMerge.mergingPoll` with team-ID identity and broadcasts intact.
   **Representation limit (deliberate, no redesign here):** `GameStatus` carries only
   `(state, shortDetail, detail)` and `Competitor` only the regulation score string — there
   is nowhere to store a shootout winner or tally, and none is fabricated: scores are never
   goals+tally sums, and a 1–1 FT-Pens final reads as a final draw with the `FT-Pens` detail
   carrying the shootout fact. If a winner/tally model+UI is ever wanted, it is separate
   later work. Live shootout timing was **not** observed (ticket evidence: historical site
   FT-Pens compatibility only); live `esp.copa_del_rey` polling is now site-enabled like
   the other three slugs, with that timing caveat unchanged.
4. **Mixed polls / dedup / fallback coherence:** two `eng.1` games share one request
   (planner + targeted + hosted pins); `eng.1` publishes while a held NBA site peer is in
   flight in the same poll (hosted); unverified slug (`uefa.champions_league`) → exactly its
   header poll query at planner, targeted-client and store seams; missing ID in an empty
   site 200 → exactly one bounded header fallback recovers it; covered IDs are excluded from
   fallback delivery and the final batch (no stale overwrite). Broadcasts asserted unchanged
   through soccer site merges at package merge/client seams and the hosted store seam
   (MatchEngine consumes the same merged `Game.broadcasts`; no separate downstream pin added).
5. **EPL coverage explicit:** `eng.1` route/decoder/merge/store pins above, plus the
   eligible-set pins in `LeagueCatalogTests` (14 keys) and `catalogDatePoliciesAreExplicitPerLeague`.

## Hosted adaptations (test-only, like #09)

Enabling `eng.1` site routing would otherwise break the pre-#10 suites whose subject is the
original header poll path. Per test intent, with no assertion weakening:

- `ScheduleBaselineHarness`: new `soccerSiteLeague` route substring, multi-event
  `soccerSitePayload` builder (site envelope of the same `EventSpec`s), `utcSafeKickoff` /
  `soccerKickoff` derivations, `makeStore(eligibleLeagues:)` seam (default = production),
  and `soccerHeaderEligibility` (= production minus **all four** enabled soccer slugs, so
  other leagues keep production routing, e.g. NBA site legs in the baseline suite).
- `ScheduleBaselineTests` (`seededStore`, `agedStore`) and the #05 gate stores in
  `ScheduleReconciliationTests` inject `soccerHeaderEligibility`: soccer polls keep the
  byte-for-byte header path they pin; `eng.1` site routing is pinned by the #10 tests.
- The #07 preservation test (`soccerPollWithNoSiteRequestsPreservesOriginalPath`, whose
  premise — `eng.1` ineligible — #10 removes) is rewritten as
  `unverifiedSoccerSlugPollPreservesOriginalHeaderPath` with a `uefa.champions_league`
  preview game asserting the exact header poll URLs and no `/sports/` URL.
- `ScheduleStoreTests` / `ScheduleLeaseTests` already inject `siteScoreboardEligibleLeagues: []`
  from #09 and needed **no** changes; `GamesPollDemandTests` is pure demand logic.
  `ScheduleStore.swift` (production) was not touched — the existing injection seam sufficed.

## Request budget per poll shape

Unchanged from #07/#09; eligibility only moves planned soccer targets from the
unplanned/fallback columns into the site column:

| Scenario | Site | Unplanned poll | Fallback | Personalized | Total attempts (pre-retry) |
|---|---|---|---|---|---|
| Covered steady soccer poll (any enabled slug) | 1 per (slug, UTC date); ≤2 dates per target within 2h of a UTC midnight | 0 for planned targets | 0 | 0 | 1 per league/date |
| Site leg fails/decode-rejects (eligible classes) | 1 | 0 | 1 original header poll query for that slug | 0 (header legs are slug-ful; existing personalized fallback applies only to slug-less failures elsewhere) | 2 |
| 429 / offline / cancelled | 1 | 0 | 0 (never eligible) | 0 | 1 |
| Unverified/other soccer slug | 0 | original header poll query | — | existing slug-less failure fallback only | unchanged |

Retry policy is the existing one (one retry after 2 s for 5xx/timeouts only), applied per URL
by the shared loader; attempts upper bound remains
`2 × (site + unplanned + fallback + personalized URLs)`.

## Tests

- Package (`ScheduleRequestPlanningTests`): `eng.1` default-eligible single deduped UTC-date
  request with exact URL and header fallback; early-UTC date pin; route table for all four
  enabled soccer slugs (exact URL, UTC date, header fallback, `.utc` policy) plus the
  `esp.copa_del_rey` pair deduped onto one request; unverified `uefa.champions_league` stays
  header-only while a mixed poll site-plans `eng.1` + `esp.copa_del_rey` (fallback map
  retained); per-key rollback for `eng.1` and `esp.copa_del_rey` (peer stays site);
  unverified-slug fallback-only (retargeted from the old `eng.1` ineligibility pin);
  eligible-set pin (14 keys). Discovery snapshot (13 requests, sport-wide soccer header
  first) unchanged.
- Package (`LeagueCatalogTests`): eligible-set pin (14 keys); all four soccer slugs' `.utc`
  policy + sport-wide discovery-query pin.
- Package (`ESPNScheduleClientTargetedTests`, soccer section, default eligibility — no
  injection): Bradford-pair FT in one request (broadcasts/logo preserved through merge);
  Colombia clock-only/stoppage/halftime-stationary/FT sequence; site-FT terminal against a
  stale fallback copy (delivery + final batch precedence); missing-ID bounded-fallback
  recovery; postponed-unknown uncovered → fallback; unverified slug header-only execution;
  fixture decoder pins (`scoreboard-soccer-eng1.json`, `scoreboard-soccer-shootout.json`).
- Package (`ScheduleMergeTeamIDTests`, soccer section): clock-only + stoppage adoption
  without inferring FT; halftime stationary no-op covered + FT progression; downward
  correction by team ID; postponed-unknown uncovered; FT-Pens regulation-score preservation
  for both ticket events; stale-live-after-final terminal pin.
- Hosted (`SpotterTests/ScheduleReconciliationTests`): Bradford FT while discovery held →
  stale discovery → stale live site poll, final terminal throughout (featured, broadcasts,
  team IDs, one deduped site request, no fallback URL); clock-only + stoppage advances
  publish through site with no fallback; `eng.1` publishes while held NBA peer in flight;
  unverified-slug header preservation; `soccerKickoff` boundary pin (26h probes: age <4h,
  ≥2h from UTC midnights, exactly one planned request).
- Hosted fallout: baseline/reconciliation header-path suites inject
  `soccerHeaderEligibility` as described above; Store/Lease/Demand untouched.

## Verification (observed)

- RED (before production change): focused package
  (`ScheduleRequestPlanningTests|LeagueCatalogTests|ESPNScheduleClientTargetedTests|ScheduleMergeTeamIDTests`)
  failed — exit 1; `eng1IsDefaultEligibleOnUTCSlateWithOneDedupedRequest` recorded
  `plan.requests.count → 0` (new merge/decoder pins already passed on existing
  sport-agnostic behavior, as in #09).
- GREEN focused package: 101 tests in 4 suites passed, exit 0.
- Full package `swift test --package-path SpotterKit`: exit 0, **1,454 tests passed**
  (1,434 at #09 + 20 new package tests; includes the unchanged discovery snapshot), 0 failures.
  (Parent correction re-run after enabling all four slugs: same result, re-verified.)
- Hosted iOS (agent iPhone `0F9489BB-…`, heavy gate): `ScheduleReconciliationTests` +
  `ScheduleBaselineTests` + `GamesPollDemandTests` + `ScheduleStoreTests` +
  `ScheduleLeaseTests` — **85 tests in 5 suites passed**, 2 pre-existing known issues (D1,
  untouched), exit 0. All five new #10 hosted tests ran and passed. Re-run after the
  four-slug correction: identical 85/5 green.
- tvOS: not run — no store/production seam touched beyond the catalog set, and the lease
  suite's store injects `[]` eligibility; the iOS hosted gate above covers the touched
  suites. (Parent may still run the tvOS lease suite in the final whole-branch gate.)
- `git diff --check` clean; scoped `aft_inspect` in the handoff.

## Acceptance mapping (#10)

- [x] Ticket-verified soccer slugs enabled centrally (all four: `eng.1`,
      `eng.league_cup`, `esp.copa_del_rey`, `col.copa`; provenance per slug in the table);
      all-soccer discovery preserved; per-competition/date dedup via the existing planner;
      bounded fallback for missing IDs via the existing #07 execution; no wildcard
      (unverified slugs such as `uefa.champions_league` stay header-only).
- [x] RED/GREEN through real decoders, merge, store and feed: clock-only changes publish,
      live/stoppage/final distinctions kept (FT never inferred), halftime stationary clock
      counts as valid coverage, postponement uncovered, downward correction adopted by team
      ID, missing targets recover, no stale fallback overwrite, broadcast/channel matches
      intact after site updates. Multiple competitions, same-slug dedup, unverified-slug
      fallback, and EPL (`eng.1`) coverage all pinned.
- [x] Shootouts: FT-Pens status/detail preserved, regulation 1–1 kept, no fabricated winner,
      no goals+tally summing; representation limit documented above instead of a UI/model
      redesign. Live shootout timing unobserved (recorded limit).
- [x] Per-slug rollback pinned; request budget table above; full package + affected hosted
      suites green with counts. No live unit tests, no cadence/settings/UI changes, no new
      dependencies. Stopped after #10 (no #12 hero coordinator work).

## Limits / follow-ups

- Unverified soccer slugs beyond the four (`uefa.champions_league` and peers): enable only
  when individually ticket/live-verified, then add the key + a route pin — the
  planner/revert machinery already supports it per slug. Their games keep the header poll
  path meanwhile (shootout decoding on that path is already preservation-pinned).
- Live shootout *timing* (how promptly site vs header move through ET → penalties → FT-Pens)
  was not observed; only historical FT-Pens compatibility is pinned. `esp.copa_del_rey` live
  polling is enabled, but promptness through a live shootout remains unproven.
- Featured assertions in the hosted Bradford test rely on the harness kickoff being
  today-local (the aligned branch keeps it so whenever the aligned instant is UTC-safe);
  in the rare UTC-unsafe fallback branch the feed-day exclusion assertion can be vacuous
  while the state/score/broadcast assertions remain exact.
- Soccer site-slate filing (`limit=500` full-slate coverage on the UTC date) follows the
  #06 `.utc` convention; no live probe was run for #10 (unit tests are offline by rule).
  `eng.league_cup`/`col.copa` keys are inert until a decoder-emitted game carries those
  slugs; their route/fallback behavior is pinned synthetically at the planner seam.

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directories named in the handoff.
