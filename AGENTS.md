# AGENTS.md — Spotter

Guide for every agent (and human) working in this repo. Read it fully before changing anything.

## What Spotter is

A free, open-source iPhone/iPad app (tvOS later) that lists sports games on **today and tomorrow** from ESPN's unofficial API, matches each game to the user's own IPTV channels (M3U or Xtream Codes, XMLTV guides) by **Broadcast network**, **Guide listing**, or **Channel name**, and plays streams with **AetherEngine**, including a 4-tile **Multiview**.

- Design (source of truth): `docs/superpowers/specs/2026-11-17-spotter-design.md`
- Roadmap (phases): `docs/superpowers/plans/2026-11-17-spotter-roadmap.md`
- Current phase plan: see **Status** below.

## Status

| Phase | Plan | State |
|---|---|---|
| 1 Foundation + Schedule | `docs/superpowers/plans/2026-11-17-phase-1-foundation-schedule.md` | Done |
| 2 IPTV Sources | `docs/superpowers/plans/2026-11-18-phase-2-iptv-sources.md` | Done |
| 3 Matching + Game page | `docs/superpowers/plans/2026-11-19-phase-3-matching-game-page.md` | Done |
| 4 Playback + Multiview | `docs/superpowers/plans/2026-11-20-phase-4-playback-multiview.md` | Done |
| 5 Search, Settings, About | `docs/superpowers/plans/2026-11-21-phase-5-search-settings-about.md` | In progress (Task 5 of 11 landed, reviewed clean) |
| 6 Hardening + release readiness | to be written at start of phase | — |
| 7 tvOS | needs its own design pass | — |

Update this table (and the plan checkboxes) as tasks land. Record notable decisions and gotchas in **Decision log** / **Gotchas** below in the same commit that introduces them.

## Hard rules

1. **No Rivulet code.** Rivulet (`github.com/l984-451/Rivulet`) is PolyForm Noncommercial; Spotter is GPL-3.0. You may *read* Rivulet to understand an approach. Never copy, paste, or closely paraphrase its code, and never open it side by side while writing the equivalent file. Write from the spec and Apple/AetherEngine docs.
2. **AetherEngine from its docs only.** Integrate from `docs/api.md` in the AetherEngine repo. Do not copy its `Examples/`. Product `AetherEngine` only; no `AetherEngineSMB`; no optional traits. Keep FFmpeg frameworks dynamically linked. If you ever patch the engine, those changes must be published under LGPL.
3. **No data leaves the device** except requests to ESPN, the user's IPTV/EPG servers, ESPN logo URLs, and channel logo URLs listed in the user's playlists (loaded through the private no-cache loader, memory-only). No analytics, no crash SDKs, no backend.
4. **Secrets in Keychain only** (Xtream passwords, credential-bearing URLs). Never log them; redact in errors.
5. **No new third-party dependencies** without asking the project owner.
6. **Out of scope forever:** Xtream VOD/series, DVR/recording/catch-up, full EPG grid guide. Don't add hooks for them.
7. **Shared code stays platform-neutral.** Nothing in `SpotterKit` imports UIKit (tvOS reuses it).

## Layout

```
Spotter.xcodeproj         iOS app project (file-system-synchronized groups — add files on disk, not in pbxproj)
Spotter/                  iOS/iPadOS SwiftUI app target
SpotterKit/               local Swift package: SpotterModels, ESPNClient, IPTVKit, Matching, Storage, Playback
SpotterKit/Tests/         Swift Testing suites + Fixtures/ (recorded ESPN JSON, M3U, Xtream JSON, XMLTV)
docs/superpowers/         specs/ and plans/
scripts/                  build/test helpers
```

## Commands

```bash
# Package unit tests (fast, no simulator) — run before every commit touching SpotterKit
swift test --package-path SpotterKit

# Build the app for the simulator
xcodebuild -project Spotter.xcodeproj -scheme Spotter \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

# Or both, as CI does:
scripts/test.sh
```

