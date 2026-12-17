# Live Score Freshness #13 — Prove Hero and Row Updates on iPhone, iPad and Apple TV

Ticket: `.scratch/live-score-freshness/issues/13-prove-hero-and-row-updates-on-iphone-ipad-and-apple-tv.md`
(main checkout only). Worktree `feat/scoreboard-first` at `023c512` before this change.
Predecessors: `scoreboard-first-11-hero-targets.md` (hero publication wiring), `scoreboard-first-12-hero-refresh.md`
(coordinator; cached Bradford case and timing harness reused here).

## Change

Proof only — no production behavior fix was needed. New hosted screen-proof suites drive the REAL
presentation path (`GamesView`/`TVGamesView` mounted in a key window over a real `ScheduleStore` +
`ESPNScheduleClient` + gated loader) and assert rendered output plus wiring facts. Two test seams:

- `ScheduleStore.setPinnedFeedNowForTesting(_:)` (#if DEBUG, beside the #12 seam) moves the pinned
  feed clock under a hosted screen; `pinnedFeedNow` lost `@ObservationIgnored` so the move re-renders
  exactly like a minute timeline rebuild. Production never sets it after construction (nil = real clock).
- `GamesView(initialFilter:)` starts the real screen under a filter (Live-only) without synthesizing
  chip taps. **Correction (below): DEBUG-only** — an `#if DEBUG` extension initializer; the
  production initializer is parameter-free and production call sites are untouched.
- `GatedScheduleLoader` gained per-substring holds (`holdAdditional(matching:)`,
  `releaseHeld(matching:)`, default releases all = original behavior), so one leg can complete while
  another stays held. Existing suites unchanged (full gate green).

### Rendered-output channel (important method finding)

Accessibility labels are NOT extractable in-process on this backend: probed during #13 — hosted
`GamesView` windows report `accessibilityElements == nil/0` at every level (window, hosting view,
platform containers), and text is vectorized into SDF/portal layers (no strings in the layer tree).
The suites therefore assert rendered output by OCR (`VNRecognizeTextRequest`, accurate) over a
screenshot of the hosted window — the visible score/clock/status text — with observation-scoped
token matching (exact digit observations for clocks/scores; Vision splits the big hero score
"5-0" into a lone "5" observation, handled by `hasFTFiveNil`). Store wiring facts (hero publication
through the mounted view, lease parking, request counts, stamps) are asserted separately — never
reconstructed selection logic. Synchronization is loader barriers (`waitForStarted`/`waitForCompleted`)
plus bounded rendered-condition spins; poll deadlines run on the manual clock. Suites are
`.serialized` (parallel hosted windows + OCR contend badly; observed 150 s spins pre-serialization).

## Scenario evidence (observed, final runs)

Times are trigger→accepted (`waitForCompleted`) and trigger→first-OCR-rendered (≈1–3 s OCR latency
dominates the second number; it is an upper bound on view render time). Time zone America/New_York,
locale en_US throughout. Agent devices only (iPhone `0F9489BB-…`, TV `8D12AB7B-…`).

| Scenario | Trigger | First rendered update | Counts | Before/after release |
|---|---|---|---|---|
| iOS cached launch (Bradford 39′ 0–2 cached; site FT 0–5; discovery stale 66′ held) | `store.start()` + mount | FT + 5 rendered 2,476 ms after site release (accepted 0 ms) | site 1, discovery 1, rev 3 | Before release: FT rendered, `39` gone, league row "EPL • 2 games", `isRefreshing`. After: second game 55′, no `39`/`66` flashback |
| iOS foreground 299 s | `handleScenePhase(.active)`, stamp −299 s | FT rendered 2,281 ms (accepted 13 ms) | site 1→2, discovery Δ0 | Stamp unchanged (poll-only) |
| iOS foreground 300 s | stamp −300 s | FT rendered 2,135 ms (accepted 12 ms) while discovery held | site Δ1, discovery Δ1 | After release FT retained, second 55′, no `66` |
| iOS pull-to-refresh (clock-only 68′, score unchanged) | Real `UIRefreshControl` on hosted scroll view (`viaControl=true`) | 68′ rendered 1,052 ms before held discovery release (accepted 14 ms) | site Δ1, discovery Δ1 | Accepted 68′/70′ survive discovery; no `66`/`55` |
| iOS kickoff without input | Pinned feed clock crosses kickoff (real-now +10 min kickoff) under mounted screen | Live 0–0 renders; start-time treatment gone | site 1→2, hero published only after crossing | Hero targets empty before, `[bradfordID]` after — no user input |
| iOS 3-miss delayed (favorite) | 3 completed wrong-team polls (manual-clock deadlines) | "Update delayed" renders; `39` badge gone; score kept | site 4 total at recovery, rev 2 | Delayed favorite stays Featured + hero target; healthy 41′ 3–0 returns unaided, misses reset 0 |
| iOS Live-only delayed | `initialFilter(liveOnly: true)`, 3 misses | Score/clock presentation absent from render | site 3 at delayed → 5 (recovery continues behind filter) | Healthy 41′ 3–0 renders on the filtered screen unaided |
| iOS unverified slug (`uefa.champions_league`) | Header poll path (no scene change) | 40′ 0–1 renders, `39` gone | 1 header poll URL, 0 site-scoreboard URLs | Non-scoreboard path unchanged |
| TV cached launch | `store.start()` + mount real `TVGamesView` | FT rendered 1,350 ms after site release (accepted 0 ms) | site 1, discovery 1 | **#11 advisory closed**: hero publication asserted through real `TVGamesView` wiring, not the static `needsPolling` seam. No flashback after release |
| TV foreground 299 s | `handleScenePhase(.active)`, stamp −299 s | 68′ rendered 1,417 ms (accepted 1 ms) | site Δ1, discovery Δ0 | Stamp unchanged |
| TV 3-miss delayed | Manual-clock poll deadlines | "Update delayed" renders, `39` gone | site 4 at recovery | Healthy 41′ 3–0 returns unaided |

No confirmed rendering/wiring gaps were found in the production path: every scenario passed against
the existing code once the test seams existed. No `SpotterFeed`, TVGamesView, or card changes.

### TV focus / foreground (honest limits)

- Hosted TV exercises the real foreground trigger (`handleScenePhase(.active)`, <300 s poll-only)
  through the mounted `TVGamesView`; the view performs no focus writes on that path
  (`HeroTargetsModifier`/`LiveScoreLeaseModifier` only), and hero publication + rendered update are
  asserted. Focus itself is not measurable in the hosted channel (no AX/focus API in-process).
- An XCUI same-process Home→resume focus test was attempted and removed: `XCUIApplication.launch()`
  after Home terminates + relaunches the app (observed in the test log), so it measures cold-launch
  focus (Games tab), not foreground return. **Outstanding owner check:** on a real Apple TV (or sim),
  focus a hero card, press Home, reopen Spotter from the Home screen, and confirm focus returns to
  the same card with its label unchanged.
- Existing TV XCUI focus suites (85 tests) pass unchanged in the full gate.

### iPad (honest limit)

No non-owner agent iPad simulator exists on this machine (`simctl list` shows only the agent iPhone
and agent TV; the owner iPad `414A8906-…` was never touched). The Games screens are size-class
adaptive through the same `GamesView` code proven on iPhone, but **no iPad pass is claimed**.
Outstanding owner check: install on the agent/owner iPad per AGENTS rules and confirm the Featured
row + league rows render the FT/delayed states above at iPad width (regular size class), hero
publication identical.

## Tests

- iOS hosted `SpotterTests/GamesScreenProofTests.swift` (new, 8 tests, serialized): cached launch,
  foreground 299/300, pull-to-refresh (real refresh control), kickoff-no-input, delayed favorite +
  recovery, Live-only recovery, unverified slug — all through mounted `GamesView`.
- tvOS hosted `SpotterTVTests/TVGamesScreenProofTests.swift` (new, 3 tests, serialized, TV-local
  gated loader + manual clock + payload builders): cached launch, foreground 299, delayed + recovery
  — through mounted `TVGamesView`.
- Harness: `GatedScheduleLoader` per-substring holds (above). The throwaway probe file used for the
  AX/OCR feasibility findings has been removed from the tree in the correction batch (moved to the
  scratch dir as `.stub`; parent cleanup owns final deletion).

## Verification (observed)

RED/GREEN: no production fix was required, so there is no RED→GREEN code change. The seam-less
predecessors could not express kickoff-crossing/Live-only in a hosted view at all (pinned clock was
set-once and unobserved; filter was `@State`-private) — the seams above are the minimum enabling
change, and the proof tests pass against otherwise-unmodified production code (passing regression
evidence). Early proof iterations DID fail on harness/token issues (release-all collapse, OCR token
segmentation, missing `start()` in three tests); each failure's cause was read from observations and
fixed in the harness, never by weakening an assertion about production behavior.

GREEN:

- Focused iOS proof suite: 8/8 passed (28 s serialized).
- Focused TV proof suite: 3/3 passed (10 s serialized).
- Package `swift test --package-path SpotterKit`: exit 0 — 1,456 tests (95/28/14/49/49/11/323/84/158/216/429), 0 failures.
- FULL `scripts/test.sh` (warm `SPOTTER_DERIVED_DATA`): package 1,456 passed; hosted unit **851 passed**
  (97 suites, 2 known issues = D1 pins unchanged); `ios-ui: passed=6 failed=0 skipped=0`.
  Script exit **148 is the mirror leg only** ("Invalid device: E4622C39-…" — owner iPhone simulator
  not present on this machine); every test leg is green by count.
- FULL `scripts/test-tv.sh`: exit 0 — `tv-unit: passed=116 failed=0 skipped=0` (113 baseline + 3 new),
  `tv-ui: passed=85 failed=0 skipped=0`; spike/loopback/assistive gated NOT RUN by design. 1,233 s.
- Release exclusion (seams added): `scripts/release-check.sh <warm-dir>` exit 0 — 17/17 PASS lines
  (9 iOS + 6 tv-* + 2 entitlements). First cold attempt failed at tvOS codesign with "database or disk
  is full" (host disk at 100%, 818 Mi free after); warm retry passed. Independently, `grep` of the
  built iOS Release binary found 0 occurrences of `setPinnedFeedNowForTesting` and all demo strings.
- `git diff --check` clean. `aft_inspect` reports no diagnostic coverage for these app-target files;
  the full xcodebuild gates above compile them all.

## Acceptance mapping (#13)

- [x] Real presentation path both platforms (mounted `GamesView`/`TVGamesView`, real store + gated
      loader); assertions on rendered visible text (presence/absence) + wiring facts separately
      (hero publication, counts, stamps). First-rendered timing vs accepted result recorded per
      trigger above; before/after slow-query release asserted in launch/300 s/pull scenarios.
- [x] Bradford cached 39′ 0–2 → FT 0–5 (score rendered away–home as "5-0") across cached launch,
      foreground <300 s, foreground ≥300 s, and pull-to-refresh, with an unrelated sport held;
      final leaves Featured, league row asserted, no flashback.
- [x] Clock-only renders new clock (68′); kickoff without input starts live treatment; 3 valid
      misses render "Update delayed" with no live clock; delayed favorite reachable + targeted;
      Live-only hides stale presentation while recovery counts continue; healthy score returns
      unaided on both platforms.
- [x] Non-scoreboard path rendered unchanged (unverified soccer slug header poll; 0 site URLs).
- [x] TV foreground return exercised through real wiring; #11 advisory closed (hero publication via
      mounted `TVGamesView`). Focus-preservation across a true same-process Home→resume is NOT
      claimed (XCUI `launch()` terminates; see outstanding owner check above).
