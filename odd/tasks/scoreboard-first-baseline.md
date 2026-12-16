# Live Score Freshness #03 — Controlled Swift Baseline (Before)

Synthetic Bradford–Manchester City `401932185` (cached 39′, 0–2; targeted FT 0–5 while an unrelated
sport is held) through the real `ScheduleStore`, `ESPNScheduleClient`, merge rules and
`HomeFeedBuilder`, with a gated loader, manual clock and temp snapshot caches. Baseline code
revision: `2497bd2` (`feat/scoreboard-first`, merge of `fix/live-score-freshness`); this change adds
tests/harness/docs only, no production behavior. This is a reconstruction — the phone's actual ESPN
payload for Bradford is unknown, and no timings here are ESPN latencies.

## Quick path

1. Hosted baseline: `SpotterTests/ScheduleBaselineTests.swift` (14 tests) over
   `SpotterTests/ScheduleBaselineHarness.swift` + routed `SpotterTests/GatedScheduleLoader.swift`.
2. Package seams: `SpotterKit/Tests/ESPNClientTests/ScheduleBaselineTests.swift` (5 tests) decoding
   `Fixtures/baseline-live.json` (1,476 bytes) and `Fixtures/baseline-final.json` (1,477 bytes).
   Hosted tests generate the same spec in code (`ScheduleBaseline.soccerPayload`) because package
   fixtures are not in the app bundle.
3. Deviations D1–D3 below are recorded with `withKnownIssue` at the hosted seam (D2 also at the
   package merge seam) so a later fix flips them loudly instead of the baseline enshrining them.
   No passing assertion pins a buggy outcome.

## Before table (observed at 2497bd2 + this test diff)

| Trigger | Requests started → completed | Per-game accepted / rejected | Revision · feed · first correct state |
|---|---|---|---|
| Cached launch, hockey held | Soccer discovery and hockey both started (awaited); hockey held. Snapshot already published. | Cached copies shown before the full fetch publishes (soccer discovery may already have completed). | `hasLoaded`, revision 1, featured contains Bradford live 39′ 0–2. After release: FT, revision 2. |
| Empty launch, hockey held | Same starts; nothing cached. | — | `hasLoaded`, 0 games, revision 0 until the full fetch publishes (revision 1, both soccer games). |
| Foreground 299 s (`lastFullFetch` aged 299 s) | Foreground itself: 0 new starts. Leased poll at its 30 s monotonic deadline: 1 soccer-league URL. | Unchanged live poll accepted (reset, no-op publish). Report kind `.poll`. | Revision stays 1; score unchanged; snapshot identity unchanged (no save). No full refresh. |
| Foreground 300 s | Exactly 13 URL starts (11 default queries) − delta asserted. | Full result accepted. Report kind `.full`, 11 query rows. | Revision 2; Bradford `FT 0–5 final` — first correct state at full completion. One save (identity changed; contents == games). |
| Manual full refresh, hockey held (D1) | Soccer discovery completed a 2nd time while hockey started-but-not-completed. | Targeted FT decoded by the client but **not published**; full stays atomic. | Revision and snapshot identity unchanged while held (known issue). After release: Bradford FT **and** second-game 40′ publish together, one save (contents == games). |
| Live poll, NBA query held | Soccer league + NBA league URLs start together; soccer `queryFinished` diagnostic (delivered after `onQueryResult`) observed while NBA is held — revision asserted at that point, before release; completion order soccer < NBA after release. | Soccer FT accepted incrementally; NBA copy unchanged. Decoded bytes delta = final soccer payload + unchanged NBA payload (exact assert). | Bradford correct (`FT 0–5`, revision 2) before the slower query completes; featured excludes it (final), second live game still featured. Snapshot identity unchanged mid-poll, changed once at poll end (contents == games). Report kind `.poll`. |
| Poll omission → unchanged → omission → clock-only → no-op full | 1 soccer-league URL per poll; then 13 full-refresh URLs. | Omission: Bradford miss 1, kept at 39′ 0–2, diagnostics matched 1 / missing 1. Unchanged present: miss 0, no revision. Omission: miss 1. Clock-only 40′: accepted, miss 0, matched 2. Trailing full with identical games: no revision. | Revision 1→1→1→2→2. While live and <3 misses, featured still contains Bradford. Saves: omitted/unchanged polls none, clock-only poll 1, no-op full 1 (full always saves; contents == games). |
| Cancelled poll (held, then task cancelled) | Soccer-league request started (2nd unchanged-present, then 3rd omitted), released into cancellation. | Discarded `.cancelled` both times: unchanged-present does not reset, omitted does not increment (miss stays 1). | Revision, score and snapshot identity unchanged (no save) in both halves. |
| Superseded poll (held; full refresh completes first) | Poll soccer-league started (3rd) and held; its NBA leg completes (count 4) before routes change; full publishes an NBA change (soccer discovery 404 — the personalized fallback URL matches the same substring and also 404s — so Bradford coverage is untouched by the full refresh). | Discarded `.supersededByFullRefresh`: unchanged-present result neither resets (miss stays 2) nor counts. A second probe with a held omitted result likewise counts no miss (miss stays 1). | Bradford unchanged 39′ 0–2; NBA shows the full refresh's Q3 51–55. Saves: full refresh 1, discarded polls none. |
| Uninterrupted lease polling (manual clock) | No league request before the 30 s deadline after the covering full attempt; then 1 soccer-league URL per 30 s tick, 3 total (each awaited via loader completion + soccer `queryFinished`). | Poll 1 clock-only accepted; poll 2 FT accepted; poll 3 (Bradford final, second-game target) unchanged accepted. | Revisions 1→2→3→3. `needsPolling(feed.pollingGames)` true while live. Owner removed +120 s: zero new starts. Save checks use separate awaited polls because query completion precedes persistence. |
| Full omission probe (D3) | Accepted Bradford league poll, then a successful soccer discovery omitting Bradford (13 full URLs). | WithKnownIssue: Bradford still present (observed: dropped). | Full refresh saved its slate (identity changed; contents == store games either way). |
| Stale discovery after fresh final poll (D2) | Poll: 1 league URL publishes FT. Manual full: soccer discovery returns the stale 39′ 0–2 copy. | Full copy accepted over the final (no final protection in `mergingPartialResult`). | Bradford regresses to live 0–2 and re-enters featured (known issue ×2). Package seam: `mergingPoll` protects finals and applies corrected finals; `mergingPartialResult` does not. |