Toolchain: Xcode 27.2, Swift 6.4, Swift 6 language mode, strict concurrency. Deployment target iOS 26.0.

## Code conventions

Follow the repo-level Swift/SwiftUI guide (Senior iOS Engineer rules: `@Observable` + `@MainActor` stores, `@State`/`@Environment` injection, async/await, `foregroundStyle`, `clipShape(.rect(cornerRadius:))`, `Tab` API, `navigationDestination(for:)`, FormatStyle not Formatters, Dynamic Type, no `GeometryReader` when a modern alternative works, no `AnyView`, no GCD, `Task.sleep(for:)`, `localizedStandardContains` for user filtering). Additionally:

- One type per file; folders by feature (`Spotter/Features/Games/…`, `Spotter/Features/Sources/…`).
- Views are small structs; no computed-property sub-views.
- Decoding of ESPN/Xtream JSON is tolerant: optional fields, unknown enum cases map to `.unknown`, numbers-as-strings accepted.
- Tests use Swift Testing (`@Test`, `#expect`) with fixtures; **no live network in unit tests**.
- Commit after each task with a conventional message (`feat:`, `fix:`, `test:`, `docs:`, `chore:`).

## Agent workflow (Superpowers)

- New feature/behavior → `brainstorming` → spec → `writing-plans` → `subagent-driven-development`.
- Bugs → `systematic-debugging`. Before claiming done → `verification-before-completion`.
- Each phase gets its own plan file, written at the start of that phase from what earlier phases actually produced.

**Model assignments**
| Role | Model |
|---|---|
| Coding subagents | `claude-agent/sonnet` (Sonnet 5.5) |
| Research subagents | `opencode-go/muse-spark-1.3-contributor` |
| Reviewer subagents | `openai/gpt-6-luna#max` (max reasoning) |
| Adversarial plan review (every phase plan, before showing it to the owner) | `opencode-go/gemini-4-argon` |

**Phase 4 owner override:** `opencode-go/deepseek-v4.1-flash#max` is the adversarial plan gate; `docs/superpowers/plans/2026-11-20-phase-4-playback-multiview-REVIEW.md` satisfies that gate (APPROVE WITH CHANGES). Amend the plan per that review/owner decisions, then **wait for owner sign-off on the amended plan before implementation**; do not commission another adversarial review. Coding/implementation-review assignments above are unchanged. Audio switching in Phase 4 is **volume-only with a stable primary** (the earlier "primary follows audible" override was reverted; see Decision log).

Relevant skills for this project: `swiftui-patterns`, `swiftui-liquid-glass`, `swiftui-navigation`, `swiftui-layout-components`, `swift-concurrency`, `swift-codable`, `swift-testing`, `ios-networking`, `swift-security`, `ios-accessibility`, `ios-simulator-skill`, `app-store-review` (phase 6).

## Decision log

