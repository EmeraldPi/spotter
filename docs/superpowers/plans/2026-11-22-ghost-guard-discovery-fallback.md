# Ghost Guard + Discovery Fallback Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop games that stay "live" long after kickoff from getting live treatment. When a sport-wide ESPN header discovery query fails, recover it with **one** request to ESPN's personalized scoreboard.

**Architecture:** One pure `SpotterModels` policy (`LiveGameValidity`) owns every per-sport age ceiling. `Game.isLive(at:)` is the single choke point. The existing `Game.isLive` convenience delegates to it, so every badge and lease call site follows without its own age rule. Feed, Search and poll eligibility pass their explicit `now`. Stored games are never rewritten. A new `ScheduleEndpoint.personalized` has its own small DTO set and `ESPNPersonalizedDecoder`. The decoder reads exact league slugs and names from the payload (`sports[].leagues[].events[]`) and builds games through the existing `ESPNGameBuilder` mapping. `ESPNScoreboardDecoder` is not touched. `ESPNScheduleClient.fetch` runs a second phase with one personalized URL for each failed discovery query, through the existing `load` retry worker. The original failed queries stay failed, so merging and the banner are unchanged. The fallback legs appear as ordinary redacted diagnostics rows.

**Tech Stack:** Xcode 27.2, Swift 6.4, Swift 6 language mode, strict concurrency, iOS 26.0, Foundation, Observation, SwiftUI, Swift Testing. Existing package targets only.

**Spec:** [Ghost guard + discovery fallback short design](../specs/2026-11-22-ghost-guard-discovery-fallback-design.md), as amended and owner-approved. It specifies a per-sport live-validity window behind a single choke point, and a **personalized-endpoint** fallback with one request per failed discovery query, covering all five discovery sports, with no mapping tables or cache lookups. The spec file's "Status: Proposed" line predates that approval. CDN core, `soccer/all/scoreboard` and per-league header fan-out were considered and rejected in the spec; this plan uses none of them. **Roadmap:** [Spotter roadmap](2026-11-17-spotter-roadmap.md). This is a schedule-hardening follow-up; it neither starts nor completes Phase 6. **Rules:** [AGENTS.md](../../../AGENTS.md). **Precedents:** [Phase 5 plan](2026-11-21-phase-5-search-settings-about.md) (recipes), [schedule retry/diagnostics plan](2026-11-21-schedule-retry-diagnostics.md) (landed retry, report and log contracts).

## Global Constraints

- No new dependencies or products. No UIKit in SpotterKit. No static league table, no numeric-ID or slug mapping, no lookup of cached leagues, no persisted registry, no new polling cadence, no background timer. No fan-out: never more than one fallback URL per failed discovery query.
- Never use the personalized endpoint without `sport=`. That variant returns a curated top-events mix.
- Keep iOS 26.0, AetherEngine 7.70.0 (product `AetherEngine` only) and dynamically linked FFmpeg. No Rivulet code. No playback, engine or IPTV change.
- Never rewrite cached `Game.status`, scores, Codable shapes, merge identity, favorites, overrides, banner copy (`ScheduleRefreshOutcome`) or the 200-entry, memory-only diagnostics log/toggle contract. Expiry changes **interpretation** only.
- `ESPNScoreboardDecoder`, `ScheduleMerge`, `ScheduleRefreshOutcome`, `LeagueCatalog.defaultQueries`/`pollQuery` and the retry constants are not modified.
- The retry stays as it is: at most 2 attempts per URL, 2 s delay, 15 s request timeout, 5xx/timeouts only, never 429, decode errors or cancellation. Fallback legs use the same `load` worker, not a second retry loop.
- Decode off the main actor (the existing `@concurrent load`). Stores stay `@MainActor @Observable`. Keep the generation/cancellation guards. One top-level type per file; nested DTOs follow the existing style.
- Tests use **synthetic, hand-authored fixtures only**: no live network, no recorded payloads, no wall-clock sleeps. Dates are injected. Hosted tests link no package products.
- Commit once per task, with its checked steps and the **owning** AGENTS.md decision/gotcha entries. Stage only that task's files. Do not mark Phase 5's pending owner acceptance or 100k measurement as done.

## Verified starting point (read 2026-11-22; ground truth for this plan)

- **Ghost mechanism.** `ScheduleMerge.mergingPartialResult` keeps cached games covered by a failed query. `HomeFeedBuilder.games(_:on:now:calendar:)` carries over any `game.isLive` into Today, regardless of age. `Game.isLive` is `status.state == .live`. Nothing expires stale live state.
- **Raw-live treatment sites** (grep of `isLive`, `case .live`):
  - Feed: `HomeFeedBuilder` lines 15, 17, 30, 39, 42 and 45.
  - Search: `SearchEngine.stateRank` and `isNextGameEligible`.
  - Polling: `ScheduleStore.pollLeagues` (`case .live`, private, `ScheduleStore.swift:211`).
  - Leases: `GamesView`, `LeagueGamesView`, `GameDetailView`, `SearchView`, `PlaybackScoreDemand`.
  - Badges and tints: `HeroGameCard`, `GameHeaderView`, `CompactGameCard`, `SearchGameRow`, `SearchTeamRow`.
  - Text: `Game+Display.accessibilitySummary` and `MultiviewScoreOverlay.text`.
  - Frozen detail text: `CompactGameCard:45` and `GameHeaderView:25`.
  - Unaffected: `showsScore` (raw live-or-final; keep it, so cached scores still show), `SourcesStore.isLive` (an unrelated token check) and the playback "isLive" options.
- **Polling.** `refreshLive()` returns before any request when `pollLeagues` is empty, so a lease left over from a stale render costs nothing. Soccer, hockey, baseball and MMA poll queries carry a league slug (`LeagueCatalog.pollQuery`). The **tennis** poll query is the slug-less per-day discovery query, so a failed tennis live poll also qualifies for the fallback (decision 4).
- **Discovery queries** in `LeagueCatalog.defaultQueries` (all `.header`, `leagueSlug == nil`): soccer, hockey, baseball and MMA (`.range`, one URL each), and tennis (`.perDay`, two URLs). Football and basketball have no discovery query. Live and full fetches go through the same `ESPNScheduleClient.fetch`.
- **Client.** `fetch` runs one task group over `queries × ScheduleRequestBuilder.urls`. A query goes into `failedQueries` if **any** of its URLs finally returned `games == nil`. `summarize` builds one `ScheduleQueryDiagnostic` per query. `load` retries, then decodes with `switch query.endpoint` (`.header` → `ESPNHeaderDecoder.decode(data)`, `.siteScoreboard` → `ESPNScoreboardDecoder.decode(data, sport:)`). That switch, `ScheduleRequestBuilder.url(for:dates:)`, `ScheduleRequestLabel.init?` and the app's `ScheduleDiagnosticsPresentation.endpointName` are the **only** exhaustive `ScheduleEndpoint` switches.
- **Builder mapping to reuse.** `ESPNGameBuilder` has:
  - `makeLeague(sport:slug:name:abbreviation:)`, where name falls back to the slug and abbreviation falls back to the name;
  - `makeGame(id:league:date:name:shortName:state:shortDetail:detail:competitors:broadcasts:)`, which requires an id, a parseable date and exactly two competitors, takes home/away from `homeAway` (or index 1 = home when every competitor lacks it), and falls back to "Away at Home" for the title;
  - `makeCompetitor`, which builds its short name from `name ?? shortDisplayName ?? abbreviation ?? displayName`, so a missing `team.shortName`/`name` is already tolerated;
  - `mergeDuplicates` (UFC rows);
  - `nonEmpty`.

  The header decoder's broadcast mapping (`makeBroadcast`) and tennis id rule (`eventID~competitionID`) are **private** to `ESPNHeaderDecoder`. The header competitor DTO is already flat (fields directly on the competitor).