- [x] iPad: no agent iPad simulator exists; owner iPad never touched; exact owner check documented
      above instead of inferring from iPhone.
- [x] Existing accessibility labels/focus semantics unchanged (no card/label edits; tv-ui 85 green).
- [x] Full gates run with counts; mirror-leg 148 distinguished; Release excludes seams (17 PASS).
      No new deps, no settings/shipped features, no live traffic.

## Correction (verifier blockers, post-review)

**BLOCKER 1 — `initialFilter` was production-compiled.** Fixed: the production `GamesView` initializer
no longer takes the parameter; the filter-starting initializer now lives in an `#if DEBUG` extension
(delegating to the production init, then assigning `_filter`). Verified: fresh-dir
`scripts/release-check.sh` 17/17 PASS, and `grep -a -c initialFilter` on both built Release binaries
(`Spotter.app/Spotter`, `SpotterTV.app/SpotterTV`) = **0 hits**. Hosted tests (Debug) compile and pass.
Production behavior is unchanged (the production init now relies on `@State var filter = FeedFilter()`
exactly as before #13), so full `test.sh`/`test-tv.sh` were not re-run for this batch; the affected
hosted suites below all pass.

**BLOCKER 2 — Pull-to-refresh post-release proof + accepted semantics.** The pull test previously
started a redundant `store.refresh()` task that no-oped on the `isRefreshing` guard, and awaited it
as if it waited for discovery; absence assertions could pass pre-merge. Fixed: trigger timestamp is
captured BEFORE the refresh-control event; the fallback task starts only when the control did not
start a refresh; after release the test waits on the loader's discovery-completion barrier
(`waitForCompleted` for the held leg) AND `!store.isRefreshing` AND drains the fallback task before
any absence assertion. Globally, **accepted** now means the moment the real store's published state
shows the result (target event's score/status, or miss/staleness bookkeeping), observed via
`waitAccepted` — loader transport completion is only a barrier, never the timestamp. Same semantics
on TV.

**BLOCKER 3 + advisories — complete timestamps, no row without them.** Every scenario row now records
trigger→accepted (store) and trigger→first-rendered (OCR; disappearance timestamp additionally for
Live-only). Advisories applied: probe stub removed from tree; delayed asserts the kept score
(iOS: full 2–0; TV: away digit — TV hero OCR loses the home 0 glyph in the delayed frame, observed
lone "2" observation, conjunction wait absorbs per-frame variance); foreground-300 asserts no `39`
clock + league row before release and no `39`/`66` after; Live-only asserts healthy presence
(2–0 + 39′) BEFORE misses, then disappearance; `Host.settle()` is now bounded layout/yield turns
with no fixed sleep (rendered conditions are polled by `waitRendered`).

Complete corrected timings (final correction runs; trigger = control event / seam move / deadline
advance / release, per scenario; rendered = first OCR frame showing the result, OCR latency included):

| Scenario | Accepted (store) | First rendered / disappeared |
|---|---|---|
| iOS cached launch FT | 6 ms | 642 ms |
| iOS foreground 299 s FT | 28 ms | 602 ms |
| iOS foreground 300 s FT | 9 ms | 594 ms (before held release; `39` gone, row present) |
| iOS pull-to-refresh clock-only (real control, `viaControl=true`) | 7 ms | 530 ms (before held release) |
| iOS kickoff without input | 4 ms | 531 ms |
| iOS delayed favorite (3rd miss) | 6 ms | 530 ms "Update delayed" (+2–0 kept, no `39`) |
| iOS delayed recovery | 7 ms | 519 ms (41′ 3–0 back, delayed gone) |
| iOS Live-only delayed | 48 ms (stale in store) | 491 ms disappeared (presence asserted before misses) |
| iOS Live-only recovery | 7 ms | 468 ms |
| iOS unverified slug | 43 ms | 513 ms |
| TV cached launch FT | 20 ms | 580 ms |
| TV foreground 299 s clock-only | 2 ms | 571 ms |
| TV delayed (3rd miss) | 85 ms | 623 ms "Update delayed" (away `2` kept) |
| TV delayed recovery | 80 ms | 636 ms |

Correction verification: GamesScreenProofTests + GamesPollDemandTests 29/29 pass (agent iPhone);
TVGamesScreenProofTests + TVGamesTimelineLeaseTests 18/18 pass (agent TV); package
`swift test --package-path SpotterKit` exit 0 (1,456 tests); fresh `release-check.sh` 17/17 PASS +
`initialFilter` grep 0/0; `git diff --check` clean. Full `test.sh`/`test-tv.sh` not re-run: the only
production-file change is removing a test-only initializer parameter (production init/body behavior
identical, proven by the affected hosted suites + Release build), and all other changes are test code.

## Outstanding owner checks

1. iPad: render Games at iPad width with FT + delayed states (see above). Not claimed.
2. Apple TV: Home → reopen same-process focus return to the same hero card (see above). Not claimed.

Scratch (outside checkout, parent-owned cleanup; disk was at 100% — 818 Mi free at last check):
the `mktemp -d` directories named in the handoff.
