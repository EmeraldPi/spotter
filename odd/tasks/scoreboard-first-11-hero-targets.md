# Live Score Freshness #11 — Hero Targets From the Actual Games Feed

Ticket: `.scratch/live-score-freshness/issues/11-select-active-and-overdue-heroes-from-the-actual-games-feed.md`
(main checkout only). Worktree `feat/scoreboard-first` at `3b72d49` before this change.
Predecessors: `odd/tasks/scoreboard-first-04-merge.md`, `odd/tasks/scoreboard-first-05-reconciliation.md`;
delayed/favorite reachability and the stale-agnostic lease feed are #01/#05 behavior, preserved below.

## Change

Selection only — no scheduling, endpoint, ranking, or presentation change. The existing 30 s lease
loop, `pollingGames` recovery demand, and #07 targeted planner are untouched; #12 will consume the
exposed set.

- `HomeFeed.heroTargetIDs` (new stored `Set<String>`): computed by `HomeFeedBuilder.build` from the
  rendered Featured list at the injected feed time (`now` = `feedNow`). A Featured game is a target iff
  - believed live within its sport ceiling (`Game.isLive(at: now)` via `LiveGameValidity`) — this
    covers both effectively-live heroes and "Update delayed" heroes still within validity; or
  - scheduled with kickoff already arrived (`startDate <= now`) inside the trailing soon window
    (`startDate >= now - soonWindow`, 30 min).
  Everything else in Featured keeps its card but is not a target: future-soon games (no score yet),
  distant-future favorites, expired raw-live games, and out-of-window overdue records (left to
  ordinary discovery, not endless polling). Finals and hard-hidden non-favorites never reach
  Featured, so they are never targets. The set is capped with Featured at 10 — the smallest hero set,
  no second ranking.
- `ScheduleStore.heroTargetIDs` (new observed cache): owner-counted union mirroring the live lease.
  `setHeroTargets(_:owner:)` is idempotent — re-publishing an unchanged per-owner set writes no
  observed state (repeated renders/minute rebuilds do not multiply work, per the `@Observable`
  no-op-write gotcha). `removeHeroTargets(owner:)` drops only that owner's contribution; the last
  removal clears the cache. Exposed synchronously at feed-build time from cached games, so cached
  launch has targets alongside (not after) any full refresh; an empty cache yields no targets.
- Both `GamesView` and `TVGamesView` publish via a `HeroTargetsModifier` (on appear / on target-set
  change / on disappear) alongside the unchanged `liveScoreLease`. Both already rebuild the feed
  every minute through `TimelineView(.everyMinute)` + `feedNow`, so a kickoff crossing re-evaluates
  targets with no user input on iPhone/iPad and Apple TV. No network in views, no per-card timers.
  Visible targets stay distinct from broader lease demand: `feed.pollingGames` still carries
  Live-only-hidden delayed games, so recovery polling is not regressed.

## Tests

- Package (`SpotterKit/Tests/SpotterFeedTests/HomeFeedBuilderTests.swift`, +15): eligible live +
  delayed favorite; delayed non-favorite in rows is not a target; delayed favorite in a hidden
  league is a target with no row; kickoff-arrived inside the trailing soon window (incl. the
  −30 min boundary; −30 min − 1 s favorite stays Featured but is not a target); future-soon is
  Featured but not a target until kickoff; final; expired soccer raw-live at the 4 h ceiling;
  distant-future favorite; hidden-league live non-favorite; Live-only hides the delayed hero target
  while `pollingGames` keeps it; sport filter; two heroes sharing one league/query both selected;
  tennis + MMA heroes; empty feed; Featured cap of 10.
- Hosted iOS (`SpotterTests/GamesPollDemandTests.swift`, +11): production builder + real
  `ScheduleStore` seam — cached start exposes targets at feed build with no refresh in flight,
  empty start exposes none, Live-only delayed-only keeps `needsPolling == true` with no hero
  target, kickoff crossing at minute rebuilds, final rebuild removal, filter change, multi-owner
  union/idempotent republish/removal, delayed favorite in hidden league, tennis/MMA targets, plus
  two tests hosting the real `GamesView` in a window (appears → publishes the live hero; covered
  by a pushed final page → publishes nothing).
- Hosted tvOS (`SpotterTVTests/TVGamesTimelineLeaseTests.swift`, +5): kickoff crossing, delayed
  favorite in hidden league, Live-only delayed (no target, lease demand kept), final removal,
  tennis/MMA — driven through the same builder feed and `TVGamesView.needsPolling` seam the view
  uses, mirroring the existing timeline-lease tests.

## Verification (observed)

RED: `swift test --package-path SpotterKit --scratch-path <scratch> --filter HomeFeedBuilderTests`
failed to build — `value of type 'HomeFeed' has no member 'heroTargetIDs'`.

GREEN:
- Focused package suite: 37 tests in 1 suite passed.
- Full package `swift test --package-path SpotterKit --scratch-path <scratch>`: exit 0; 1,423 tests
  passed across 11 target runs (95/28/14/49/49/11/323/84/158/183/429).
- Hosted iOS (agent iPhone `0F9489BB-…`, `-only-testing` per suite): 77 tests in 6 suites passed
  (`** TEST SUCCEEDED **`, 2 known issues) — GamesPollDemand, GamesLeaseScope, ScheduleStore,
  ScheduleLease, ScheduleBaseline, ScheduleReconciliation. Full `scripts/test.sh` not run: no
  player/chrome/UI-test surface touched (parent gate judgment for #11); the affected hosted Games
  suites above are the per-task gate.
- Hosted tvOS full gate `SPOTTER_DERIVED_DATA=<scratch>/dd-tv scripts/test-tv.sh`: exit 0 —
  `tv-unit: passed=113 failed=0 skipped=0`, `tv-ui: passed=85 failed=0 skipped=0`; gated classes
  (spike/loopback/assistive) NOT RUN by design.

## Acceptance mapping (#11)

- [x] Production selection/observer boundary on both platforms (builder feed + store cache +
  view modifiers); no reconstructed-feed-only test — iOS multi-owner and hosted-view tests drive
  the real `ScheduleStore`/`GamesView` seam.
- [x] Cached start, empty start, delayed favorite in hidden league, Live-only with only a delayed
  game (lease demand true, targets empty), kickoff crossing, final/removal, filter change,
  multiple owners, two heroes sharing one query (both IDs selected; dedupe stays planner-level),
  non-scoreboard sports (tennis/MMA selected; endpoint choice remains #07/#12).
- [x] Exact target identities asserted separately from lease demand (`needsPolling`) values.
- [x] Controlled time throughout (injected `now`/`feedNow`); the only sleeps are the existing
  hosted-window settle pattern from `GamesLeaseScopeTests`.
- [x] No coordinator (#12), no endpoint/activation (#08–10) changes; ranking, delayed-favorite
  reachability, and tvOS click/focus behavior unchanged (existing Featured/lease suites green).

Scratch (outside checkout, parent-owned cleanup): the `mktemp -d` directory named in the handoff.