- **Redaction.** `ScheduleRequestLabel.init?(url:query:)` validates the scheme (HTTPS), userinfo/port, the slug charset and the 8-digit (or 8-digit range) `dates`. It then switches exhaustively on the endpoint (exact host and path, single fields) and rebuilds canonical text. Unknown parameters (`groups`, `limit`) are dropped from the label, and duplicate required fields are rejected. The diagnostics presenter shows `queryName` as "Sport / All leagues" plus `endpointName` in report rows. Summary `queryFinished` log lines currently carry **no** endpoint name.
- **Controller probe facts (2026-11-22, accepted, not re-probed):**
  - Header soccer discovery returned 502 repeatedly (four in a row) while per-league header calls (`league=eng.1`) returned 200 in the same window. The failure is endpoint-specific.
  - `https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=<sport>&dates=<range>&limit=500` returned 200 for:
    - soccer: 423 events across 31 leagues, including `usa.usl.1` "USL Championship";
    - hockey: 79 events (nhl, college and pwhl);
    - MMA: 12 events (ufc);
    - tennis: 56 events. Multi-day ranges work here, unlike header tennis;
    - baseball: 0 events (offseason), returned as a valid empty envelope.
  - `limit=500` returned the full soccer slate 3/3 after one transient `2502 bad gateway`, which the existing retry absorbs.
  - The no-sport variant returns a curated top-events mix.
  - **Shape:**
    - `sports[].leagues[].events[]`, with exact league `slug` **and** `name` in the payload;
    - flat competitors: `id`, `displayName`, `abbreviation`, `location`, `color`, `alternateColor`, `logo`, `homeAway`, `score` (a string) and `winner`. There is no `team` nesting, no `shortName` and no `name`; `shortDisplayName` may be present;
    - a top-level `status` string plus a `fullStatus` object;
    - rich `broadcasts[]` (`name`, `shortName`, `callLetters`, `type`, `isNational`).

## Locked builder decisions (owner may amend at sign-off)

1. **Thresholds** are measured from `startDate`, the ESPN start, which for merged UFC rows is the earliest prelim. A game is live iff `status.state == .live` **and** `now < startDate + maximumAge(sport)`. At exactly the cutoff it is **not** live. A raw-live game with a future `startDate` stays live, and non-live states are never promoted.

   | Sport | Window | Why |
   |---|---|---|
   | soccer | **4 h** | 90 min plus halftime plus stoppage is about 2 h; extra time and penalties make it about 2 h 55 min. 4 h leaves about 1 h for delays. Accepted risk: a long USL/MLS lightning delay plus extra time can exceed it (owner item). |
   | basketball | **5 h** | NBA is about 2 h 15 min and college about 2 h. Multiple overtimes add about 15 min each, and there is room for delays. |
   | baseball | **6 h** | Pitch-clock games are about 2 h 40 min. Extra innings and rain delays (ESPN keeps them "in") need room. |
   | football | **6 h** | NFL is about 3 h 10 min and college about 3 h 30 min. Lightning delays can add 1–2 h. |
   | hockey | **6 h** | About 2 h 30 min, but playoff multi-overtime games have run past 5 h. |
   | tennis | **8 h** *(deviates from the proposed 6 h)* | A five-set match runs 5–6 h, and a match's listed time can be its court's session start ("followed by"), so it may begin hours later. A 6 h window would hide genuinely live late matches, the exact failure mode the spec rules out. |
   | MMA | **9 h** *(deviates from the proposed 8 h)* | A merged UFC card's start is the earliest prelim (about 6 pm ET). The main event often ends around 1–1:30 am, 7–7.5 h later. 8 h leaves about 30 min of margin; 9 h covers late cards and long main events. |

