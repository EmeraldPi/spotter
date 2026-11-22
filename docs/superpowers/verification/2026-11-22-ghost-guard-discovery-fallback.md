# Ghost guard + discovery fallback verification record (2026-11-22)

Baseline commit `62a0455` (Tasks 1–3 landed); Task 4 evidence. Agent simulator `0F9489BB-B851-4084-BD4B-AD441DFB84C5` (dark appearance) was the only clean-install target. The owner iPhone `E4622C39-E9F0-40EE-A185-74893B668F50` received only in-place `simctl install` mirrors of the identical Debug build (no uninstall/terminate/erase/launch/demo arguments). No idb taps were used or claimed. No live ESPN schedule/IPTV requests were made by any step in this task (demo-mode ESPN logo loads are the only network traffic).

Plan: `docs/superpowers/plans/2026-11-22-ghost-guard-discovery-fallback.md`.

## (a) Controller probe facts (accepted, **not re-probed** in Task 4)

Copied from the plan's "Verified starting point":

- Header soccer discovery returned 502 repeatedly (four in a row) while per-league header calls (`league=eng.1`) returned 200 in the same window. The failure is endpoint-specific.
- `https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=<sport>&dates=<range>&limit=500` returned 200 for: soccer (423 events across 31 leagues, including `usa.usl.1` "USL Championship"), hockey (79 events: nhl, college, pwhl), MMA (12 events, ufc), tennis (56 events; multi-day ranges work here, unlike header tennis), baseball (0 events, offseason, a valid empty envelope).
- `limit=500` returned the full soccer slate 3/3 after one transient `502 bad gateway`, which the existing retry absorbs.
- The no-sport variant returns a curated top-events mix (never requested).
- Shape: `sports[].leagues[].events[]` with exact league `slug` and `name` in the payload; flat competitors (`id`, `displayName`, `abbreviation`, `location`, `color`, `alternateColor`, `logo`, `homeAway`, `score` string, `winner`; no `team` nesting, no `shortName`/`name`, `shortDisplayName` may be present); a top-level `status` string plus a `fullStatus` object; rich `broadcasts[]`.

Task 2 gate answers as built (from the AGENTS decision log/gotchas): league identity is payload-only; a sport entry whose slug differs from the requested sport is skipped; tennis rows without `competitionId` are dropped (so a real tennis fallback yields zero games if real rows lack it; the report shows `Games: 0` honestly); missing/null `sports` → `badResponse` (`.decode`); empty `sports`/leagues/events is a valid empty result.

## (b) Synthetic test assertions and counts

All fixtures are hand-authored; unit tests make no network requests and use no wall-clock sleeps.

| Check | Result |
|---|---|
| Focused hosted `SpotterTests/GhostGuardPreviewTests` (fresh derived data `/private/var/folders/2x/yb1tc1yd18b04g_jn_2v1ggc0000gn/T/opencode/spotter-ghost-guard.YGmg0G`) | first run **RED**: 2 issues (`ghostPreviewBoundary` byte comparison failed because the default JSON key order is unstable); fixed with a `.sortedKeys` encoder; second run `** TEST SUCCEEDED **`, **3 tests in 1 suite**. The factory was written before the RED run, so the RED is a test-defect RED, not a missing-API RED (deviation). |
| P `swift test --package-path SpotterKit` (inside `scripts/test.sh`) | exit 0; ten test runs: 38+28+15+49+21+10+148+81+152+105 = **647** tests, 0 failures |
| Fresh B + full A (`SPOTTER_DERIVED_DATA=<fresh> scripts/test.sh`, derived data `/private/var/folders/2x/yb1tc1yd18b04g_jn_2v1ggc0000gn/T/opencode/spotter-ghost-guard.I3WLpA`) | script exit 0; `BUILD SUCCEEDED`, `TEST SUCCEEDED`; hosted run **416 tests in 55 suites**, 0 `✘` (includes `GhostGuardPreviewTests`, 3); in-place owner mirror succeeded (script exit 0). No warnings from new/changed Spotter, SpotterKit or SpotterTests code; the SpotterTests warnings listed are pre-existing (`MultiviewLayoutGeometryTests`), and the `spotterkit` "1 unhandled file" package warning and signed-binary strip warnings are unchanged from before this task. |

`GhostGuardPreviewTests` asserts (factories and presenter strings; **not rendering**):

- `ghostPreviewBoundary`: the same frozen-penalties game (soccer, "PEN", kickoff 22:30 UTC) is in Today carryover, live-only and Featured at kickoff + 4 h − 1 s; in none of them at exactly + 4 h and at + 3 days; stored state stays `.live`, "PEN" and scores intact, sorted-keys JSON bytes unchanged; the 7.5 h UFC card is still live at 7.5 h and expired at 9 h, encoding unchanged.
- `fallbackPreviewRowsAndSummaryLines`: recovered/empty/both-failed scenarios through the real `seedDiagnosticsForPreview` → presenter path: rows show "Personalized fallback" and `Games: 41` (recovered) / `Games: 0` (baseball empty) / "Decode failed" (both failed); primary and fallback summary lines differ and only the fallback line says "Personalized fallback"; the retry line and the redacted personalized label appear. The decoder has no skip counters, so none are shown.
- `previewFactoriesUseNoLiveServices`: a counting loader sees 0 requests from building the store and seeding diagnostics; every factory competitor has nil `logoURL`/`logoDarkURL`; the default preview store refreshes offline (`notConnectedToInternet`) and keeps its games.