Counts: full refresh = 13 URLs / 11 queries; a live poll = 1 URL per targeted league query
(soccer `eng.1`, basketball `nba` here). “Decoded bytes” are fixture/payload body counts at the
loader seam, never wire bytes (live poll above asserts the exact two-payload delta; package
fixtures are 1,476/1,477 bytes). Saves are counted by snapshot-file identity (`.systemFileNumber`):
`JSONFileStore.save` writes `.atomic`, replacing the file, so identity sampled either side of an
operation changes iff that operation saved — exact written/not-written per operation, with the
store's single `saveSnapshot` call per refresh/poll path bounding the count at one per operation.

## Deviations recorded (not fixed here)

- **D1 — Full refresh is atomic.** `ScheduleStore.refresh()` passes no `onQueryResult`, so a
  completed targeted final waits for the slowest unrelated query (`ESPNScheduleClient.swift:28-30`
  documents full callers as atomic; polls publish per completed query). Hosted expectation marked
  known-issue in `manualFullRefreshWaitsForHeldUnrelatedSportBeforePublishingFinal`.
- **D2 — Stale full discovery regresses a fresher final.** `ScheduleMerge.mergingPoll` protects
  finals (`ScheduleMerge.swift:22`); `mergingPartialResult` (full path) replaces by id regardless.
  Hosted expectations marked known-issue in `staleDiscoveryAfterFreshFinalPollRegressesScore`;
  the package merge expectation (`fullMergeShouldRetainFinalOverStaleLiveCopy`) is likewise a
  known issue expecting the final to be retained.
- **D3 — Successful full omission drops the stored game.** `mergingPartialResult` keeps cached
  games only when a covering query failed; a successful result that omits a game drops it.
  Probed at the hosted store seam (`fullRefreshOmissionOfBradfordIsBaselineDeviation`, known
  issue) because pure merge has no coverage context; the pre-existing
  `ScheduleMergeTests.successfulLeaguesAreReplaced` separately pins slate replacement at merge
  level. Poll omission differs: game kept + one miss.

## Commands (repeatable)

Heavy-runner gate before every build/test job (the `wait` output prints a one-time claim token):

