# Phase 1: Foundation + Schedule — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A buildable Spotter iOS app whose Games tab shows today's and tomorrow's games from ESPN (Featured hero row, league rows, filters, hide league, favorite teams) inside the final tab shell, on a clean-room GPL-3.0 codebase with AetherEngine linked.

**Architecture:** Xcode project `Spotter.xcodeproj` (iOS app target, file-system-synchronized group) depending on local package `SpotterKit`. Phase 1 adds package targets `SpotterModels` (value types), `ESPNClient` (fetch + decode), `Storage` (JSON files on disk), `SpotterFeed` (pure home-screen logic, refresh policy). The app holds `@MainActor @Observable` stores injected via `@Environment`.

**Tech Stack:** Swift 6.4 (Swift 6 language mode, strict concurrency), SwiftUI on iOS 26 (Liquid Glass), Swift Testing, URLSession async/await, AetherEngine 7.70.0 via SPM.

**Spec:** `docs/superpowers/specs/2026-11-17-spotter-design.md` · **Roadmap:** `docs/superpowers/plans/2026-11-17-spotter-roadmap.md` · **Rules:** `AGENTS.md` (read it first — especially "No Rivulet code").

## Global Constraints

- Deployment target **iOS 26.0**; package platforms `.iOS(.v26), .tvOS(.v26), .macOS(.v26)` (macOS only so `swift test` runs on the Mac).
- Swift language mode 6; strict concurrency complete; warnings treated seriously (no new warnings).
- AetherEngine: `https://github.com/superuser404notfound/AetherEngine`, **exact version 7.70.0**, product `AetherEngine` only, no traits.
- No third-party dependencies other than AetherEngine.
- Nothing in `SpotterKit` imports UIKit.
- ESPN requests: the 11-query / 13-request catalog in Task 6 (header endpoint per league or sport-wide discovery for soccer, hockey, baseball, MMA, tennis; site/v2 scoreboard per day for college football). Always `limit=500`; `groups=50` only for college basketball. Never call header without `league` for football or basketball (HTTP 400). Never use the no-parameter header (curated, incomplete).
- Today/Tomorrow are **device-local calendar days**.
- Featured: live games first, then upcoming games with a favorite team; sorted by start time; **max 10**; hidden leagues excluded unless a favorite team plays. Final games never appear in Featured (interpretation of spec §6.1: ESPN gives no end time).
- The header endpoint already carries `broadcasts`, so the spec §6.1 per-league scoreboard fallback is not built in Phase 1; revisit only if a league turns out to lack broadcasts.
- Live polling interval **30 s**, only while live content is visible. Foreground refresh if last fetch **≥ 5 min** ago.
- Bundle identifier placeholder `io.github.emeraldpi.Spotter`; no development team set.
- Every user-facing string in English via plain string literals (localization is not in scope for Phase 1).
- Commit after each task: conventional messages.

## Review Focus

1. **Midnight and time zones.** A game that started at 23:30 yesterday and is still live must appear under Today; a game at 00:30 the day after tomorrow must not appear under Tomorrow. → tests in Task 7.
2. **Partial ESPN failure.** One league request returning 400/garbage must not blank the screen; other leagues still show, and with total failure the last cached schedule shows with a "couldn't refresh" note. → tests in Task 6 and Task 8.
3. **Odd ESPN events.** Events with missing `broadcasts`, `score`, `logo`, `color`, unknown `status` strings, or not exactly two competitors (races, golf) must not crash decoding; the two-competitor-less event is skipped, the others decode with nils. → tests in Task 5.
4. **Duplicate events.** The same event returned by soccer discovery and an explicit soccer league must appear once. → test in Task 6.
5. **Favorites vs hidden leagues.** A favorite team playing in a hidden league still appears in Featured, while that league's row stays hidden; un-hiding restores the row. → tests in Task 7.

---

## File Structure

```
LICENSE                                   GPL-3.0 + App Store/DRM exception (Task 1)
README.md                                 project overview, build steps, credits (Task 1)
scripts/test.sh                           swift test + xcodebuild (Task 1)
SpotterKit/Package.swift                  (Task 2)
SpotterKit/Sources/SpotterModels/         Sport, League, TeamKey, Competitor, GameState, GameStatus,
                                          BroadcastMedium, Broadcast, Game, FavoriteTeam, Preferences (Task 4)
SpotterKit/Sources/ESPNClient/            DTO/*.swift, ESPNHeaderDecoder, ESPNScoreboardDecoder, ESPNError, HTTPDataLoading,
                                          ScheduleEndpoint, QueryDates, LeagueQuery, LeagueCatalog, ScheduleRequestBuilder,
                                          ScheduleFetchResult, ESPNScheduleClient (Tasks 5–6)
SpotterKit/Sources/SpotterFeed/           ScheduleDay, FeedFilter, LeagueRow, HomeFeed, HomeFeedBuilder, RefreshPolicy (Task 7)
SpotterKit/Sources/Storage/               JSONFileStore, StorageLocation, ScheduleSnapshot (Task 8)
SpotterKit/Tests/<Target>Tests/           one suite per target; Fixtures/ under ESPNClientTests
Spotter.xcodeproj                         (Task 3)
Spotter/App/                              SpotterApp, RootTabView, AppTab, EngineInfo (Tasks 3, 10)
Spotter/Stores/                           ScheduleStore, PreferencesStore (Task 9)
Spotter/Features/Games/                   GamesView, DayPicker, FilterChipRow, FeaturedRow, HeroGameCard,
                                          LeagueRowView, CompactGameCard, LeagueGamesView, GameHeaderView,
                                          GameDetailView, TeamColor, SourcesBanner (Task 11)
Spotter/Features/Placeholders/            MultiviewPlaceholderView, SourcesPlaceholderView,
                                          SettingsPlaceholderView, SearchPlaceholderView (Task 10)
Spotter/Preview Content/                  PreviewData (fixture-backed sample games) (Task 11)
```