## Release / pins (Release derived data `/private/var/folders/2x/yb1tc1yd18b04g_jn_2v1ggc0000gn/T/opencode/spotter-ghost-guard-release.oCo4pQ`)

| Check | Result |
|---|---|
| `xcodebuild … -configuration Release` (agent destination) | exit 0, `** BUILD SUCCEEDED **`, no warnings outside the usual signed-binary strip / AppIntents notes |
| Lockfile tuples (workspace `Package.resolved` vs `SpotterKit/Package.resolved`) | identical: AetherEngine 7.70.0 `3cfe848106482150209281c176ed72df5ac2674c`; FFmpegBuild 3.15.0 `d445e6daa180db73f12d47606a00c914f682e278`; LibDovi 2.2.0 `caff700968700467c089a3f38c8b4180620518b5`; SMBClient 0.3.1 `e636c2b2458930770932a36d311ec9d478575b90` (not linked) |
| `strings` on Release `Spotter` | 0 matches for `SpotterPhase5Demo`, `SpotterPlaybackDemo`, `SpotterMultiviewDemo`, `GhostGuardPreview`, `Ghost guard` (no `.debug.dylib` in the Release bundle) |
| Parsers compiled with no `-D DEBUG` (`InitialPhase5/Playback/MultiviewArgument` + scenario files) | check program printed `true true true` (each parser returns nil with its demo flag present) |
| License resources | 9 `.txt` in `SpotterKit_SpotterAbout.bundle` (AetherEngine-LICENSE, Anime4K.MIT, GPL-3.0, LGPL-2.1, LibDovi-LICENSE, Spotter-LICENSE, dav1d.BSD-2-Clause, libzvbi-ure.MIT, zimg.WTFPL); byte pinning is asserted by `LicenseBundleTests` in the green P run (hashes not recomputed separately) |
| Embedding | one dynamic FFmpeg set (avcodec, avfilter, avformat, avutil, dav1d, swresample, swscale, zimg, zvbi = 9 frameworks); `AetherEngine_AetherEngine.bundle/PrivacyInfo.xcprivacy` present. Release still bundles the Phase-1 Preview Content JSON fixtures (known, Phase 6). The Release build was not installed anywhere. |

A Release build proves neither live endpoint coverage nor real-stream acceptance.

## (c) Images actually inspected

| File | Observed |
|---|---|
| `docs/screenshots/ghost-guard/games-control.png` | Baseline **control only**: clean install of the Debug build on the agent simulator, launch `-SpotterDemoContent -SpotterInitialTab games`, 6 s wait. Games tab (dark): Featured hero MEM 88–82 with live badge "Q3 4:12", NBA row (MEM–CLE "Q3 4:12" in live red) and Concacaf row (JAM–MEX "62'" live). This is the existing demo slate; it carries no ghost or fallback state (no launch flag seeds them). The same build was mirrored in place to the owner iPhone. |

No other image was taken. The six named previews were **not rendered**: Xcode MCP `RenderPreview` access is not approved for this session and no approval flow was attempted. They compile (Debug build and tests green) but nothing is claimed about their appearance.

## (d) Pending (owner / real-world) checks

Previews to render (light, dark and large text):

- "Ghost guard – before cutoff": live badge and score present on the soccer game (within five minutes of creation).
- "Ghost guard – at cutoff": expired: no live badge, no carryover into Today, no "PEN" detail, scores still visible.
- "Ghost guard – long MMA card": live badge present on the 7.5 h-old UFC card.
- "Diagnostics – fallback recovered", "… fallback empty", "… both legs failed" (the last at accessibility3): both legs readable and distinguishable at large text; "Personalized fallback" visible in rows and summary lines.

Real-world checks (not provable offline):

- An owner check during a real discovery outage (header discovery failing, personalized recovering): games appear, the "Some leagues couldn't load." banner stays by design, and Diagnostics shows both legs.
- Whether real personalized tennis rows carry `competitionId` (otherwise the tennis fallback yields zero games, which the report shows honestly).
- The real baseball/offseason envelope shape from the personalized endpoint beyond the one probed.
- The lightning-delay soccer edge: a long USL/MLS lightning delay plus extra time can exceed the 4 h soccer window and lose live treatment (accepted risk).
- Stale-render tolerance on a long-open screen: a rendered screen re-evaluates only on its next body update (no clock driver), so a game can look live for a while past its cutoff until something republishes.

Phase 5 pending owner acceptance and the measured 100k-channel responsiveness remain pending and are unchanged by this task.