```bash
TOKEN=$(ELECTRON_RUN_AS_NODE=1 '/Applications/OpenChamber.app/Contents/Frameworks/OpenChamber Helper.app/Contents/MacOS/OpenChamber Helper' '/Applications/OpenChamber.app/Contents/Resources/app.asar.unpacked/node_modules/@openchamber/web/build/bin/heavy.cjs' wait 'Spotter baseline' | sed -n 's/.*claim \([a-f0-9-]\{36\}\) --.*/\1/p' | head -1)
ELECTRON_RUN_AS_NODE=1 '/Applications/OpenChamber.app/Contents/Frameworks/OpenChamber Helper.app/Contents/MacOS/OpenChamber Helper' '/Applications/OpenChamber.app/Contents/Resources/app.asar.unpacked/node_modules/@openchamber/web/build/bin/heavy.cjs' claim "$TOKEN" -- xcodebuild -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -derivedDataPath "$DD" -only-testing:SpotterTests/ScheduleBaselineTests -only-testing:SpotterTests/ScheduleStoreTests -only-testing:SpotterTests/ScheduleLeaseTests -only-testing:SpotterTests/ScheduleDiagnosticsTests -only-testing:SpotterTests/ScheduleDiagnosticLogTests -only-testing:SpotterTests/ScheduleDiagnosticsPresentationTests -only-testing:SpotterTests/ScreenLiveLeaseTests -only-testing:SpotterTests/PlaybackScoreRefreshTests -only-testing:SpotterTests/PlaybackScoreDemandTests -only-testing:SpotterTests/GamesPollDemandTests test
swift test --package-path SpotterKit --scratch-path "$SCRATCH"
```

`DD`/`SCRATCH` are reused `mktemp -d` directories outside the checkout. Final observed counts on
2497bd2 + this diff: hosted `** TEST SUCCEEDED **`, 93 tests in 10 suites passed with 6 known
issues (14 new baseline tests; D1 = 2, D2 = 2, D3 = 2; the other 79 are the pre-existing
schedule/lease/diagnostics/demand suites, each nonzero); package `swift test` 1,337 tests passed
across the 11 target runs (1,332 pre-existing + 5 new baseline) with 2 known issues (package D2),
0 failures.

## Limitations (real seams only)

- **Observed:** request starts/completions and order (loader log), decoded-body byte counts at the
  loader, per-game publish/miss outcomes, `gamesRevision`, diagnostics report kinds and per-query
  matched/missing/failed counts, `HomeFeedBuilder` featured selection, snapshot save
  written/not-written per operation (file-identity checkpoints) and saved contents, lease demand
  via `needsPolling(feed.pollingGames)` and loader starts. All waits are cancellable
  loader/diagnostic signals (the negative probe checks cancellation at entry, not removal
  of a suspended waiter); held requests are released by deferred cleanup; the suite carries a
  `.timeLimit(.minutes(1))` backstop (this toolchain requires minutes granularity).
- **Controlled time:** monotonic poll deadlines use `ManualPlaybackClock` (its internal
  `advance` settle yields are the pre-existing clock mechanism; correctness waits in these tests
  are the explicit loader/diagnostic signals above, never settle counts); held queries are loader
  continuations released by the test. Kickoffs are calendar-aligned to today-local so feed
  assertions are non-vacuous after midnight. Foreground 299/300 s ages are wall-clock offsets set
  at setup with a <1 s slack guard on the 299 s case (the pure boundary is also pinned in
  `RefreshPolicyTests`). No assertion uses a sleep or an invented ESPN latency.
- **Not measured:** actual SwiftUI render / first-correct-card time (feed selection is asserted,
  rendering is not — that proof belongs to a later ticket), wire bytes/gzip, the exact number of
  writes between identity samples if an operation ever saved more than once (the proxy is exact
  written/not-written per sampled operation; the store's one `saveSnapshot` call per path bounds
  it, and the mid-poll sample in the incremental test pins the poll's save to its end), and
  anything about the real phone payload or upstream ESPN freshness.

## Acceptance mapping (#03)

- [x] Actual baseline ordering demonstrated, incl. full refresh waiting for a held unrelated sport (D1).
- [x] Omitted targeted game takes a miss only at completed poll end; unchanged present game resets it; cancelled/superseded work does neither.
- [x] Cached/empty launch, foreground 299 s/300 s, manual refresh, uninterrupted polling exercised; trigger → starts/completions → accepted/rejected → revision/feed/first correct state recorded above.
- [x] Two games share one competition/date; clock-only change, unchanged live, omission, late stale discovery (D2) included.
- [x] Repeatable commands, fixture paths and this before table; real observations vs controlled time vs missing measurements separated.
- [x] Reusable harness/tests kept; deviations are known-issue markers, not permanent bug assertions. No production edits, no network, no new dependencies.