---

### Task 1: Repository scaffolding (license, README, test script)

**Files:**
- Create: `LICENSE`, `README.md`, `scripts/test.sh`

**Interfaces:** Produces `scripts/test.sh` used by every later task's verification.

- [ ] **Step 1: Write `LICENSE`.** Structure exactly as Sodalite's `LICENSE` (`https://raw.githubusercontent.com/superuser404notfound/Sodalite/main/LICENSE`), with: title `Spotter License`; `Copyright (C) 2026 EmeraldPi and Spotter contributors`; the statement "Spotter is licensed under the GNU General Public License, version 3, with the Apple Store / DRM Exception below. The full text of GPL v3 follows after the exception."; the **APP STORE / DRM EXCEPTION** section with Sodalite's wording, replacing "Sodalite" with "Spotter" (it is a §7 additional permission written by Sodalite's author for this purpose; reusing that license text is fine). Remove the "(and, where this license is the GNU Lesser General Public License v3 …)" parenthetical only if it reads wrong for an app; otherwise keep verbatim. Then append the unmodified GPL v3 text from `https://www.gnu.org/licenses/gpl-3.0.txt`.
- [ ] **Step 2: Write `README.md`** — one-paragraph description (from AGENTS.md "What Spotter is"), "Spotter provides no content; bring your own IPTV service", requirements (Xcode 27.2, iOS 26), build/test commands, license line, credits (AetherEngine, ESPN data "not affiliated with ESPN", skills repos `github.com/dpearson2699/swift-ios-skills` and `github.com/conorluddy/ios-simulator-skill`, Superpowers).
- [ ] **Step 3: Write `scripts/test.sh`** (`set -euo pipefail`; runs `swift test --package-path SpotterKit`, then the `xcodebuild … build` from AGENTS.md with destination `platform=iOS Simulator,name=iPhone 18 Pro`; skips the xcodebuild step with a message if `Spotter.xcodeproj` does not exist yet). `chmod +x`.
- [ ] **Step 4: Verify** `grep -c "APP STORE / DRM EXCEPTION" LICENSE` → `1`; `grep -c "TERMS AND CONDITIONS" LICENSE` → `1`; `bash -n scripts/test.sh` → no output.
- [ ] **Step 5: Commit** `chore: add GPL-3.0 license with App Store exception, README, test script`

---

### Task 2: SpotterKit package skeleton

**Files:**
- Create: `SpotterKit/Package.swift`
- Create: one placeholder source file per target (`SpotterKit/Sources/<Target>/<Target>.swift` containing only a doc comment describing the module) and one test file per target with a single smoke test.

**Interfaces:**
- Produces library products `SpotterModels`, `ESPNClient`, `SpotterFeed`, `Storage`. Dependencies: `ESPNClient → SpotterModels`; `SpotterFeed → SpotterModels`; `Storage → SpotterModels`.
- Test targets: `SpotterModelsTests`, `ESPNClientTests` (with `resources: [.copy("Fixtures")]`), `SpotterFeedTests`, `StorageTests`.

- [ ] **Step 1: Write `Package.swift`** — `// swift-tools-version: 6.2`, name `SpotterKit`, platforms per Global Constraints, `swiftLanguageModes: [.v6]`, targets/products above. No external dependencies.
- [ ] **Step 2: Add smoke tests** — e.g. `@Test func moduleLoads() { #expect(true) }` in each test target; create `SpotterKit/Tests/ESPNClientTests/Fixtures/.gitkeep`.
- [ ] **Step 3: Verify** `swift test --package-path SpotterKit` → 4 tests pass, 0 warnings.
- [ ] **Step 4: Commit** `chore: add SpotterKit package skeleton`

---

### Task 3: Xcode project with app target, SpotterKit and AetherEngine

**Files:**
- Create: `Spotter.xcodeproj/project.pbxproj`, `Spotter.xcodeproj/xcshareddata/xcschemes/Spotter.xcscheme`
- Create: `Spotter/App/SpotterApp.swift`, `Spotter/App/EngineInfo.swift`, `Spotter/Assets.xcassets` (AppIcon placeholder, AccentColor)

**Interfaces:**
- Produces: scheme `Spotter`; app target links `SpotterModels`, `ESPNClient`, `SpotterFeed`, `Storage`, `AetherEngine`.
- Produces: `enum EngineInfo { static var aetherEngineVersion: String }` returning `AetherEngine.version` (used by About in Phase 5).

- [ ] **Step 1: Create the project.** Prefer the Xcode MCP if available; otherwise hand-write a modern `project.pbxproj` (objectVersion 77) where the `Spotter/` folder is a `PBXFileSystemSynchronizedRootGroup` (so later files need no pbxproj edits). Settings: iOS app, product name `Spotter`, bundle id `io.github.emeraldpi.Spotter`, `IPHONEOS_DEPLOYMENT_TARGET = 26.0`, `TARGETED_DEVICE_FAMILY = "1,2"`, `SWIFT_VERSION = 6.0`, `SWIFT_STRICT_CONCURRENCY = complete`, `GENERATE_INFOPLIST_FILE = YES`, `INFOPLIST_KEY_UILaunchScreen_Generation = YES`, `INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES`, no `DEVELOPMENT_TEAM`. Local package reference `SpotterKit` (relative path), remote package `AetherEngine` with requirement `exactVersion 7.70.0`. Shared scheme `Spotter`.
- [ ] **Step 2: Write `SpotterApp.swift`** — `@main struct SpotterApp: App` showing `Text("Spotter")` (replaced in Task 10) and `EngineInfo.swift` as specified.
- [ ] **Step 3: Verify** `xcodebuild -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build` → `** BUILD SUCCEEDED **`; `Spotter.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` lists `aetherengine` at `7.70.0`. Record the resolved FFmpegBuild version in AGENTS.md Gotchas (needed for About disclosures).
- [ ] **Step 4: Commit** (include `Package.resolved`) `chore: add Xcode project linking SpotterKit and AetherEngine 7.70.0`

---

### Task 4: Domain models (SpotterModels)

**Files:**
- Create in `SpotterKit/Sources/SpotterModels/`: `Sport.swift`, `League.swift`, `TeamKey.swift`, `Competitor.swift`, `GameState.swift`, `GameStatus.swift`, `BroadcastMedium.swift`, `Broadcast.swift`, `Game.swift`, `FavoriteTeam.swift`, `Preferences.swift`
- Test: `SpotterKit/Tests/SpotterModelsTests/GameTests.swift`, `PreferencesTests.swift`

**Interfaces (all `public`, `Codable`, `Sendable`, `Hashable` unless noted):**
```swift
enum Sport: String, CaseIterable { case football, basketball, hockey, baseball, soccer, tennis, mma }   // rawValue = ESPN sport slug
  var displayName: String; var symbolName: String   // SF Symbols, e.g. "basketball.fill", "football.fill", "hockey.puck.fill", "baseball.fill", "soccerball", "tennisball.fill", "figure.boxing"
struct League: Identifiable { let id: String /* "\(sport.rawValue)/\(slug)" */; let sport: Sport; let slug: String; let name: String; let abbreviation: String }
struct TeamKey { let leagueID: String; let teamID: String }
struct Competitor { let key: TeamKey; let displayName: String; let shortName: String; let abbreviation: String; let location: String?; let colorHex: String?; let alternateColorHex: String?; let logoURL: URL?; let logoDarkURL: URL?; let score: String?; let isHome: Bool }
enum GameState: String { case scheduled, live, final, unknown }   // from ESPN "pre" / "in" / "post" / other
struct GameStatus { let state: GameState; let shortDetail: String; let detail: String }
enum BroadcastMedium: String { case tv, streaming, web, unknown }
struct Broadcast { let name: String; let shortName: String; let callLetters: String?; let slug: String?; let medium: BroadcastMedium; let isNational: Bool; let priority: Int }
struct Game: Identifiable { let id: String /* ESPN event id */; let league: League; let startDate: Date; let name: String; let shortName: String; let status: GameStatus; let away: Competitor; let home: Competitor; let broadcasts: [Broadcast]
  var isLive: Bool; var nationalBroadcasts: [Broadcast]; var localBroadcasts: [Broadcast]   // both sorted by priority
  func involves(_ key: TeamKey) -> Bool }
struct FavoriteTeam: Identifiable { let key: TeamKey; let displayName: String; let abbreviation: String; var id: TeamKey { key } }
struct Preferences: Equatable { var favoriteTeams: [FavoriteTeam] = []; var hiddenLeagueIDs: Set<String> = []; var leagueOrder: [String] = []
  func isFavorite(_ key: TeamKey) -> Bool; mutating func toggleFavorite(_ team: FavoriteTeam); mutating func setHidden(_ hidden: Bool, leagueID: String) }
```

- [ ] **Step 1: Write failing tests**
  - `nationalAndLocalSplitByIsNationalSortedByPriority`: game with broadcasts `[(KJZZ, national false, p2), (NBC, true, p3), (Spectrum, false, p1)]` → `nationalBroadcasts.map(\.name) == ["NBC"]`, `localBroadcasts.map(\.name) == ["Spectrum", "KJZZ"]`.
  - `involvesMatchesEitherCompetitor`: `involves(home.key)` and `involves(away.key)` true; other key false.
  - `toggleFavoriteAddsThenRemoves`, `setHiddenInsertsAndRemoves`.
  - `preferencesRoundTripCodable`: encode → decode equal.
- [ ] **Step 2:** `swift test --package-path SpotterKit --filter SpotterModelsTests` → FAIL (types missing).
- [ ] **Step 3: Implement** the types above, one per file; remove the placeholder file.
- [ ] **Step 4:** same command → PASS.
- [ ] **Step 5: Commit** `feat(models): add sport, league, game and preferences models`

---

### Task 5: ESPN decoding (header + site scoreboard) with recorded fixtures

**Files:**
- Create in `SpotterKit/Sources/ESPNClient/DTO/`: `HeaderResponseDTO.swift` (sports → leagues → events), `HeaderEventDTO.swift`, `HeaderCompetitorDTO.swift`, `HeaderBroadcastDTO.swift`, `ScoreboardResponseDTO.swift` (site/v2: leagues + events → competitions), `ScoreboardEventDTO.swift`, `ScoreboardCompetitorDTO.swift`, `GeoBroadcastDTO.swift`, `LossyArray.swift` (decodes arrays skipping elements that fail), `FlexibleString.swift` (string-or-number)
- Create: `SpotterKit/Sources/ESPNClient/ESPNHeaderDecoder.swift`, `ESPNScoreboardDecoder.swift`, `ESPNError.swift`
- Create fixtures in `SpotterKit/Tests/ESPNClientTests/Fixtures/`: `header-nba.json`, `header-nfl.json`, `header-mcbb-groups50.json`, `header-soccer-discovery.json`, `header-hockey-discovery.json`, `header-tennis-day.json`, `header-mma-discovery.json`, `scoreboard-cfb.json`, `header-edge-cases.json`
- Test: `SpotterKit/Tests/ESPNClientTests/ESPNHeaderDecoderTests.swift`, `ESPNScoreboardDecoderTests.swift`

**Interfaces:**
- Consumes: SpotterModels types (Task 4). Add `case web` to `BroadcastMedium` (F1 and others use `"Web"`).
- Produces:
```swift
public enum ESPNError: Error, Equatable { case badResponse, http(status: Int) }
public enum ESPNHeaderDecoder { public static func decode(_ data: Data) throws -> [Game] }       // site.web.api …/apis/v2/scoreboard/header
public enum ESPNScoreboardDecoder { public static func decode(_ data: Data, sport: Sport) throws -> [Game] }  // site.api …/apis/site/v2/sports/{sport}/{league}/scoreboard
```
Both throw `ESPNError.badResponse` only when the top level is not the expected object (e.g. ESPN's `{"code":400,...}` body).

Shared mapping rules (decoders decide nothing else):
- `League.id = "\(sport.rawValue)/\(league.slug)"`; header: sports whose slug is not a `Sport` case are skipped; header: a sport with no `leagues` key → `[]` (tennis/MMA do this when idle).
- `status`: `"pre"→.scheduled`, `"in"→.live`, `"post"→.final`, else `.unknown`; `shortDetail`/`detail` from `fullStatus.type` (header) or `status.type` (scoreboard), falling back to header `summary`, then `""`.
- `date` parsed as ISO8601 with or without fractional seconds and with or without seconds (`2026-11-18T01:00Z` and `2026-11-18T01:00:00Z` both occur); unparseable → skip event.
- Exactly two competitors required, else skip event. `isHome` from `homeAway == "home"`; if `homeAway` missing, first competitor is away, second home.
- `TeamKey(leagueID: league.id, teamID: competitor.id)`; `shortName` = `name` ?? `shortDisplayName` ?? `abbreviation` ?? `displayName` (header's `shortDisplayName` is null; site/v2 nests team fields under `competitor.team`).
- Header broadcasts: `broadcasts` missing or `null` → `[]` (eng.1 and other non-US-rights leagues return `null`); `type` matched case-insensitively `"tv"→.tv`, `"streaming"→.streaming`, `"web"→.web`, else `.unknown`; `isNational` missing → `false`; `priority` missing → `Int.max`.
- Scoreboard broadcasts come from `competitions[0].geoBroadcasts[]`: `name`/`shortName` = `media.shortName`, medium from `type.shortName`, `isNational = market.type` equals `"National"` (case-insensitive); `priority` = array index. If `geoBroadcasts` is absent, fall back to `competitions[0].broadcasts[]` (`names[]` each → one broadcast, `isNational = market == "national"`).
- String-or-number fields (`id`, `score`) accept both.
- Events sharing one `id` within a response (UFC/tennis list per-bout rows under one event id): keep the **first** row. Verify against `header-mma-discovery.json` that the first row is the main event; if not, note the observed rule in AGENTS.md Gotchas and keep "first".

- [ ] **Step 1: Record fixtures** with `curl -s` (no auth) using **dates = today…tomorrow** at time of recording (tennis and CFB: one day only), then pretty-print. Trim each to ≤ 6 events (≤ 3 leagues for discovery files), keeping at least one `pre`, one `in` or `post`, one with national and local broadcasts, one with no/null broadcasts. URLs (all append `&limit=500`):
  - `header?sport=basketball&league=nba&dates=…`, `header?sport=football&league=nfl&dates=…`, `header?sport=basketball&league=mens-college-basketball&dates=…&groups=50`, `header?sport=soccer&dates=…`, `header?sport=hockey&dates=…`, `header?sport=tennis&dates=<one day>`, `header?sport=mma&dates=…`
  - `https://site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=<one day>&limit=500`
  - Write `header-edge-cases.json` by hand: a basketball/nba league with (a) an event missing `broadcasts`, `score`, `logo`, `color`; (b) `broadcasts: null`; (c) `status: "delayed"`; (d) one competitor; (e) `id` as a number; (f) `date: "2026-11-18T01:00Z"`; (g) two rows with the same `id`; (h) a broadcast with `"type": "Web"`.
- [ ] **Step 2: Write failing tests**
  - `decodesNBAFixture`: count > 0; every game `league.id == "basketball/nba"`; at least one game has non-empty `broadcasts`; `home.isHome == true`, `away.isHome == false`.
  - `decodesDiscoveryAcrossLeagues`: soccer and hockey fixtures each yield ≥ 2 distinct `league.id`s, prefixed `soccer/` / `hockey/`.
  - `idleSportWithoutLeaguesKeyIsEmpty`: `{"sports":[{"slug":"tennis",...}]}` with no `leagues` → `[]`.
  - `edgeCases`: (a) `broadcasts == []`, `home.score == nil`, `home.logoURL == nil`; (b) `broadcasts == []`; (c) `status.state == .unknown`; (d) absent; (e) `id == "<number as string>"`; (f) `startDate == 2026-11-18T01:00:00Z`; (g) one game for that id; (h) `medium == .web`.
  - `scoreboardDecodesCFB`: count > 0; `league.id == "football/college-football"`; a game with geoBroadcasts has a national broadcast with non-empty `shortName`; team `abbreviation`, `logoURL` populated.
  - `errorBodyThrowsBadResponse` (both decoders): `{"code":400,"message":"x"}` → `ESPNError.badResponse`.
- [ ] **Step 3:** `swift test --package-path SpotterKit --filter ESPNClientTests` → FAIL.
- [ ] **Step 4: Implement** DTOs (all fields optional), `LossyArray`, `FlexibleString`, both decoders.
- [ ] **Step 5:** same command → PASS.
- [ ] **Step 6: Commit** `feat(espn): decode ESPN header and scoreboard responses with recorded fixtures`

---

### Task 6: ESPN schedule client (query catalog, requests, live polling subset, dedupe)

**Files:**
- Create in `SpotterKit/Sources/ESPNClient/`: `HTTPDataLoading.swift`, `ScheduleEndpoint.swift`, `QueryDates.swift`, `LeagueQuery.swift`, `LeagueCatalog.swift`, `ScheduleRequestBuilder.swift`, `ScheduleFetchResult.swift`, `ESPNScheduleClient.swift`
- Test: `SpotterKit/Tests/ESPNClientTests/ScheduleRequestBuilderTests.swift`, `LeagueCatalogTests.swift`, `ESPNScheduleClientTests.swift` (with a `StubLoader` test double that records requested URLs)

**Interfaces:**
- Consumes: `ESPNHeaderDecoder`, `ESPNScoreboardDecoder`, `ESPNError` (Task 5).
- Produces:
```swift
public protocol HTTPDataLoading: Sendable { func data(from url: URL) async throws -> (Data, URLResponse) }
public struct URLSessionLoader: HTTPDataLoading { public init(session: URLSession = .shared) }   // 15 s timeout
public enum ScheduleEndpoint: Sendable, Hashable { case header, siteScoreboard }
public enum QueryDates: Sendable, Hashable { case range, perDay }   // range: one call yesterday…day-after-tomorrow; perDay: one call per local day (today, tomorrow)
public struct LeagueQuery: Sendable, Hashable {
  public let sport: Sport; public let leagueSlug: String?   // nil = sport-wide discovery
  public let endpoint: ScheduleEndpoint; public let dates: QueryDates; public let groups: String?
}
public enum LeagueCatalog {
  public static let defaultQueries: [LeagueQuery]
  public static func pollQuery(for league: League) -> LeagueQuery
}
public enum ScheduleRequestBuilder { public static func urls(for query: LeagueQuery, now: Date, calendar: Calendar) -> [URL] }
public struct ScheduleFetchResult: Sendable { public let games: [Game]; public let failedQueries: [LeagueQuery]; public var isCompleteFailure: Bool }
public actor ESPNScheduleClient {
  public init(loader: any HTTPDataLoading = URLSessionLoader())
  public func fetch(_ queries: [LeagueQuery], now: Date, calendar: Calendar) async -> ScheduleFetchResult
}
```
- **`LeagueCatalog.defaultQueries` (11 queries, 13 requests), in this order:**
  1. soccer · nil · header · range — discovery (all soccer leagues)
  2. hockey · nil · header · range — discovery (NHL, college hockey, PWHL)
  3. baseball · nil · header · range — discovery
  4. mma · nil · header · range — discovery
  5. football · nfl · header · range
  6. football · college-football · **siteScoreboard · perDay** (header truncates CFB to ~24 games; site/v2 accepts single dates only)
  7. basketball · nba · header · range
  8. basketball · wnba · header · range
  9. basketball · mens-college-basketball · header · range · **groups "50"**
  10. basketball · womens-college-basketball · header · range · **groups "50"**
  11. tennis · nil · header · **perDay** (2-day ranges return 0 events)
  Racing and golf are deferred (AGENTS.md decision log). Basketball and football have no discovery (HTTP 400).
- **`ScheduleRequestBuilder.urls`:** header → `https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=…[&league=…]&dates=…[&groups=…]&limit=500`; siteScoreboard → `https://site.api.espn.com/apis/site/v2/sports/{sport}/{league}/scoreboard?dates=yyyyMMdd&limit=500`. `range` → one URL `dates=<local yesterday>-<local day after tomorrow>`; `perDay` → two URLs, `dates=<local today>` and `dates=<local tomorrow>`. Dates formatted in `calendar.timeZone` with `Date.FormatStyle`/`Date.VerbatimFormatStyle`, never `DateFormatter`. Never set `groups` on non-basketball queries (`groups=50` returns 0 CFB games).
- **`pollQuery(for:)`** (used for 30 s live polls of only the leagues that need it): college-football → its siteScoreboard perDay query; mens/womens college basketball → their groups-50 query; tennis leagues → tennis discovery perDay; every other league → `header · <league slug> · range` (single-league header works for discovery-found leagues like `eng.1`, `nhl`).
- **`fetch`:** all URLs of all queries run concurrently in a `TaskGroup`; a query fails if any of its URLs throws, returns status ≠ 200 (`ESPNError.http`), or fails decoding. Header responses → `ESPNHeaderDecoder`; siteScoreboard → `ESPNScoreboardDecoder(sport:)`. Games deduplicated by `id` (first occurrence in catalog order wins), sorted by `startDate`. `isCompleteFailure == (games.isEmpty && failedQueries.count == queries.count)`.

- [ ] **Step 1: Write failing tests**
  - `headerRangeURL`: nba query, now = 2026-11-17 12:00 America/New_York → exactly `["https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=basketball&league=nba&dates=20261116-20261119&limit=500"]`.
  - `discoveryURLHasNoLeague`: soccer discovery → no `league` item.
  - `collegeBasketballAddsGroups50`; `nonBasketballNeverHasGroups` (iterate `defaultQueries`).
  - `perDayProducesTodayAndTomorrow`: tennis → two URLs with `dates=20261117` and `dates=20261118`; CFB → two `site.api.espn.com/apis/site/v2/sports/football/college-football/scoreboard?dates=…&limit=500` URLs.
  - `usesDeviceTimeZoneForDates`: instant `2026-11-17T04:30:00Z` → `America/New_York` (local 2026-11-16 23:30) range `20261115-20261118`; `Asia/Tokyo` (local 2026-11-17 13:30) range `20261116-20261119`.
  - `defaultCatalogIsThirteenRequests`: `defaultQueries.count == 11`; total URL count over `defaultQueries` == 13.
  - `pollQueryMapping`: `soccer/eng.1` → header · `eng.1` · range; `football/college-football` → siteScoreboard perDay; `tennis/atp` → tennis discovery perDay.
  - `partialFailureKeepsOtherLeagues`: stub returns `header-nba.json` for nba, HTTP 400 for nfl → games non-empty, `failedQueries == [nfl]`, `isCompleteFailure == false`. *(Review Focus 2)*
  - `allFailIsCompleteFailure`.
  - `deduplicatesAcrossQueries`: same event id returned by soccer discovery and by a `soccer/eng.1` poll query → appears once. *(Review Focus 4)*
- [ ] **Step 2:** `swift test --package-path SpotterKit --filter ESPNClientTests` → new tests FAIL.
- [ ] **Step 3: Implement** the types above.
- [ ] **Step 4:** same command → PASS.
- [ ] **Step 5: Commit** `feat(espn): fetch schedule with 13-request catalog, per-league live polling and partial-failure handling`

---

### Task 7: Home feed logic and refresh policy (SpotterFeed)

**Files:**
- Create in `SpotterKit/Sources/SpotterFeed/`: `ScheduleDay.swift`, `FeedFilter.swift`, `LeagueRow.swift`, `HomeFeed.swift`, `HomeFeedBuilder.swift`, `RefreshPolicy.swift`
- Test: `SpotterKit/Tests/SpotterFeedTests/HomeFeedBuilderTests.swift`, `RefreshPolicyTests.swift` (build `Game` values with a small test-only factory `makeGame(id:league:start:state:home:away:)`)

**Interfaces:**
- Consumes: `Game`, `League`, `Sport`, `Preferences`, `TeamKey` (Task 4).
- Produces:
```swift
public enum ScheduleDay: String, CaseIterable, Sendable { case today, tomorrow; public var title: String }
public struct FeedFilter: Equatable, Sendable { public var liveOnly = false; public var sport: Sport? = nil }
public struct LeagueRow: Identifiable, Equatable, Sendable { public let league: League; public let games: [Game]; public var id: String { league.id } }
public struct HomeFeed: Equatable, Sendable { public let featured: [Game]; public let rows: [LeagueRow]; public let availableSports: [Sport]; public var isEmpty: Bool; public static let empty: HomeFeed }
public enum HomeFeedBuilder {
  public static let featuredLimit = 10
  public static func games(_ games: [Game], on day: ScheduleDay, now: Date, calendar: Calendar) -> [Game]
  public static func build(games: [Game], day: ScheduleDay, filter: FeedFilter, preferences: Preferences, now: Date, calendar: Calendar) -> HomeFeed
}
public enum RefreshPolicy {
  public static let foregroundStaleAfter: Duration = .seconds(300)
  public static let livePollInterval: Duration = .seconds(30)
  public static func shouldRefreshOnForeground(lastFetch: Date?, now: Date) -> Bool
  public static func pollInterval(liveContentVisible: Bool) -> Duration?
}
```
Rules:
- `games(on: .today)`: `startDate` in `[startOfToday, startOfTomorrow)` **or** `status.state == .live`. `.tomorrow`: `startDate` in `[startOfTomorrow, startOfDayAfterTomorrow)` and not live.
- `availableSports`: sports with ≥ 1 game that day (before filters), in `Sport.allCases` order.
- Filters apply to both featured and rows: `liveOnly` keeps `.live`; `sport` keeps that sport.
- Featured: candidates = live games + `.scheduled` games involving a favorite. Exclude hidden-league games unless a favorite is involved. Order: live (favorite-involved first, then by start), then scheduled by start. Truncate to `featuredLimit`.
- Rows: group by league, excluding hidden leagues; games by `startDate`; rows ordered by index in `preferences.leagueOrder` (listed leagues first), then game count descending, then league name. Empty rows dropped.
- `shouldRefreshOnForeground`: `true` if `lastFetch == nil` or `now - lastFetch >= 300 s`. `pollInterval`: `.seconds(30)` if visible else `nil`.

- [ ] **Step 1: Write failing tests** (calendar fixed to `America/New_York`, now = 2026-11-17 20:00 local)
  - `lateLiveGameFromYesterdayIsToday` (start 2026-11-16 23:30, `.live`) → in `.today`. *(Review Focus 1)*
  - `gameAfterMidnightOfDayAfterTomorrowIsExcluded` (start 2026-11-19 00:30) → not in `.tomorrow`; start 2026-11-18 23:59 → in `.tomorrow`. *(Review Focus 1)*
  - `featuredLiveFirstThenFavoritesCappedAtTen`: 12 live + 3 favorite scheduled → `featured.count == 10`, all live; with 2 live + 3 favorite → order live, live, fav (by start), and finals never included.
  - `favoriteInHiddenLeagueStillFeaturedButRowHidden` → featured contains it; `rows` has no row for that league; after un-hiding, row present. *(Review Focus 5)*
  - `liveOnlyAndSportFiltersApplyToFeaturedAndRows`.
  - `rowsOrderedByLeagueOrderThenCountThenName`.
  - `availableSportsIgnoresFilters`.
  - `RefreshPolicy`: nil → true; 299 s → false; 300 s → true; `pollInterval(true) == .seconds(30)`, `pollInterval(false) == nil`.
- [ ] **Step 2:** `swift test --package-path SpotterKit --filter SpotterFeedTests` → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** same command → PASS.
- [ ] **Step 5: Commit** `feat(feed): build home feed for today/tomorrow with featured, filters and refresh policy`

---

### Task 8: Storage (JSON file store, schedule snapshot)

**Files:**
- Create in `SpotterKit/Sources/Storage/`: `JSONFileStore.swift`, `StorageLocation.swift`, `ScheduleSnapshot.swift`
- Test: `SpotterKit/Tests/StorageTests/JSONFileStoreTests.swift`

**Interfaces:**
- Consumes: `Game`, `Preferences` (Task 4).
- Produces:
```swift
public actor JSONFileStore<Value: Codable & Sendable> { public init(fileURL: URL); public func load() throws -> Value?; public func save(_ value: Value) throws }
public enum StorageLocation {   // all under URL.applicationSupportDirectory/Spotter or URL.cachesDirectory/Spotter, created on demand
  public static var preferencesFile: URL     // Application Support/Spotter/preferences.json
  public static var scheduleCacheFile: URL   // Caches/Spotter/schedule.json
}
public struct ScheduleSnapshot: Codable, Sendable, Equatable { public let fetchedAt: Date; public let games: [Game] }
```
- `load()` returns `nil` when the file doesn't exist; a corrupt file throws. `save` writes atomically (`.atomic`), creating parent directories. ISO8601 date strategy.

- [ ] **Step 1: Write failing tests** (temp directory per test): `missingFileLoadsNil`, `saveThenLoadRoundTrips` (Preferences and ScheduleSnapshot), `saveCreatesParentDirectories`, `corruptFileThrows`.
- [ ] **Step 2:** `swift test --package-path SpotterKit --filter StorageTests` → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** PASS.
- [ ] **Step 5: Commit** `feat(storage): add JSON file store and schedule snapshot`

---

### Task 9: App stores (ScheduleStore, PreferencesStore)

**Files:**
- Create: `Spotter/Stores/ScheduleStore.swift`, `Spotter/Stores/PreferencesStore.swift`
- Modify: `Spotter/App/SpotterApp.swift` (create stores with `@State`, inject with `.environment`, call `scheduleStore.start()` on launch, `handleScenePhase` on `scenePhase` changes)

**Interfaces:**
- Consumes: `ESPNScheduleClient`, `ScheduleFetchResult` (Task 6); `HomeFeedBuilder`, `RefreshPolicy`, `ScheduleDay`, `FeedFilter`, `HomeFeed` (Task 7); `JSONFileStore`, `StorageLocation`, `ScheduleSnapshot` (Task 8).
- Produces:
```swift
@MainActor @Observable final class ScheduleStore {
  init(client: ESPNScheduleClient = .init(), cache: JSONFileStore<ScheduleSnapshot> = .init(fileURL: StorageLocation.scheduleCacheFile))
  private(set) var games: [Game]; private(set) var lastFetch: Date?; private(set) var isRefreshing: Bool
  private(set) var refreshProblem: String?     // "Couldn't reach ESPN. Showing schedule from <relative time>." on complete failure; "Some leagues couldn't load." on partial
  func start() async            // loads cache, then refreshes
  func refresh() async          // client.fetch(LeagueCatalog.defaultQueries); replace games, save snapshot; keeps old games on complete failure
  func refreshLive() async      // client.fetch(Set(leagues needing a poll).map(LeagueCatalog.pollQuery)); merges returned games by id into `games` (other leagues untouched)
  func handleScenePhase(_ phase: ScenePhase) async   // .active + RefreshPolicy.shouldRefreshOnForeground → refresh
  func setLiveContentVisible(_ visible: Bool)        // starts/stops a polling Task: every RefreshPolicy.pollInterval it calls refreshLive()
  // "leagues needing a poll" = leagues with a game today that is .live, or .scheduled starting within 15 min; none → skip the request this tick
  func game(id: String) -> Game?
}
@MainActor @Observable final class PreferencesStore {
  init(store: JSONFileStore<Preferences> = .init(fileURL: StorageLocation.preferencesFile))
  private(set) var preferences: Preferences
  func load() async; func toggleFavorite(_ team: FavoriteTeam); func setHidden(_ hidden: Bool, leagueID: String)   // each mutation saves
}
```
- [ ] **Step 1: Implement** the two stores. Typical live poll is 1–7 requests, not 13. Polling task is cancelled when `setLiveContentVisible(false)` or on deinit; only one polling task at a time.
- [ ] **Step 2: Verify** `scripts/test.sh` → package tests pass, `** BUILD SUCCEEDED **`, no concurrency warnings in the build log (`grep -c "warning:"` on the xcodebuild output for `Spotter/` files → 0).
- [ ] **Step 3: Commit** `feat(app): add schedule and preferences stores with caching and live polling`

---

### Task 10: Tab shell with minimizing glass tab bar and search tab

**Files:**
- Create: `Spotter/App/AppTab.swift` (`enum AppTab: Hashable { case games, multiview, sources, settings, search }`), `Spotter/App/RootTabView.swift`
- Create: `Spotter/Features/Placeholders/MultiviewPlaceholderView.swift`, `SourcesPlaceholderView.swift`, `SettingsPlaceholderView.swift`, `SearchPlaceholderView.swift` — each a `ContentUnavailableView` naming the phase that delivers it (e.g. "Multiview arrives with playback").
- Modify: `Spotter/App/SpotterApp.swift` (root = `RootTabView`, `.preferredColorScheme(.dark)` default per spec §7)

**Interfaces:**
- Consumes: stores via `@Environment` (Task 9).
- Produces: `RootTabView` with `@State var selection: AppTab`; exposes `selection` to children through a `@Binding`-free approach: Games tab's sources banner switches tabs via an environment action `OpenTabAction` (`struct OpenTabAction { let open: (AppTab) -> Void }` in `Spotter/App/OpenTabAction.swift`, installed with `.environment`).

- [ ] **Step 1: Implement** `TabView(selection:)` with `Tab("Games", systemImage: "sportscourt", value: .games)`, `Tab("Multiview", systemImage: "rectangle.split.2x2", value: .multiview)`, `Tab("Sources", systemImage: "antenna.radiowaves.left.and.right", value: .sources)`, `Tab("Settings", systemImage: "gearshape", value: .settings)`, and `Tab(value: .search, role: .search)` (search field via `.searchable` inside the search tab's `NavigationStack`). Apply `.tabBarMinimizeBehavior(.onScrollDown)`. Confirm API names with Xcode `DocumentationSearch` if available (iOS 26 `Tab(role: .search)`, `tabBarMinimizeBehavior`).
- [ ] **Step 2: Verify** build succeeds; run on the iPhone 18 Pro simulator (ios-simulator-skill), screenshot showing four tabs + separate search button on the trailing side; save to `docs/screenshots/phase-1/tab-shell.png`.
- [ ] **Step 3: Commit** `feat(app): add tab shell with minimizing tab bar and search tab`

---

### Task 11: Games home, league list and game header

**Files:**
- Create in `Spotter/Features/Games/`: `GamesView.swift`, `DayPicker.swift`, `FilterChipRow.swift`, `FeaturedRow.swift`, `HeroGameCard.swift`, `LeagueRowView.swift`, `CompactGameCard.swift`, `LeagueGamesView.swift`, `GameDetailView.swift`, `GameHeaderView.swift`, `TeamColor.swift` (hex → `Color`, with fallback gray and minimum-contrast adjustment against dark background), `SourcesBanner.swift`, `GameRoute.swift` (`enum GameRoute: Hashable { case game(id: String), league(id: String) }`)
- Create: `Spotter/Preview Content/PreviewData.swift` (decodes a bundled copy of `header-nba.json` + `header-soccer-discovery.json` for previews)
- Modify: `RootTabView.swift` (Games tab → `GamesView`)

**Interfaces:**
- Consumes: `ScheduleStore`, `PreferencesStore` (Task 9); `HomeFeedBuilder`, `ScheduleDay`, `FeedFilter`, `HomeFeed` (Task 7); `OpenTabAction` (Task 10).
- Produces: `GameDetailView(gameID:)` and `GameHeaderView(game:)` — Phase 3 extends `GameDetailView` with the stream tabs and Watch button.

Behavior (spec §7.2, §7.3 header only):
- `GamesView`: `NavigationStack` with large title "Spotter"; toolbar/header `DayPicker` (segmented Today/Tomorrow); `FilterChipRow` (● Live toggle chip, then one chip per `availableSports`, horizontally scrolling, single-select sport, tapping the selected sport clears it); `SourcesBanner` ("Add an IPTV source to find streams" → `OpenTabAction(.sources)`) shown while no sources exist (Phase 1: always); `FeaturedRow` (horizontal `ScrollView` of `HeroGameCard`, hidden when empty); one `LeagueRowView` per row (header "`<abbr>` · N games ›" → `.league(id)`; horizontal `CompactGameCard`s). Feed recomputed with `HomeFeedBuilder.build` from store state, `Date.now`, `Calendar.current`.
- `.refreshable { await scheduleStore.refresh() }`; `.onAppear/.onDisappear` (and on feed change) call `scheduleStore.setLiveContentVisible(!feed.featured.filter(\.isLive).isEmpty || rows contain live)`.
- Problem text from `scheduleStore.refreshProblem` shown as a small inline note under the header.
- Context menus: league header → "Hide League" (`setHidden(true, …)`); any game card → "★ Favorite <Away>" / "★ Favorite <Home>" (label switches to "Remove <Team> from Favorites" when already favorite).
- `HeroGameCard`: gradient from away color → dark → home color, logos (`AsyncImage` with `logoDarkURL` ?? `logoURL`, placeholder = abbreviation in a circle), score when live/final else local start time (`startDate.formatted(date: .omitted, time: .shortened)`), live badge with `status.shortDetail`, league abbreviation + first national broadcast `shortName`, ★ if a favorite is involved. Glass treatment on the badge (`.glassEffect()` per `swiftui-liquid-glass` skill). Whole card is a `NavigationLink(value: GameRoute.game(id:))`.
- `CompactGameCard`: two lines (logo dot + abbreviation + score), footer status/time + first national (else first local) broadcast.
- `LeagueGamesView(leagueID:)`: vertical `List` of `CompactGameCard`-style rows for the selected day/filter.
- `GameDetailView(gameID:)`: `GameHeaderView` (gradient, logos, names, ★ toggle **per team** — favorites are set on teams, never on games, score/clock or start time, live badge, league, "National: …" and "Local: …" lines) + `ContentUnavailableView("Streams coming soon", systemImage: "tv", description: …)`. Marks live content visible while a live game is shown.
- Empty states: no games for the day/filter → `ContentUnavailableView` ("No games today" / "No live games right now" with a "Show all" button clearing filters).
- Accessibility: cards combine children with a label like "Lakers 87, Celtics 82, live, 3rd quarter 4:12"; star buttons labelled "Favorite Lakers"/"Unfavorite Lakers". Dynamic Type: no fixed font sizes.

- [ ] **Step 1: Implement** the views with `#Preview`s backed by `PreviewData` (Featured with live + scheduled, league rows, empty state, game header live and scheduled).
- [ ] **Step 2: Verify** previews render (Xcode `RenderPreview` if available) and `scripts/test.sh` passes.
- [ ] **Step 3: Simulator check** (ios-simulator-skill, iPhone 18 Pro, then iPad Pro 11-inch (M5)): app launches to Games with real ESPN data; switch Today/Tomorrow; toggle Live and a sport chip; open a league list; open a game; favorite a team and see it in Featured; hide a league and see its row disappear; scroll and confirm the tab bar minimizes. Save screenshots to `docs/screenshots/phase-1/` (`games-today.png`, `games-tomorrow.png`, `game-header.png`, `ipad-games.png`).
- [ ] **Step 4: Commit** `feat(games): add games home, league list and game header`

---

### Task 12: Phase wrap-up

**Files:**
- Modify: `AGENTS.md` (Status: Phase 1 → Done, Phase 2 → Next; Gotchas: FFmpegBuild resolved version, anything learned about ESPN/AetherEngine/Xcode), `docs/superpowers/plans/2026-11-17-phase-1-foundation-schedule.md` (all boxes checked)

- [ ] **Step 1:** `scripts/test.sh` → all package tests pass, `** BUILD SUCCEEDED **`.
- [ ] **Step 2:** `grep -rn "import UIKit" SpotterKit/Sources` → no matches. `grep -rnE "DispatchQueue|ObservableObject|@Published|foregroundColor\(|cornerRadius\(|NavigationView|DateFormatter" Spotter SpotterKit/Sources` → no matches.
- [ ] **Step 3:** Update `AGENTS.md`; commit `docs: mark phase 1 complete`.
- [ ] **Step 4:** Whole-phase review by a reviewer subagent (`openai/gpt-6-luna#max`) against the spec sections §6.1, §7.1, §7.2 and the Review Focus list; fix findings before Phase 2 planning.