- 2026-11-17 — License GPL-3.0 (v3 only) + App Store/DRM exception, adapted from Sodalite. Clean-room implementation (no Rivulet code).
- 2026-11-17 — Architecture: Xcode project + local package `SpotterKit`; iPhone/iPad first, tvOS second.
- 2026-11-17 — Small persistent data (favorites, hidden leagues, league order, sources, overrides) stored as Codable JSON files via `JSONFileStore` actor (not SwiftData) — keeps `SpotterKit` testable without an app.
- 2026-11-17 — v1 sport coverage: team sports + head-to-head individual sports (tennis, MMA). Racing and golf (many competitors) are deferred.
- 2026-11-18 — Search tab uses `Tab(value:role: .search)` with `.searchable` scoped inside the search tab's NavigationStack (on the TabView it leaks the field onto every tab) plus `.tabViewSearchActivation(.searchTabSelection)`; renders as a detached trailing glass button on iOS 27.2. Games header uses `.toolbarTitleDisplayMode(.inlineLarge)` with the Today/Tomorrow segmented picker in a `.topBarTrailing` toolbar item; on iPad the title isn't shown in-page (tab bar at top) — owner confirmed 2026-11-18.
- 2026-11-19 — Secrets model: Xtream passwords and credential-bearing URLs live in Keychain generic passwords (service `io.github.emeraldpi.Spotter.secrets`, `AfterFirstUnlockThisDeviceOnly`). The channel cache is AES-GCM encrypted with a per-install key supplied by a single `CacheKeyProvider`. `sources.json` holds no secrets. No URLCache/cookies for source traffic.
- 2026-11-19 — M3U playlists are streamed (`HTTPDataLoading.bytes(for:)` → `M3UParser.parse(bytes:)`) and never touch disk; only guides (no credentials) use the work directory, which `SourceLoader.init` sweeps. The guide cache is encrypted (`guide.bin`; a legacy plaintext `guide.json` is deleted). Deleting a source records it in `sources.json` `pendingDeletions` until secrets/cache cleanup succeeds; `start()` retries. `ChannelLoad.guideURLs` holds only provider-discovered guide URLs; the user's override is applied at fetch time. VOD groups skipped (normalized group equals/starts with: vod, movie(s), film(s), series, tv series, tv shows, box set(s)).
- 2026-11-19 — Guide window is [now−6h, start of the day after tomorrow). Refresh policy: channels 24 h, guides 4 h.
- 2026-11-19 — Source order = priority (owner choice).
- 2026-11-19 — Phase 3 matching (owner choices): an undated event channel ("PPV 3: Lakers @ Celtics") goes only to the earliest non-final game of that team pair; local affiliates of ABC/CBS/NBC/FOX/CW match with a number or a place after the network name ("ABC New York", "ABC 7 New York"), never sub-brands ("FOX News", "CBS Sports").
- 2026-11-19 — Plain HTTP is allowed app-wide via a partial `Spotter/Info.plist` (ATS exception); TLS is never weakened and self-signed HTTPS is unsupported. gzip uses system zlib.
- 2026-11-20 — Phase 3 matching keys: a network key is an alias key from `SpotterKit/Sources/Matching/Resources/network-aliases.json`, else `name:<normalized broadcast name>`. Regional networks are deliberately not in the table. Guide programmes are keyed per source `(sourceID, guideChannelID)`; a dangling guide ID is treated as unlinked (GuideIndex).
- 2026-11-20 — Phase 3 scoring: broadcast 100/90/80/70. Guide/name base 100, −20 abbreviation-only, +15 supporting league/sport word, guide +10 live, −60 replay words, time penalty −min(30, Δmin/8) (MMA/tennis Δ measured outside [start, start+3h]). College teams are never matched by bare mascot; soccer never by mascot.
- 2026-11-20 — Phase 3 lifecycle: exclusions are pruned after 7 days; rematch on games/content/override change and every 5 minutes; a populated stream list stays visible during a rematch. Demo mode loads ESPN logos but makes no schedule/IPTV requests.
- 2026-11-20 — Channel logos (owner choice): any `tvg-logo` URL a playlist lists may load, but only through `ChannelLogoCache` (private `URLSessionLoader`: ephemeral, no URLCache/cookies; memory-only, ≤ 300 entries, ≤ 1 MB, http/https only, failures remembered per session). Never `AsyncImage` for channel logos.
- 2026-11-20 — Tennis game ids are `eventID~competitionID` (one game per match); legacy tennis exclusions/pins keyed by event id are not migrated (pre-release; they expire). `ScheduleMerge` drops a cached plain-event-id entry once composite ids for it arrive.
- 2026-11-20 — Playlist load progress (spec `docs/superpowers/specs/2026-11-20-playlist-progress-design.md`): phases connecting → downloading → saving; ≤ 10 updates/s (`ProgressThrottle`); channel counts are exact (Xtream counted while streaming); M3U shows a byte percent when the size is known, otherwise the previous channel count drives a bar capped at 99 %; playlist timeout 300 s; one retry after 2 s when an Xtream panel answers 2xx with an unreadable body (throttle); transport/non-2xx errors are never retried; streams are cancelled on every early exit. Progress callbacks run on the loading task and must only hop to the main actor. Store progress is token-guarded (check token / refresh token), and tokens are taken or invalidated before any await. The "Use Xtream" suggestion for `get.php` export URLs is never automatic; credentials are form-decoded like PHP `$_GET` (raw `+` = space) and duplicate username/password keys give no suggestion. `XtreamServer.normalize` keeps IPv6 hosts single-bracketed.
- 2026-11-21 — Phase 5 plan approved (adversarial gate `opencode-go/gemini-4-argon`, `…-REVIEW.md`, APPROVE WITH CHANGES; amended, owner sign-off): Approach A (pure `SpotterSearch`/`SpotterAbout` package targets, thin SwiftUI), appearance default **system** with dark/light persisted, editable channel/guide intervals 1…168/1…24 h step 1 h (defaults 24/4, no background timer, fixed schedule/match polling), search 250 ms debounce with 20/30/50 caps and one-candidate channel playback, unknown league IDs preserved with raw-ID fallback. Planner `openai/gpt-6.1-sol#max` per owner instruction; execution reviewers/coders per standing assignments.
- 2026-11-21 — Phase 5 Task 1 (preferences migration): `Preferences` decodes tolerantly — missing legacy collections default to empty (legacy arrays never reordered/normalized), `appearance` defaults to `.system` (unknown/null/wrong-typed → `.system`), `refreshIntervals` defaults to channels 24 h / guide 4 h. `SourceRefreshIntervals` validates each field independently in both `init` and `init(from:)` (channels 1…168, guide 1…24; out-of-range, missing or wrong-typed → that field's own default, never clamped, sibling preserved). Same `preferences.json`, no schema version.
- 2026-11-21 — Phase 5 Task 2 (search core): `SpotterSearch` caps results at 20 teams / 30 games / 50 channels with per-section `hasMore…` flags. Four-tier ranking (1 exact primary name, 2 whole-query contains, 3 every query token equals/prefixes a candidate token across non-group fields — `vs`/`v`/`at` dropped only when ≥2 other tokens remain, 4 channels needing group text), then source priority + playlist order (channels), live→scheduled→final→unknown + `(startDate, id)` (games), name + `(leagueID, teamID)` (teams). Channel IDs dedupe first-occurrence-wins; channel search keeps four ≤50-entry tier buffers plus a hit count (never sorts all hits). Tier 1 also compares case/diacritic-folded text, since `localizedStandardCompare` orders case variants apart. Schedule and channel workers are independent and the `…OffMain` entry points are `@concurrent` (cancellation polled every 256 channels and between sections). Scale tests prove bounded correctness, not UI latency.
- 2026-11-21 — Phase 5 Task 3 (refresh interval edits): `SourceRefreshPolicy.needsChannels/needsGuide` take `intervals:` (default 24 h/4 h; the static `channelsMaxAge`/`guideMaxAge` are documented defaults only). `SourcesStore` reads the live `refreshIntervals` closure (backed by the one shared `PreferencesStore`) at every non-forced admission in `startRefresh` and at both the channel and guide decisions in `runRefresh`, so an edit made while channel work is in flight is honoured at the guide decision; the newer-channels-than-guide rule is unchanged. `refreshIntervalsDidChange(in:)` reevaluates only when `.active` and `hasLoaded` (a background/pre-start edit just waits for the next launch/foreground trigger), is non-forced, latest-value coalesced (concurrent edits fold into one more `refreshIfNeeded` pass) and never cancels or restarts an in-flight refresh. No periodic IPTV timer; manual force ignores ages; `ScheduleStore` (foreground 300 s, live poll 30 s) and the 5-minute rematch cadence (`MatchingDriver.rematchInterval`, not `MatchStore`) are fixed and unaffected.
- 2026-11-21 — Phase 5 Task 4 (license bundle): `SpotterAbout` (no dependencies, `.process("Resources/Licenses")`) bundles nine byte-pinned texts (SHA-256 asserted in `LicenseBundleTests`; provenance in `LICENSE-PROVENANCE.md`) copied from the locked SPM checkouts (AetherEngine 3cfe848, FFmpegBuild d445e6d, LibDovi caff700). GPL-3.0.txt = root `LICENSE` from line 46 byte-preserved; Anime4K.MIT.txt = shader-file notice lines 8-29 de-`///`d, no shader code. Obligations: engine LGPL-3.0+exception, FFmpeg LGPL-2.1+component texts (libzvbi shows LGPL-2.1 and MIT ure), quietvoid libdovi MIT notice, Anime4K 2019-2021 bloc97. SMBClient/LibTrueHD are resolved/optional but not linked, so not disclosed. Version labels: "FFmpegBuild 3.15.0", "LibDovi 2.2.0 (libdovi 3.4.0)"; `AboutCatalog.aetherEngineVersion` pinned (Task 10 compares with `EngineInfo`). `LicenseBundle.text(for:)` is `@concurrent`, offline, throws `LicenseBundleError`. Link check: `https://github.com/EmeraldPi/spotter` returned 404 (repo not public yet) — pending owner.
- 2026-11-21 — Phase 5 Task 5 (safe preference editing): edits are identity-based and never drop data. `reorderFavorites` puts known unique keys first and appends omitted favorites unchanged (unknown keys ignored); `setLeagueOrder` dedupes the given IDs then appends previously saved IDs in old order, so IDs absent from the current schedule survive. `PreferencesStore` guards every mutation (no-op edits neither publish via Observation nor enqueue a save) and goes through the existing serialized save queue. `setChannelRefreshHours`/`setGuideRefreshHours` build `SourceRefreshIntervals` from the edited field + current sibling and call `setRefreshIntervals` (invalid → that field's default, sibling kept). `SettingsCatalog` projections take all schedule games (deduped by game id), label by `games.first{league.id==id}?.name ?? id`, list all hidden IDs even without games, and never mutate or prune preferences; league-order projection = saved order, then new leagues by game count desc, name, id (HomeFeedBuilder comparator).
- 2026-11-20 — Phase 4 decisions (owner-confirmed): multiview sessions are a snapshot (no wrap) of ranked channels; iPhone portrait admits new tiles only below two assigned, shrinking a 3/4-tile session retains every assignment and shows audible + earliest other (hidden engines stopped), iPad/landscape allow four; root viewport default = 2. Lifecycle: `.background` and audio interruptions suspend (never `.inactive`/Control Center); other tabs stop engines but keep assignments; a full-screen player suspends Multiview. **Stable primary, volume-only audio** (2026-11-20 revert of the earlier "primary follows audible" override): `primaryTileID` is independent of the audible tile; audio selection never stops or reloads an engine; the primary migrates only when its tile departs (removed, source unavailable, terminal failure, intent withdrawn) to the first eligible survivor, which reloads secondary→primary once; hidden primaries keep the designation while stopped; audio migrates separately without reload. Swap Stream offers current + other today/tomorrow games' matched streams and **never rewrites `.ts`/`.m3u8` URLs**. Recovery: bounded attempts (four, one retained retry), an allowlisted watchdog, no automatic retries on rate-limit/509. Admission: pure preflight, demand-reserved no-await stop/admit transaction, latest pending addition wins, full plus opens the replacement chooser. Adversarial gate for Phase 4 = `opencode-go/deepseek-v4.1-flash#max` (`…-REVIEW.md`, APPROVE WITH CHANGES); no second adversarial review.

## Gotchas

- **ESPN requests** (researched live 2026-11-17; full report summarized here):
  - Header endpoint `https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=<s>[&league=<l>]&dates=<yyyyMMdd>[-<yyyyMMdd>]&limit=500` is **one league per call**. `sport=all`, comma lists and repeated `league=` don't work (repeats silently use only the first).
  - Sport-wide discovery (no `league`) works for **soccer, hockey, baseball, mma, tennis**; HTTP 400 for **football, basketball, racing**.
  - **Truncation:** college football header keeps only ~24 games → use `https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=<yyyyMMdd>&limit=500` (single date only; ranges → 400). College basketball needs `groups=50&limit=500` on header to get the full slate. Never send `groups=50` to football (returns 0).
  - **Tennis:** 2-day ranges return 0 events; query one day at a time.
  - The no-parameter header is a curated "top events" mix (~1 MB, misses leagues) — never use it for coverage. `tz`/`region`/`lang`/`contentorigin` change nothing.
  - No ETag/conditional requests, no live-only endpoint, no rate limiting seen (25 rapid calls OK). `Cache-Control: max-age=1–10` → polling faster than ~10 s is pointless. Live poll = re-fetch only leagues with live/soon games.
  - Initial load = 13 requests from 11 queries (catalog in phase 1 plan Task 6; F1 excluded since racing is deferred).
- ESPN event fields used: `id`, `date` (ISO8601 UTC), `name`, `shortName`, `status` (`pre`/`in`/`post`), `fullStatus.type.{state,shortDetail,detail}`, `period`, `clock`, `competitors[]` (`homeAway`, `displayName`, `name`, `abbreviation`, `location`, `color`, `alternateColor`, `score`, `logo`, `logoDark`), `broadcasts[]` (`name`, `shortName`, `callLetters`, `slug`, `type` "TV"/"Streaming"/"Web" — compare case-insensitively, `isNational`, `priority`). `broadcasts` may be absent or `null` (e.g. eng.1 has no US rights listed). Header `shortDisplayName` is null — use `name`. UFC (bouts, merged) and tennis (matches, kept separate as `eventID~competitionID`) list several rows under one event id. site/v2 scoreboard nests teams under `competitor.team` and broadcasts in `competitions[0].geoBroadcasts[]` (`market.type` "National").
- **UFC duplicate rows:** one UFC event id appears once per bout (same card `name`, per-bout `date`/`competitors`); the first row is the earliest prelim and the **last row is the main event**. The decoder merges UFC rows per event id: `startDate` = earliest row, competitors/`name`/`shortName` = last row (main event). **Tennis rows are separate matches** sharing one tournament-day event id: each has its own `competitionId`, so the game id is `eventID~competitionID` and tennis rows are never merged (a row without `competitionId` keeps the plain event id).
- **AetherEngine** is a `@MainActor ObservableObject` (Combine). Wrap it in an `@Observable` controller; don't spread `ObservableObject` into app code. Multiview: one engine per tile, one `.primary` and others `sharedOutputRole: .secondary`, set `logTag` before `load()`, audio switching = `volume`, always `stop()` every engine before releasing. Subscribe to `liveSourceReset` before the first live load.
- **Xtream connection caps**: a panel at its connection limit answers with a short text body; AetherEngine surfaces `.sourceRateLimited` (509). Multiview tiles from the same Xtream account may hit this — show a clear message.
- **Resolved dependency pins** (Package.resolved, 2026-11-17): AetherEngine 7.70.0 (`AetherEngine.version` is a `String`), FFmpegBuild 3.15.0, LibDovi 2.2.0 (needed for About/license disclosures). SMBClient 0.3.1 is also resolved transitively (AetherEngine's manifest declares it for the `AetherEngineSMB` product) but is not linked into the app.
- **Simulator automation:** `idb ui tap/swipe` fail here (dtuhidd connection invalidated). Use the DEBUG launch argument `-SpotterInitialTab <games|multiview|sources|settings|search>`, and always screenshot from a clean install (fresh `-derivedDataPath`, terminate + uninstall, install, launch, wait ≥ 4 s) — screenshots from stale installs were misleading.
- **Agents never uninstall or erase on the owner's simulators** (iPhone 18 Pro `E4622C39-E9F0-40EE-A185-74893B668F50`, iPad Pro 11-inch `414A8906-…`): uninstalling deletes the app's data, and in Phase 3 it wiped the owner's hand-added sources. Clean installs and screenshots use ONLY the dedicated simulator **"Spotter Agent (iPhone 18 Pro)"**, UDID `0F9489BB-B851-4084-BD4B-AD441DFB84C5` (boot it first: `xcrun simctl boot 0F9489BB-B851-4084-BD4B-AD441DFB84C5`). Never target a simulator by name or `booted`.
- **Every app build an agent installs goes to BOTH iPhone simulators** (owner's request): clean install on the agent simulator, and an in-place upgrade on the owner's iPhone 18 Pro — `xcrun simctl install E4622C39-E9F0-40EE-A185-74893B668F50 <Spotter.app>` only (installing over the app keeps its data; no `uninstall`, no `terminate` + reinstall dance, no demo launch arguments there).
- Preview fixtures live in `Spotter/Preview Content` (DEVELOPMENT_ASSET_PATHS).
- **`INFOPLIST_KEY_*` can't express nested dictionaries** (ATS). Use a partial `Spotter/Info.plist` + `INFOPLIST_FILE` with a synchronized-group membership exception for it.
- **Swift 6.4 plain `nonisolated async` functions run on the caller's actor** — heavy parsing must be `@concurrent`.
- **`URL.lines` is unsuitable for playlists** (drops/throws on bad UTF-8, slow) — read in chunks via `FileHandle`.
- **Credentialed bodies never go through `download(for:)`** (it writes a temp file). Use `bytes(for:)` for anything whose URL or content carries credentials.
- **Hosted `SpotterTests`** must not link package products (duplicate static types); it resolves package imports through the host app.
- **Xcode MCP `RenderPreview`** needs the owner to approve access in the Xcode MCP menu-bar item.
- **Two simulators may be booted** — target by UDID.
- **`ChannelNameNormalizer` drops `+`** (ESPN+, Paramount+) — use `NetworkNormalizer` for networks. The Name matcher uses RAW channel names (brackets carry team names).
- **ESPN team fields differ:** pro header `shortName` = nickname; college header `shortName` = school (mascot only in `displayName`); CFB site/v2 scoreboard `shortName` = mascot.
- **`@Observable` notifies on equal assignments** — guard no-op writes to state read by many views.
- **`-only-testing:` with a single Swift Testing test name can match nothing and falsely pass** — use suite-level filters and check the test count.
- **DEBUG launch args:** `-SpotterDemoContent`, `-SpotterOpenGame <id>`, `-SpotterInitialStreamKind <broadcast|guide|name>`.
- **Playback engine seam (Phase 4 Task 2):** `PlaybackController` talks to `PlaybackEngineDriving`; only the internal `AetherPlaybackEngine` imports AetherEngine's runtime. Every full load retires/stops the concrete engine and creates a fresh one whose Combine sinks capture an immutable bridge epoch (`PlaybackEngineBridge`), so old-lifetime events never reach a successor. Failure kinds map via `PlaybackProblem.fromEngine` on `kind.rawValue`/status code only; unknown kinds are terminal `.unsupported`. `PlaybackLogPrivacy` registers URL secrets (≥4 bytes, incl. path tokens) with `EngineLog` before load and fails closed on any short (<4-byte) value the engine's built-in redaction does not hide (verified by probe: password-like query names, lone userinfo / `user:pass@` password, Xtream password slot) — short `username=`, `user:` beside a password, and a short Xtream username are refused. `SpotterKit/Package.resolved` must keep the same pins as the workspace's.
- **Multiview UI (Phase 4 Task 9):** one stable `ForEach(tile.id)` inside `AnyLayout(MultiviewGridLayout | MultiviewFocusLayout)` (pure `frames` helpers, no GeometryReader); the surface is `.allowsHitTesting(false)` and tap/context menu/accessibility actions live on the tile container. Coordinator tile commands (`selectAudio/retry/tryNext(tileID:)`, `removeTile`, `stopAllTiles`, `requestSwap`) gate on foreground + Multiview tab. DEBUG `-SpotterMultiviewDemo <two|four|focus|connection-limit>` (needs `-SpotterDemoContent`) adds tiles while expanded then re-applies the real viewport limit (`seedMultiviewDemo` must change the coordinator's own limit — session callbacks re-sync it). Expanded (4-tile) visuals are preview/owner-checked only.
- **Player (Phase 4 Task 7):** root `fullScreenCover(item:)` binds `coordinator.singlePlayer`; interactive dismiss = `closeSingle(id:)` of the presented ID; content is `.id(controller.id)`. Controls send coordinator actions (`setPlaying`/`retry`/`tryNext`/`addToMultiview`); mute is `controller.setVolume`. DEBUG `-SpotterPlaybackDemo <single|reconnecting|error|connection-limit|replacement>` (needs `-SpotterDemoContent`) uses `PreviewPlaybackEngine` behaviors + no-op runtime. Release build contains no demo strings (verified with `strings`).
- **Swap/replace UI (Phase 4 Task 10):** `confirmReplacement` revalidates at confirm time: still full → target must be a **visible** tile; room again or channel already held → plain add/select (`confirmAddition(additionID:)` for the no-target case). One presenter for the admission sheet (`MultiviewPresentation.admission`): `PlayerView` when a single player exists, else `RootTabView`. Swap sheet binds `pendingSwapTileID` in `MultiviewView`. DEBUG `-SpotterMultiviewDemo <replacement|swap>` opens the chooser/picker via `presentMultiviewDemoInteraction`.
- **Toolbar toggle pill (Phase 4 Task 9, deferred note):** a custom control in a `.topBarTrailing` toolbar item gets a second system glass pill behind it. Fix: `.sharedBackgroundVisibility(.hidden)` on that toolbar item (plus `.toolbarTitleDisplayMode(.inlineLarge)`, as the Games `DayPicker` does); Stop All sits leading, Grid/Focus trailing.
- **Test/scripts safety (Phase 4):** hosted `SpotterTests` never touch real services; `scripts/test.sh` defaults to the agent simulator UDID, mirrors the built app in place to the owner iPhone after tests, and preserves the test exit status (a failed mirror also fails the script). Release builds contain no `-SpotterPlaybackDemo`/`-SpotterMultiviewDemo` strings and the parsers return nil without `DEBUG` (verified by compiling the parsers with no `-D DEBUG`).
- **Engine epochs / Combine bridge (Phase 4):** each load makes a fresh engine whose Combine sinks hop to the main actor carrying an immutable epoch; stale events are dropped. `retryLiveSourceRecovery() == true` means accepted, **not** recovered motion — require progress, else full load. Stop every engine on every terminal/release path (an `.error`/`.ended`/cancelled-load engine still counts toward shared output until `stop()`).
- **Polling leases (Phase 4 Task 11):** live-score polling is demand-driven by `PlaybackScoreDemand`/`ScreenLiveLease`; leases drop on background. Never poll without a lease.
- **Dependency/embedding checks (Phase 4 Task 12):** compare both lockfiles' `(identity, location, version, revision)` tuples (AetherEngine 7.70.0/3cfe848, FFmpegBuild 3.15.0/d445e6d, LibDovi 2.2.0/caff700, SMBClient 0.3.1/e636c2b). The built app embeds one dynamic FFmpeg set (avcodec, avfilter, avformat, avutil, dav1d, swresample, swscale, zimg, zvbi) plus `AetherEngine_AetherEngine.bundle/PrivacyInfo.xcprivacy`. Release `Spotter.app` also still bundles the Phase-1 Preview Content JSON fixtures (`header-nba.json`, `header-soccer-discovery.json`) because Preview Content is a synchronized group; harmless but worth excluding in Phase 6.
- **Acceptance limits (Phase 4):** only two concurrent real streams are available for validation. Four-tile concurrency, four→two retention, fifth-admission refusal and 509/recovery-exhaustion are fake-driver verified only; real 509, third/fourth decodes, unsupplied formats and iPad/landscape/expanded visuals are **not real-stream validated** until the owner says so. Fail-closed short-secret refusal may refuse a playable URL shape — a real-source check belongs to owner acceptance.