2. **Choke point.** `LiveGameValidity` is the only file with hour literals. `Game.isLive(at:)` delegates to it, and `Game.isLive` becomes `isLive(at: .now)`. Every existing view call site therefore inherits the guard with **no** per-view date plumbing. Pure code (feed, Search, the store's pure `pollLeagues`) passes its explicit `now`.

   **Accepted tolerance:** a screen that is already rendered re-evaluates on its next body update (any store publication, navigation, scene foreground, scroll), not exactly at the cutoff. Poll eligibility is exact on every 30 s tick, and an empty eligibility list issues no requests. No `TimelineView`/clock driver is added: the reported bug is a multi-day ghost, and an extra clock would touch about 20 views for minutes of precision.

3. **Frozen detail text.** An expired raw-live game keeps its cached scores (`showsScore` is unchanged). Its *live detail* (clock, "PEN", "2nd Half") is hidden through one helper, `Game.liveDetailText(at:abbreviated:)`, which returns `""` when expired. It is used by `CompactGameCard`, `GameHeaderView`, `MultiviewScoreOverlay` and `accessibilitySummary`. The game never becomes "Final" and never gets new copy.

4. **Fallback trigger.** After phase 1, a query qualifies if all of these hold:
   - its endpoint is `.header` and its `leagueSlug == nil`;
   - it is in `failedQueries`, meaning at least one URL finally failed;
   - its diagnostic outcome is not `.cancelled`.

   Header 429 and decode failures qualify too, because the fallback is a different endpoint, not a retry. Each qualifying query yields **exactly one** fallback query, `LeagueQuery(sport: q.sport, leagueSlug: nil, endpoint: .personalized, dates: .range)`, in phase-1 catalog order. Distinct discovery queries have distinct sports, so this is at most one request per sport. A tennis discovery with one or both days failed gives **one** range request, never a per-day pair. Explicit-league queries (`leagueSlug != nil`) and `.siteScoreboard` keep today's behaviour exactly. A personalized leg never triggers another fallback, and phase 2 never starts if the task is cancelled after phase 1. The same rule applies to live polls: only the tennis poll query is slug-less, so a failing tennis poll costs at most one extra URL (≤ 2 attempts) per 30 s tick, and never more.

5. **Request shape.** `ScheduleRequestBuilder` handles `.personalized` **before** the `.range`/`.perDay` expansion. It always returns exactly one URL, `https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport={sport}&dates={yesterday}-{day after tomorrow}&limit=500`, using the same range string and `limit` as the primary header range. It returns `[]` when `leagueSlug != nil`: a league-scoped personalized call is never built, and there is never a URL without `sport`. `.personalized` is never added to `LeagueCatalog`.

6. **Coverage.** Every original failed discovery stays in `failedQueries`, even when the fallback decodes a full slate. Fallback games are added to `games` and replace cached games with the same ID through the **unchanged** `mergingPartialResult`. Cached games that the fallback lacks stay, because failed coverage is retained. `attemptedQueryCount` stays the count of the original queries, and `isCompleteFailure` is unchanged.

   Consequences:
   - the "Some leagues couldn't load." banner can stay up during a useful recovery (honest, documented);
   - a sole failed query whose fallback is empty or also fails is still a complete failure, which keeps the cache.

   Games merge in phase-1 order, then phase-2 order, and the first ID wins, so a primary game (for example, from a tennis day that succeeded) beats the same ID from the fallback.

7. **League and game identity: payload only.**
   - The decoder keeps only `sports[]` entries whose `slug` equals the **requested** sport's raw value. A mismatched or missing sport slug is skipped, so a curated mix can never leak other sports into a soccer recovery.
   - Each league comes from `ESPNGameBuilder.makeLeague(sport:slug:name:abbreviation:)` with the payload's `slug`/`name`/`abbreviation`. A league without a slug is skipped, as in the header decoder. There is no lookup, table or skip counter.
   - Events go through `ESPNGameBuilder.makeGame` and then `mergeDuplicates`, so UFC rows merge as they do for the header.
   - Tennis: the id is `eventID~competitionID` (the same rule as the header). A tennis row **without** a non-empty `competitionId` is dropped, because a plain event id would collapse a tournament day's matches into one game.
   - Status: `state = fullStatus.type.state ?? status`, `shortDetail = fullStatus.type.shortDetail ?? summary`, `detail = fullStatus.type.detail ?? summary`. Missing values are empty, never invented.
   - Envelope: a missing, null or non-array `sports` throws `ESPNError.badResponse`, which becomes the `.decode` outcome. An empty `sports`, or leagues/events that are missing or empty (baseball offseason), is a **valid** empty result.

8. **Budget.** Primary: 13 URLs, at most 26 attempts. Fallback: at most 5 URLs (soccer, hockey, baseball, MMA, tennis), at most 10 attempts, so **≤ 36 attempts** per full refresh. The nominal timeout/backoff budget is 32 s + 32 s = 64 s across the two sequential phases. This is not a hard deadline, since URLSession's timeout is inactivity-based. Phase 2 starts only after phase 1 has fully completed, because it needs the failures.

## Review Focus

1. **Boundary and choke-point drift.** All consumers flip at exactly `startDate + window`. There are no hour literals outside `LiveGameValidity`, and no raw `case .live` treatment remains, except `showsScore` and the intentional raw-state test inside the policy. Owning tests (Task 1): `LiveGameValidityTests` (all 7 sports at cutoff −1 s / cutoff / +1 s), `frozenPenaltiesExpiresAtBoundary`, `freshFetchStillHealsExpiredGhost`, `expiredGameIsNotPollEligible`.
2. **Hiding a genuinely live long event.** Owning tests (Task 1): `mmaMainEventStillLiveSevenAndHalfHoursAfterPrelims`, `lateTennisMatchStillLiveSevenHoursAfterListedStart`, `futureStartRawLiveUnchanged`, `nonLiveStatesNeverPromoted`.
3. **Wrong wire identity from a multi-league body.** Two leagues in one body must keep their own exact slugs and names, `TeamKey.leagueID` must follow the row's league, flat competitors without `shortName`/`name` must be tolerated, tennis matches must not collapse, and foreign sports must not leak in. Owning tests (Task 2):
   - `mixedLeaguesKeepPayloadSlugsAndNames`
   - `flatCompetitorWithoutShortNameUsesShortDisplayName`
   - `statusPrefersFullStatusThenTopLevelString`
   - `richBroadcastsMapLikeHeader`
   - `tennisRangeKeepsCompositeIDsAndDropsRowsWithoutCompetition`
   - `foreignSportEntriesSkipped`
   - `offseasonEmptyEnvelopeIsValidMissingSportsThrows`
   - `headerDecoderUnchangedAfterBroadcastHoist`
4. **Coverage loss and request amplification.** The fallback must never evict cached games, never fan out, never recurse, never touch explicit-league queries and never outlive cancellation. Owning tests (Task 3):
   - `fallbackRetainsFailedCoverage`
   - `oneRequestPerFailedDiscovery`
   - `tennisPartialFailureGivesOneRangeRequest`
   - `fallbackFailureNeverRecurses`
   - `healthyOrExplicitQueriesNeverFallBack`
   - `cancelledPrimaryNeverStartsFallback`
   - `attemptBoundIsThirtySix`
   - `primaryWinsOverlappingID`
5. **Misleading or unsafe diagnostics.** The two legs must be distinguishable in summary mode. Spoofed personalized URLs, including the no-sport variant, must be rejected, and planted secrets must never be displayed. Owning tests: Task 3 `personalizedLabelRejectsSpoofs`, `personalizedLegDistinctInSummaryLog`, `personalizedSecretsNeverReachPresenter`; Task 4 preview fixtures.

## File / responsibility map

| Area | Task | Files |
|---|---|---|
| Live policy | 1 | create `SpotterKit/Sources/SpotterModels/LiveGameValidity.swift`; modify `SpotterModels/Game.swift`; create `SpotterKit/Tests/SpotterModelsTests/LiveGameValidityTests.swift`; modify `GameTests.swift` |
| Feed/Search consumers | 1 | modify `SpotterFeed/HomeFeedBuilder.swift`, `SpotterSearch/SearchEngine.swift`; tests `SpotterFeedTests/HomeFeedBuilderTests.swift` (+ ghost cases), `SpotterSearchTests/` ghost cases |
| App consumers | 1 | modify `Spotter/Stores/ScheduleStore.swift` (pure static `pollLeagues`), `Spotter/Features/Games/{Game+Display,CompactGameCard,GameHeaderView}.swift`, `Spotter/Features/Multiview/MultiviewScoreOverlay.swift`; create `SpotterTests/GhostGuardTests.swift`; adjust `MultiviewScoreOverlayTests`/`PlaybackScoreDemandTests` only if fixture dates require it |
| Personalized schema | 2 | create `SpotterKit/Sources/ESPNClient/ESPNPersonalizedDecoder.swift`, `DTO/{PersonalizedResponseDTO,PersonalizedEventDTO,PersonalizedCompetitorDTO}.swift`; modify `ESPNGameBuilder.swift` (add `makeBroadcast` and `tennisGameID`, hoisted verbatim), `ESPNHeaderDecoder.swift` (call the hoisted helpers, no behaviour change); create `SpotterKit/Tests/ESPNClientTests/ESPNPersonalizedDecoderTests.swift`, `Fixtures/{personalized-soccer-mixed,personalized-tennis-range,personalized-baseball-offseason,personalized-mma-card}.json`. **Not touched:** `ESPNScoreboardDecoder.swift`, `Scoreboard*DTO.swift` |
| Fallback routing, report, redaction | 3 | modify `ScheduleEndpoint` (+ `.personalized`), `ScheduleRequestBuilder`, `ScheduleRequestLabel`, `ESPNScheduleClient` (phase split + decode case); modify `Spotter/Features/Diagnostics/ScheduleDiagnosticsPresentation.swift`; create `SpotterKit/Tests/ESPNClientTests/DiscoveryFallbackTests.swift`, `SpotterKit/Tests/ESPNClientTests/PersonalizedLabelTests.swift`, `SpotterTests/DiscoveryFallbackStoreTests.swift`; extend `ScheduleRequestBuilderTests`. `ScheduleStore` is **not** modified (the `fetch` signature is unchanged) |
| Evidence | 4 | DEBUG `Spotter/Preview Content/GhostGuardPreviewData.swift`, previews in existing `GamesView`/`ScheduleDiagnosticsView` files under `#if DEBUG`; `SpotterTests/GhostGuardPreviewTests.swift`; `docs/superpowers/verification/2026-11-22-ghost-guard-discovery-fallback.md`; optional `docs/screenshots/ghost-guard/` |

**Task order:** run Task 2 (the decoder shape, the biggest wire risk) **first**. Task 1 is independent and can follow it or run in parallel. Task 3 depends on Task 2, and Task 4 depends on all of them. The tasks keep their numbers so that references stay stable.

## Verification recipes (referenced by every task; execution only)

**P — Package:** `swift test --package-path SpotterKit`. Exit 0, and new suites must report nonzero test counts. Run the **full suite before every commit touching SpotterKit**, even after a focused RED/GREEN run. Unit tests make no requests to live services.

**B — Fresh app build:** choose a new absolute `$SPOTTER_DERIVED_DATA` under `/private/var/folders/2x/yb1tc1yd18b04g_jn_2v1ggc0000gn/T/opencode/` for each task's verification, then:

```bash
export SPOTTER_DERIVED_DATA="$(mktemp -d /private/var/folders/2x/yb1tc1yd18b04g_jn_2v1ggc0000gn/T/opencode/spotter-ghost-guard.XXXXXX)"
xcodebuild -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -derivedDataPath "$SPOTTER_DERIVED_DATA" build
```

Require `** BUILD SUCCEEDED **` and no new warnings in Spotter, SpotterKit or SpotterTests. A build alone installs nothing. Record the absolute derived-data path and pass it explicitly to later shell-tool calls; exports do not persist between separate shell processes.

**A — Hosted tests and mirror:** use suite-level filters only, never a single Swift Testing function (which can silently run zero tests). Substitute the task's suite, e.g. `SpotterTests/GhostGuardTests`; omit the suite suffix to run all hosted tests. Run the following as one status-preserving shell block:

```bash
test_status=0
if xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -derivedDataPath "$SPOTTER_DERIVED_DATA" -parallel-testing-enabled NO -disable-concurrent-destination-testing -only-testing:SpotterTests/GhostGuardTests; then
  test_status=0
else
  test_status=$?
fi
mirror_status=0
xcrun simctl install E4622C39-E9F0-40EE-A185-74893B668F50 "$SPOTTER_DERIVED_DATA/Build/Products/Debug-iphonesimulator/Spotter.app" || mirror_status=$?
if [ "$test_status" -ne 0 ]; then exit "$test_status"; fi
exit "$mirror_status"
```

Require `** TEST SUCCEEDED **`, **actual nonzero counts** in the named suites, and mirror success. Tests run on the agent simulator only; never install or launch the test bundle on the owner's simulator. Mirror even after tests fail post-installation, and preserve the test's original nonzero status. A failed mirror is a blocker, not permission to erase, terminate, launch with demo arguments or switch destination. For combined/full verification, `SPOTTER_DERIVED_DATA="$SPOTTER_DERIVED_DATA" scripts/test.sh` already performs P, B and full A with these safeguards.

**S — Clean screenshots, agent only:** load `ios-simulator-skill`; its defaults do not override these repo safety rules. Build per B with fresh derived data. Run the commands separately, substituting that exact build path:

```bash
xcrun simctl boot 0F9489BB-B851-4084-BD4B-AD441DFB84C5
xcrun simctl terminate 0F9489BB-B851-4084-BD4B-AD441DFB84C5 io.github.emeraldpi.Spotter
xcrun simctl uninstall 0F9489BB-B851-4084-BD4B-AD441DFB84C5 io.github.emeraldpi.Spotter
xcrun simctl install 0F9489BB-B851-4084-BD4B-AD441DFB84C5 "$SPOTTER_DERIVED_DATA/Build/Products/Debug-iphonesimulator/Spotter.app"
xcrun simctl install E4622C39-E9F0-40EE-A185-74893B668F50 "$SPOTTER_DERIVED_DATA/Build/Products/Debug-iphonesimulator/Spotter.app"
xcrun simctl launch 0F9489BB-B851-4084-BD4B-AD441DFB84C5 io.github.emeraldpi.Spotter -SpotterDemoContent -SpotterInitialTab games
mkdir -p docs/screenshots/ghost-guard
xcrun simctl io 0F9489BB-B851-4084-BD4B-AD441DFB84C5 screenshot docs/screenshots/ghost-guard/games-control.png
```

"Already booted" and "app not installed/running" errors from boot, terminate or uninstall on the agent simulator are the only expected harmless errors. Wait **at least 4 s after launch** before capturing, and read every PNG. `idb ui tap/swipe` is broken here, so make no claims of automated taps. Repeat the clean install for each capture, and mirror the identical installed build to the owner's simulator. Never uninstall, terminate or erase the owner's iPhone/iPad, and never send demo arguments there. iPad, landscape and previews require approved preview access or owner checks; never use the owner's simulators as clean-install targets. This capture is a **baseline control**: no launch flag seeds ghost or fallback states, and Task 4 uses DEBUG previews for those.

**Release / pins:** build with the same explicit agent destination, a second fresh `$SPOTTER_RELEASE_DERIVED_DATA` and `-configuration Release`. Verify that both lockfiles' complete `(identity, location, version, revision)` tuples match:
- AetherEngine 7.70.0 / 3cfe848106482150209281c176ed72df5ac2674c
- FFmpegBuild 3.15.0 / d445e6daa180db73f12d47606a00c914f682e278
- LibDovi 2.2.0 / caff700968700467c089a3f38c8b4180620518b5
- SMBClient 0.3.1 / e636c2b2458930770932a36d311ec9d478575b90

Run `strings` on the Release `Spotter.app/Spotter` to confirm there is no `-SpotterPhase5Demo`, `-SpotterPlaybackDemo` or `-SpotterMultiviewDemo`, and require the existing parsers to return nil when compiled separately without `-D DEBUG`. Verify that all nine license resources are packaged and that one dynamic FFmpeg framework set and the engine's `PrivacyInfo.xcprivacy` remain. A Release build proves neither live endpoint coverage nor real-stream acceptance.

---

### Task 1: One live-validity policy behind `Game.isLive(at:)`

**Goal:** Expire live *treatment* (feed carryover, live-only filter, Featured partition, Search ranking and next game, poll eligibility, badges/tints/leases, live detail text) at a per-sport age ceiling, without touching stored games. A fresh fetch still heals normally.

**Interfaces:**
- `public enum LiveGameValidity { public static func maximumAge(for sport: Sport) -> Duration; public static func isLive(_ game: Game, at now: Date) -> Bool }`. `isLive` returns `game.status.state == .live && now < game.startDate + maximumAge`, with the table above and exhaustive `switch sport` (no `default`).
- `Game`: add `public func isLive(at now: Date) -> Bool` (delegates). Change `public var isLive: Bool` to `isLive(at: .now)`. Doc comment: "UI convenience; pure code must call `isLive(at:)`." Stored properties and Codable are unchanged.
- `HomeFeedBuilder.games`/`build`: every `isLive` becomes `isLive(at: now)` (they already receive `now`).
- `SearchEngine`: give `stateRank(_:now:)` and `isBetterNext(_:than:now:)` a `now`. `isNextGameEligible` uses `game.isLive(at: now)` for the live branch. An expired raw-live game ranks with `.unknown` (3) and is not next-eligible.
- `ScheduleStore`: `pollLeagues(now:)` becomes `static func pollLeagues(in games: [Game], now: Date) -> [League]` (internal, for hosted tests). Its live branch is `game.isLive(at: now)`. The scheduled −6 h…+15 min rule and the 30 s loop are unchanged.
- `Game+Display` (app): `func liveDetailText(at now: Date = .now, abbreviated: Bool) -> String` returns `""` when `status.state == .live && !isLive(at: now)`, otherwise `abbreviated ? status.shortDetail : status.detail`. `accessibilitySummary(at now: Date = .now)` puts expired raw-live in the final-style score branch, without "live" and without detail (the convenience property delegates). `CompactGameCard:45` and `GameHeaderView:25` use the helper. `MultiviewScoreOverlay.text(game:now: Date = .now, timeZone:locale:)` puts expired raw-live on the score line without detail. `showsScore` is unchanged.

- [x] **Step 1: Write failing package tests.**
  - `LiveGameValidityTests`: parameterize all 7 sports at cutoff −1 s, cutoff and cutoff +1 s with explicit fixed dates, and pin each `maximumAge` value (4/5/6/6/6/8/9 h). Also: `nonLiveStatesNeverPromoted` (scheduled/final/unknown at age 0), `futureStartRawLiveUnchanged` (start in 1 h, raw live, so live), `mmaMainEventStillLiveSevenAndHalfHoursAfterPrelims`, `lateTennisMatchStillLiveSevenHoursAfterListedStart`, and `evaluationDoesNotMutate` (JSON-encode before/after, equal bytes, `status.state == .live`).
  - `HomeFeedBuilderTests` plus `frozenPenaltiesExpiresAtBoundary`: soccer, kickoff 22:30 yesterday, raw live, shortDetail "PEN", fixed scores.
    - At kickoff + 4 h − 1 s it is in Today carryover, live-only and Featured.
    - At exactly kickoff + 4 h (02:30 today) it is absent from all three.
    - A same-day expired game stays in Today's league row (scores intact) but not in live-only or Featured.
  - `freshFetchStillHealsExpiredGhost`: `ScheduleMerge.mergingPartialResult` with a fresh `.final` copy of the same ID replaces it.
  - `SpotterSearchTests` ghost cases: an expired raw-live game is not chosen as a team's next game over a later scheduled game, and is not ranked as live.

  Critical assertion shape:
  ```swift
  let cutoff = game.startDate.addingTimeInterval(4 * 3600)
  #expect(game.isLive(at: cutoff.addingTimeInterval(-1)))
  #expect(!game.isLive(at: cutoff))
  #expect(game.status.state == .live) // interpretation only, cached state untouched
  ```
- [x] **Step 2: Write failing hosted tests** in `SpotterTests/GhostGuardTests`:
  - `expiredGameIsNotPollEligible`: `ScheduleStore.pollLeagues(in:now:)` drops the expired soccer league at the cutoff, keeps a valid MMA card at 7.5 h, and keeps the scheduled rule unchanged.
  - `expiredDetailHidden`: `liveDetailText`, `accessibilitySummary(at:)` and `MultiviewScoreOverlay.text(game:now:)` for the same expired game show cached scores and no "live"/"PEN".
  - `validLiveDetailUnchanged`: inside the window the strings are identical to today's output.

  These prove helpers, not rendering.
- [x] **Step 3: RED.** `swift test --package-path SpotterKit --filter 'LiveGameValidityTests|HomeFeedBuilderTests|SearchEngineTests|ScheduleMergeTests'`, then **B + A** (`GhostGuardTests`). Expect missing-API compile errors or semantic failures, with nonzero counts. Mirror the hosted RED build.
- [x] **Step 4: Implement.** Add the policy and delegation and update the consumers listed above. Audit with `grep -rn "isLive\|case .live\|== .live" Spotter SpotterKit/Sources`: the only raw-state matches left are inside `LiveGameValidity`, `showsScore`, `liveDetailText`'s expiry test, `SourcesStore.isLive` and the playback options. Existing tests with fixture-era raw-live games that call the `.isLive` convenience must switch to `isLive(at: fixtureNow)`. Never move fixtures to wall time.
- [x] **Step 5: Verify.** Focused suites, then **P + B + A** (`GhostGuardTests`, `ScheduleStoreTests`, `ScheduleLeaseTests`, `ScreenLiveLeaseTests`, `PlaybackScoreDemandTests`, `MultiviewScoreOverlayTests`, `SearchStoreTests`). Confirm by grep that no hour literal exists outside `LiveGameValidity.swift`.
- [x] **Step 6: AGENTS + commit.** Decision-log entry: the table and its reasons, the exclusive cutoff, the `isLive(at:)` choke point and `.now` convenience, re-evaluation on the next render (no clock driver), stored state/poll cadence unchanged, cached scores kept and live detail hidden. Gotcha: "pure code must call `Game.isLive(at:)`, never the `.now` convenience." Check this task's boxes. `git commit -m "fix(schedule): expire stale live treatment through one per-sport policy"`.

### Task 2: Personalized DTO and decoder (run first)

**Goal:** Turn a personalized scoreboard body for one sport into games, using the payload's exact league slugs and names and the existing `ESPNGameBuilder` mapping. Do not wire the endpoint yet. Do not touch `ESPNScoreboardDecoder`.

**Interfaces:**
- `PersonalizedResponseDTO: Decodable` has `let sports: LossyArray<SportDTO>?`, with nested `SportDTO { slug: String?; leagues: LossyArray<LeagueDTO>? }` and `LeagueDTO { slug, name, abbreviation: String?; events: LossyArray<PersonalizedEventDTO>? }`.
- `PersonalizedEventDTO: Decodable` has `id, competitionId: FlexibleString?`, `date, name, shortName, status, summary: String?`, `fullStatus: FullStatus?` (nested `FullStatus { type: StatusType? }`, `StatusType { state, shortDetail, detail: String? }`), `broadcasts: LossyArray<HeaderBroadcastDTO>?` (the identical rich broadcast shape; reused, not duplicated) and `competitors: LossyArray<PersonalizedCompetitorDTO>?`.
- `PersonalizedCompetitorDTO: Decodable` is flat. It has `id: FlexibleString?`; `homeAway, displayName, shortDisplayName, abbreviation, location, color, alternateColor, logo, logoDark: String?`; and `score: FlexibleString?`. All fields are optional. `winner` is not decoded because `Game` has no use for it. It has no `name`/`shortName` field, since the payload has none.
- `ESPNGameBuilder` gains two helpers, moved **verbatim** out of `ESPNHeaderDecoder`:
  - `static func makeBroadcast(_ dto: HeaderBroadcastDTO) -> Broadcast?`
  - `static func tennisGameID(eventID: String?, competitionID: String?) -> String?`, which returns `"\(event)~\(competition)"` or nil.

  `ESPNHeaderDecoder` calls both and keeps its plain-id fallback, so its behaviour is identical.
- `public enum ESPNPersonalizedDecoder { public static func decode(_ data: Data, sport: Sport) throws -> [Game] }` implements decision 7:
  - throw `ESPNError.badResponse` when the body does not decode or `sports` is nil;
  - skip sports whose slug ≠ `sport.rawValue`, and leagues without a slug;
  - use `makeLeague` from the payload fields;
  - competitors become `ESPNCompetitorFields` with `name: nil`;
  - for tennis, use `tennisGameID`, and drop the row when it returns nil;
  - finish with `mergeDuplicates`.

- [x] **Step 1: Hand-author the synthetic fixtures.** Use placeholder logo URLs on `example.invalid` and invented team names (no copied ESPN bodies):
  - `personalized-soccer-mixed.json`:
    - `usa.usl.1` "USL Championship", `eng.1` and `mex.1` leagues under one `soccer` sport entry, plus one league without a slug;
    - a second `hockey` sport entry, which must be ignored;
    - flat competitors listed away-first, scores as strings, `winner` present, no `name`/`shortName`, one with `shortDisplayName` and one without;
    - `pre`, `in`, `post` and an unknown state via `fullStatus.type.state`, plus one event with only the top-level `status` string and no `fullStatus`;
    - one event with rich broadcasts (TV national, Streaming), one with no broadcasts, and one single-competitor row, which must be dropped.
  - `personalized-tennis-range.json`: two days of rows under one tournament event id with distinct `competitionId`s, plus one row without `competitionId`.
  - `personalized-mma-card.json`: one UFC event id across three bout rows with different dates (earliest prelim first, main event last).
  - `personalized-baseball-offseason.json`: `{"sports":[{"slug":"baseball","leagues":[{"slug":"mlb","name":"MLB","events":[]}]}]}`.
  - Inline test bodies: `{}` (throws) and `{"sports":[]}` (empty).
- [x] **Step 2: Write failing tests** in `ESPNPersonalizedDecoderTests`:
  - `mixedLeaguesKeepPayloadSlugsAndNames`: three distinct `League` values with id `soccer/usa.usl.1` and the name "USL Championship" (etc.). Every competitor's `TeamKey.leagueID` equals its game's league id.
  - `flatCompetitorWithoutShortNameUsesShortDisplayName`: the short name comes from `shortDisplayName`, otherwise `abbreviation`. The display name, location, hex colours (without `#`), logo and score come through.
  - `statusPrefersFullStatusThenTopLevelString`: each `GameState` (unknown included), and the fallback from top-level `status`/`summary`. Details are empty when absent, never invented.
  - `richBroadcastsMapLikeHeader`: the medium, `isNational`, `callLetters` and order, compared with the header mapping of the same broadcast object.
  - `tennisRangeKeepsCompositeIDsAndDropsRowsWithoutCompetition`: two days give N distinct `eventID~competitionID` games. The row without a competition id is absent, with no merge.
  - `ufcRowsMergeToMainEventWithEarliestStart`.
  - `foreignSportEntriesSkipped`: a soccer decode contains no hockey games.
  - `offseasonEmptyEnvelopeIsValidMissingSportsThrows`: the baseball fixture and `{"sports":[]}` give `[]`, and `{}`/non-JSON throw `badResponse`.
  - `headerDecoderUnchangedAfterBroadcastHoist`: the existing `ESPNHeaderDecoderTests` suite reruns green with no edits. This is a suite-run check, not a new test body.
- [x] **Step 3: RED.** `swift test --package-path SpotterKit --filter ESPNPersonalizedDecoderTests`. Expect missing-type compile errors, never a zero-test pass.
- [x] **Step 4: GREEN.**
  - Implement the three DTO files and the decoder.
  - Hoist `makeBroadcast`/`tennisGameID` into `ESPNGameBuilder` and point `ESPNHeaderDecoder` at them.
  - Rerun the focused suite plus `ESPNHeaderDecoderTests` and `ESPNScoreboardDecoderTests`. Both existing suites must be unmodified and green.
  - `git diff --stat` must show no change to `ESPNScoreboardDecoder.swift` or `Scoreboard*DTO.swift`.
- [x] **Step 5: Verify + commit.** Run **P** (package-only task; B/A not required). AGENTS gotcha:
  - the personalized envelope `sports[].leagues[].events[]`, with slugs and names taken from the payload;
  - flat competitors without `shortName`/`name`;
  - a top-level `status` string plus `fullStatus`;
  - "never call it without `sport=`";
  - the tennis rows that lack a competition id are dropped;
  - `ESPNScoreboardDecoder` stays single-league.

  `git commit -m "feat(espn): decode personalized scoreboard with payload league identity"`.

### Task 3: One personalized fallback per failed discovery, report and redaction

**Goal:** Wire Task 2's decoder into `fetch` as one bounded second phase. Keep merge, banner and retry semantics, and show each leg in Diagnostics without leaking anything.

**Interfaces:**
- `ScheduleEndpoint.personalized`, with the doc comment `site.api.espn.com/apis/personalized/v2/scoreboard/header (fallback only; always with sport)`.
- `ScheduleRequestBuilder.urls(for:)` follows decision 5. The `.personalized` branch comes first, so `.perDay` can never produce two personalized URLs.
- `ScheduleRequestLabel` `.personalized` branch, which reuses the existing shared checks (HTTPS, no userinfo or port):
  - require host `site.api.espn.com`, path exactly `/apis/personalized/v2/scoreboard/header`, `query.leagueSlug == nil` and **no** `league` item;
  - require a single `sport` equal to `query.sport.rawValue` (a missing `sport` is rejected, which covers the curated no-sport variant), a single valid `dates` (8 digits or an 8-digit range) and a single `limit` that is 1–3 ASCII digits;
  - canonical text is `site.api.espn.com/apis/personalized/v2/scoreboard/header?sport={s}&dates={d}&limit={n}`;
  - duplicates of any of the three fields are rejected, and other unknown items are dropped from the label (as for the header today).
- `ESPNScheduleClient.fetch` keeps its signature:
  - Extract the existing task-group body into a private `runPhase(_ queries:, plans:, …) async -> (loads: [Key: URLLoad], diagnostics: [ScheduleQueryDiagnostic?])`, with identical behaviour.
  - Phase 1 is the given queries. If `!Task.isCancelled`, build the fallback queries per decision 4 from the phase-1 failures and diagnostics, and run phase 2 through `runPhase` with the same `load`, sink and clocks.
  - `load`'s decode switch adds `case .personalized: games = try ESPNPersonalizedDecoder.decode(data, sport: query.sport)`.
  - Merging follows decision 6. `failedQueries` and `attemptedQueryCount` come from phase 1 **only**.
  - The report is phase-1 diagnostics, then phase-2 diagnostics, and its `duration` spans both phases. Events go through the existing sink unchanged, so the store's generation guards apply as-is.
- `ScheduleQueryDiagnostic`, `ScheduleFetchResult` and `ScheduleStore` are unchanged.
- Presenter:
  - `endpointName(.personalized)` is **"Personalized fallback"**. Rows already show the endpoint name.
  - The `.queryFinished` log line inserts `endpointName` after `queryName` **only** when the endpoint is `.personalized`, so the two "Soccer / All leagues" lines differ in summary mode. Existing header/scoreboard lines stay byte-identical.
  - Attempt and retry lines already include the redacted label.

- [x] **Step 1: Write failing package tests** in `DiscoveryFallbackTests`, `PersonalizedLabelTests` and `ScheduleRequestBuilderTests`, using `ScriptedScheduleLoader` + `ScheduleTestClock` and the Task 2 fixtures:
  - Builder:
    - `personalizedURLIsOneRange`: soccer and tennis (`.perDay`) each give exactly one URL with `sport`, the −1…+2 range and `limit=500`;
    - `personalizedWithSlugBuildsNothing`.
  - `oneRequestPerFailedDiscovery`: soccer header returns 502 twice (retry used), then exactly one personalized soccer URL is requested and its games are in `result.games`.
  - `allFiveDiscoveriesFailGiveFiveFallbacks`: in catalog order, with explicit queries untouched.
  - `tennisPartialFailureGivesOneRangeRequest`: today's tennis day succeeds and tomorrow's day returns 502 ×2. That gives one personalized tennis URL, and the primary day's games win overlapping IDs (`primaryWinsOverlappingID`).
  - `header429AndDecodeStillFallBack`.
  - `fallbackFailureNeverRecurses`: the personalized leg returns 502 twice (2 attempts), and on separate runs 429 once and a decode failure, each with 1 attempt and no further URL.
  - `healthyOrExplicitQueriesNeverFallBack`: failed `nfl`, failed college-football `.siteScoreboard` and healthy discovery queries make zero personalized requests.
  - `cancelledPrimaryNeverStartsFallback`: cancelled during the retry delay, so zero personalized requests.
  - `attemptBoundIsThirtySix`: every URL returns 5xx, so the request count is ≤ 36 and equals 26 + 10.
  - `fallbackRetainsFailedCoverage`: through `mergingPartialResult`, fallback IDs replace cached ones, and cached soccer games absent from the fallback stay.
  - `soleFailureWithEmptyFallbackIsCompleteFailure` (baseball offseason fixture).
  - `failedQueriesAndAttemptedCountExcludeFallback`.
  - `reportListsFallbackAfterPrimary`: there are 11 + N rows, the fallback rows have endpoint `.personalized`, `requestCount` 1, and the decoded `gameCount`.
  - `personalizedLabelRejectsSpoofs`: foreign host, `site.api.espn.com.evil`, `site.web.api.espn.com`, http, userinfo, port, other or extra path segments, a missing `sport` (curated variant), a mismatched sport, duplicate `sport`/`dates`/`limit`, any `league` item, a non-digit or 4+ digit `limit`, and malformed dates.
  - `personalizedLabelDropsExtraParameters`.
- [x] **Step 2: Write failing hosted tests** in `DiscoveryFallbackStoreTests`. Use an offline scripted loader through the existing `ScheduleStore` test init (as `ScheduleDiagnosticsTests` does), with no real services:
  - `fallbackGamesPublishOnFullRefresh`: a cached soccer game is replaced by its fallback copy, and a cached game absent from the fallback stays.
  - `bannerUnchangedAfterRecovery`: `refreshProblem` is still "Some leagues couldn't load." and the games are updated.
  - `personalizedLegDistinctInSummaryLog`: with verbose off, the two `queryFinished` lines differ and the second contains "Personalized fallback".
  - `personalizedSecretsNeverReachPresenter`: plant hostile values the same way as the existing diagnostics secrecy test (read it first, and reuse its seeding approach rather than inventing a new client seam). The values are userinfo, token parameters and extra path segments on personalized-shaped URLs, sent through the real label → store sink → presenter path. The label is unavailable or the parameter is dropped, and no planted string appears in any row or log line.
  - Existing stale/cancelled report regressions still pass.
- [x] **Step 3: RED.** `swift test --package-path SpotterKit --filter 'DiscoveryFallbackTests|PersonalizedLabelTests|ScheduleRequestBuilderTests|ScheduleFetchDiagnosticsTests'`, then **B + A** (`DiscoveryFallbackStoreTests`). Expect nonzero counts and real failures. Mirror the hosted RED build.
- [x] **Step 4: Implement** exactly the interfaces above. Do not change `ScheduleMerge`, `ScheduleRefreshOutcome`, `LeagueCatalog`, the retry constants, `request(_:loader:)` or `ScheduleStore`.
- [x] **Step 5: Verify.** Focused suites, then **P + B + A** (`DiscoveryFallbackStoreTests`, `ScheduleDiagnosticsTests`, `ScheduleDiagnosticsPresentationTests`, `ScheduleStoreTests`, `ScheduleLeaseTests`). The existing `ESPNRetryTests`, `ESPNScheduleClientTests`, `ScheduleMergeTests` and label tests stay green **unmodified**. A test that expects an exact request count for a failed discovery may need its expectation raised by the fallback URL; record any such edit in the commit body.
- [x] **Step 6: AGENTS + commit.** Decision-log entry:
  - the trigger scope (failed slug-less header query, not cancelled, one personalized range URL per query, no recursion, explicit-league queries unchanged, and the tennis live poll included);
  - the URL shape, and that the no-sport variant is never used;
  - retained failed coverage and the banner consequence;
  - original-query accounting and primary-wins merge order;
  - payload-only league identity;
  - the ≤ 36 attempts / ~64 s nominal budget;
  - the personalized label rules;
  - retry/privacy unchanged.

  Update the ESPN-requests gotcha with the personalized endpoint facts (all five sports verified, tennis ranges work there, `limit=500`).

  `git commit -m "fix(espn): fall back to one personalized request per failed discovery"`.

### Task 4: Evidence, previews, Release safety and records

**Goal:** Show the ghost boundary and the fallback legs without live ESPN/IPTV traffic or risk to the owner's data, and record what is and is not proven.

**Interfaces:**
- DEBUG `GhostGuardPreviewData` (fixed dates, nil logo URLs, offline loaders) supplies:
  - the **same** frozen-penalties soccer `Game`, viewed at 4 h − 1 s, at exactly 4 h and 3 days later;
  - a 7.5 h-old raw-live UFC card;
  - three diagnostics reports/events:
    - soccer discovery failed and the personalized fallback recovered N games;
    - the personalized fallback returned an empty slate (baseball offseason);
    - both legs failed (502 ×2, then a decode failure).
- Named `#Preview`s inside `#if DEBUG`:
  - "Ghost guard – before cutoff", "Ghost guard – at cutoff", "Ghost guard – long MMA card". These are GamesView seeded with `ScheduleStore(previewGames:)`; the factory builds games relative to `Date.now` so the boundary is reproducible.
  - "Diagnostics – fallback recovered", "Diagnostics – fallback empty", "Diagnostics – both legs failed", via the existing `seedDiagnosticsForPreview`.

  No new launch flag or production setter.

- [x] **Step 1: Write failing tests** in `GhostGuardPreviewTests`:
  - `ghostPreviewBoundary`: the factory's games yield feed membership before the cutoff and none at or after it, and their encodings are unchanged.
  - `fallbackPreviewRowsAndSummaryLines`: the presenter's strings contain "Personalized fallback" and the recovered game count, and the primary and fallback summary lines differ.
  - `previewFactoriesUseNoLiveServices`: a trapping loader and nil logos.

  These test factories, not rendering.
- [x] **Step 2: RED → GREEN.** **B + A** (`GhostGuardPreviewTests`) RED, then add the factory and previews, then GREEN with nonzero counts. Every Preview Content reference sits inside `#if DEBUG` (Release-only compile break gotcha).
- [x] **Step 3: Full verification.** Fresh **P**, B and full A via `scripts/test.sh`, then the fresh **Release / pins** recipe. Record exit codes, suite counts, both derived-data paths, the lockfile tuple comparison, negative demo strings, the nine license resources, the single FFmpeg set and PrivacyInfo.
- [x] **Step 4: Visual evidence.** Render the six named previews in light, dark and large text if the owner has approved Xcode MCP preview access. Otherwise list them as owner checks. Optionally capture the **S** baseline `games-control.png` (control only). Check:
  - expired: no badge, no carryover, no "PEN" detail, scores visible;
  - before the cutoff and the MMA card: live badge present;
  - Diagnostics: both legs are readable and distinguishable at large text.

  Never claim taps or rendering that didn't happen.
- [x] **Step 5: Records.** Write `docs/superpowers/verification/2026-11-22-ghost-guard-discovery-fallback.md`, separating:
  - (a) the controller probe facts above, cited as accepted and not re-probed;
  - (b) synthetic test assertions with counts;
  - (c) images actually inspected;
  - (d) pending real-world checks:
    - an owner check during a real discovery outage;
    - whether real personalized tennis rows carry `competitionId` (otherwise the tennis fallback yields zero games, which the report shows honestly);
    - the real offseason envelope shape;
    - the lightning-delay soccer edge;
    - stale-render tolerance on a long-open screen.

  Update AGENTS.md with a pointer to the verification doc and any new gotchas. Leave the Status table's phase rows and the Phase 5 pending items untouched. Check every box in this plan.
- [x] **Step 6: Commit.** `git commit -m "test(schedule): record ghost guard and discovery fallback evidence"`.

## Self-review

- **Spec coverage.**
  - Ghost guard: a per-sport window behind one choke point consumed by carryover, poll eligibility, badges/leases (via the convenience), Search and detail text (Task 1). Stored state is untouched, and healing goes through the normal merge (`freshFetchStillHealsExpiredGhost`).
  - Discovery fallback: the personalized endpoint, with one request per failed discovery query for all five discovery sports, and `limit=500` and a range like the primary (Task 3, decisions 4–5).
  - A small dedicated DTO reuses the `ESPNGameBuilder` mapping, with slugs and names from the payload. There are no mapping tables, cache lookups or invented identities (Task 2, decision 7).
  - Fallback legs appear as ordinary Diagnostics rows, and the redaction boundary extends to the validated personalized path (Task 3).
  - The no-sport variant is excluded by both the builder and the label. Explicit-league queries are unchanged.
  - Non-goals held: no stored-state rewrite, banner, cadence, static table, dependency or persistence change.
- **Step scan.** Every task has named RED tests, a focused run, P/B/A where app code changes, an AGENTS owner and one conventional commit. No step touches live services. The probe facts are accepted ground truth, so there is no evidence gate.
- **Type consistency.**
  - `Game.isLive(at:)` and `LiveGameValidity.maximumAge(for:)` (Task 1) are used by Tasks 1 and 4.
  - `ESPNPersonalizedDecoder.decode(_:sport:) -> [Game]` (Task 2) is called only from `load` in Task 3, with the same signature shape as `ESPNScoreboardDecoder.decode(_:sport:)`.
  - `ScheduleEndpoint.personalized` is added in Task 3 and handled in all four exhaustive switches (builder, label, `load`, presenter).
  - `HeaderBroadcastDTO` is shared by the header and personalized event DTOs, and `ESPNGameBuilder.makeBroadcast(_:)` accepts it.
  - `ScheduleQueryDiagnostic`, `ScheduleFetchResult` and the `fetch` signature are unchanged, so `ScheduleStore` needs no edit.
- **Review Focus.** All five risks have owning tests in named suites.
- **Proportion.** Four reviewer-sized tasks. Task 2 is package-only (four small files, a verbatim hoist, fixtures) and runs first, retiring the wire-shape risk. Task 1 is a policy plus mechanical delegation without a UI clock. Task 3 is wiring that reuses the retry worker, the merge and the store. Task 4 is evidence only.
- **Remnant check.** This plan contains no CDN core route, no `knownLeagues`, no unknown/invalid skip counts, no cached-league resolution and no per-league or per-day fan-out.
