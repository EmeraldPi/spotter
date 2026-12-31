# Spotter — Design

Date: 2026-11-17
Status: Approved 2026-11-17

## 1. Intent

Spotter is a native Apple app that answers one question quickly: **"What games are on today or tomorrow, and which of my IPTV streams is showing them?"** The user brings their own IPTV service (M3U playlist or Xtream Codes login). Spotter pulls the sports schedule from ESPN's public (unofficial) site API, matches each game to the user's channels, and plays the chosen stream with AetherEngine — singly or several at once in Multiview.

Why: the goal is the shortest path from "what's on" to "it's playing". Every design choice should reduce taps between opening the app and watching a game.

Distribution: free, open source (public GitHub repo), possibly published on the App Store. It will never be monetized.

## 2. Goals, non-goals, anti-goals

**Goals (v1)**
- Schedule of games for today and tomorrow across all sports/leagues ESPN exposes.
- Ingest IPTV sources: M3U (URL) and Xtream Codes API; XMLTV EPG.
- Match games to channels three ways: **Broadcast network**, **Guide (EPG) listing**, **Channel name**.
- Play streams with AetherEngine; Multiview of up to 4 streams with exactly one tile audible.
- iPhone and iPad (iOS/iPadOS 26+) with Liquid Glass design.
- Architecture ready for a later tvOS target (shared package; no UIKit/iOS-only types in shared logic).

**Non-goals (v1, kept on a "later" list)**
- tvOS app (phase 2, after iOS works end to end).
- Game-start notifications, Live Activities, widgets, Picture in Picture, Siri/Shortcuts, iCloud sync.
- AirPlay video beyond what AetherEngine provides by default (Sodalite, built on AetherEngine, does support AirPlay, so this can be added later).

**Out of scope permanently (not planned for any version)**
- VOD / series content from Xtream — Spotter handles live channels only.
- DVR/recording, catch-up, or a full EPG grid guide.

**Anti-goals (would be a failure even if it "works")**
- Copying code from Rivulet (license incompatibility — see §4).
- A slow first screen: the schedule must be usable before IPTV data finishes loading, and without any source configured.
- Sending user data anywhere: no analytics, no backend, no third-party calls besides ESPN, the user's own IPTV/EPG servers, and team-logo URLs ESPN returns.
- Credentials stored outside the Keychain.

## 3. Constraints

- **Toolchain:** Xcode 27.2, Swift 6.4 (strict concurrency, Swift 6 language mode). Deployment target **iOS 26.0** (Liquid Glass). tvOS 26.0 later.
- **AetherEngine:** SPM `https://github.com/superuser404notfound/AetherEngine`, `from: "7.70.0"` (pin the exact resolved tag; it must be cited in About). Product `AetherEngine` only — do not add `AetherEngineSMB`, do not enable any optional traits (TrueHD/DTS:X/Dolby Vision FEL etc. are patent-encumbered). FFmpeg arrives as dynamically linked xcframeworks from `FFmpegBuild`; keep them dynamic. Keep the engine's `PrivacyInfo.xcprivacy`.
- **AetherEngine is LGPL-3.0 with an App Store exception.** If we ever modify the engine, publish those changes under LGPL. Write integration code from `docs/api.md`; do not copy its `Examples/` into Spotter.
- **ESPN API is unofficial and undocumented.** Expect shape variation per sport/league, missing fields, and occasional failures. All decoding must be tolerant (optional fields, unknown enum cases). No guarantees of permission — attribute ESPN in About, cache aggressively, poll only when needed.
- **License:** Spotter is **GPL-3.0 with an App Store / DRM exception**, following Sodalite (`github.com/superuser404notfound/Sodalite/blob/main/LICENSE`): a single root `LICENSE` file containing a short header (copyright holder, license statement), the exception granted under GPL §7 (permission to distribute through app stores and beta platforms such as the App Store and TestFlight despite their signing, DRM, redistribution and re-linking restrictions; applies only to the binary path; source obligations unchanged), then the full GPL v3 text. Exception wording adapted from Sodalite's with "Sodalite" → "Spotter". *Builder's call, flagged for owner review:* "GPL-3.0" means version 3 only (as Sodalite), copyright line "Copyright (C) 2026 EmeraldPi and Spotter contributors".
- **App Store submission is not a v1 requirement.** v1 must stay *eligible* (license exception, privacy manifest, no private APIs, disclosures in About), but submission work (App Store Connect metadata, screenshots, review notes) is out of scope.

## 4. Rivulet: reference, not source

Rivulet (`github.com/l984-451/Rivulet`) is licensed PolyForm Noncommercial 1.0.0 — incompatible with GPL. **No Rivulet code may be copied, pasted, or closely paraphrased into Spotter.** Agents may read it to understand approaches, then write original implementations. Ideas worth learning from (clean-room):

- `RivuletCore/IPTV/M3UParser.swift` — attributes handled (`tvg-id`, `tvg-name`, `tvg-logo`, `group-title`, `tvg-chno`, header `x-tvg-url`/`url-tvg`).
- `RivuletCore/IPTV/XtreamService.swift` — `player_api.php` endpoints, tolerant string/int JSON, `.ts` preferred with `.m3u8` fallback, `xmltv.php` guide URL, filtering `###` header entries.
- `RivuletCore/IPTV/XMLTVParser.swift` — streaming, gzip-aware parse, rolling time window.
- `RivuletCore/Scores/GameMatcher.swift` — normalize text, use only the first sentence of a programme description, require both teams in one line, ±4 h window, league hints from guide words.
- `Rivulet/Views/LiveTV/MultiStreamViewModel.swift` — one engine per tile, exactly one unmuted, recovery with backoff, max 4.

## 5. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **Chosen** | **Xcode project + local Swift package `SpotterKit`** | Logic testable with `swift test` (no simulator); tvOS becomes another target on the same package; Xcode file-system-synchronized groups keep `project.pbxproj` stable for agents. |
| Rejected | Generated project (XcodeGen/Tuist) + package | Avoids pbxproj conflicts but adds a tool every contributor must install; synchronized groups already solve most of it. |
| Rejected | Single app target, folders only | Fastest start, but tests need the simulator, tvOS must share files one by one, nothing keeps matching logic out of the UI. |

Platform order chosen: **iPhone/iPad first, Apple TV second.**
License chosen: **GPL-3.0 + App Store exception, clean-room implementation** (over PolyForm or mixed licensing).

## 6. Architecture

```
spotter/
├── Spotter.xcodeproj
├── Spotter/                 # iOS/iPadOS app target (SwiftUI only), synchronized group
├── SpotterTV/               # (phase 2) tvOS target
├── SpotterKit/              # local Swift package
│   ├── Package.swift
│   ├── Sources/
│   │   ├── SpotterModels/   # Game, Team, League, Sport, Broadcast, Channel, Programme, Source, StreamMatch
│   │   ├── ESPNClient/      # schedule fetch + decoding
│   │   ├── IPTVKit/         # M3U parser, Xtream client, XMLTV parser
│   │   ├── Matching/        # network alias table, three matchers, ranking, user overrides
│   │   ├── Storage/         # persistence + Keychain
│   │   └── Playback/        # AetherEngine wrapper, multiview session model
│   └── Tests/               # Swift Testing, fixture files (sample ESPN JSON, M3U, XMLTV)
├── docs/superpowers/        # specs and plans
├── AGENTS.md
└── LICENSE / COPYING
```

- **UI pattern:** SwiftUI MV with `@Observable` stores (no view models per screen unless a screen earns one). App-level stores: `ScheduleStore`, `SourcesStore`, `MatchStore`, `MultiviewSession`, `PreferencesStore`. Injected via `@Environment`.
- **Concurrency:** parsers and network clients are actors or `Sendable` value-type pipelines; heavy parsing (large M3U/XMLTV) off the main actor; UI stores on `@MainActor`.
- **Shared-code rule:** nothing in `SpotterKit` imports UIKit; `Playback` may import AetherEngine and SwiftUI (AetherEngine's `AetherPlayerSurface` is SwiftUI) so tvOS can reuse it.

### 6.1 Schedule (ESPNClient)

- Discovery + schedule in one call per sport: `https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=<sport>&dates=<yyyyMMdd>-<yyyyMMdd>` with today–tomorrow in the **device's local time zone**. Sports list: a built-in list of ESPN sport slugs (football, basketball, baseball, hockey, soccer, …) — builder confirms which slugs the header endpoint accepts.
- From the response, build `League` (id, slug, name, abbreviation, sport) and `Game` (ESPN event id, league, start date, status: scheduled/live/final/postponed, period/clock text, home/away `Team` with id, names, abbreviation, colors, logo URL, score, and `broadcasts` with network name + market national/local).
- If the header endpoint omits broadcasts for some leagues, fall back to the per-league scoreboard `site.api.espn.com/apis/site/v2/sports/{sport}/{league}/scoreboard?dates=yyyyMMdd` for those games (builder verifies during implementation).
- Refresh: on launch, on foreground if older than 5 min, pull-to-refresh, and every 30 s **only** while any live game is visible (home with live games, or a live game page). Cache last response on disk so the app opens instantly.
- Games that ended more than ~3 h ago drop out of Featured but stay in league rows as "Final".

### 6.2 IPTV sources (IPTVKit)

- **Source** = one provider: either `m3u(url)` or `xtream(server, username, password)`, plus optional guide URL override, display name, enabled flag. Multiple sources supported.
- **M3U:** download, parse `#EXTINF` attributes (tvg-id, tvg-name, tvg-logo, group-title, tvg-chno) and header guide URL. Treat entries with VOD-looking groups/extensions as non-live and skip them where reliably detectable.
- **Xtream:** `player_api.php?username&password` (auth check), `action=get_live_categories`, `action=get_live_streams`; stream URL `{server}/live/{user}/{pass}/{stream_id}.ts` with `.m3u8` fallback; guide `{server}/xmltv.php?username&password`. Ignore VOD/series endpoints. Tolerate numbers-as-strings.
- **XMLTV:** streaming parse (do not load whole document into a DOM), gzip support, keep only programmes overlapping **now − 6 h … end of tomorrow**. Map programmes to channels via `tvg-id` = XMLTV channel id, falling back to normalized display name.
- **Refresh:** channels daily (or on demand), guides every 4 h (or on demand / pull-to-refresh). Cached to disk; app never blocks on refresh.
- **Credentials:** Xtream password and any credential-bearing URLs stored in Keychain; other source fields in app storage.

### 6.3 Matching

Output per game: three ranked lists — `broadcast`, `guide`, `name` — of `StreamMatch(channel, source, score, reasons)`. A channel can appear in more than one list; each list item notes which other lists it is also in ("also in Guide").

1. **Broadcast network.** Built-in alias table (JSON resource in `Matching`) mapping ESPN network names to channel-name patterns, e.g. `ESPN` → `ESPN`, `ESPN HD`, `US: ESPN FHD`, `ESPN (East)`; must not match `ESPN2`/`ESPNU`/`ESPN Deportes` for `ESPN`. Covers major US national networks (ABC, CBS, NBC, FOX, ESPN family, TNT/TBS/truTV, FS1/FS2, NFL Network, NBA TV, MLB Network, NHL Network, Big Ten, SEC Network, ACC Network, CBSSN, USA, Peacock/Prime/Netflix-style streaming names as non-matchable). Regional/local networks matched by normalized name. Split into **National** and **Local** by ESPN market type.
2. **Guide listing.** For channels whose current/upcoming programmes overlap the game window (start −30 min … start +4 h): normalize text (lowercase, strip punctuation, word boundaries), use title + first sentence of description, require **both teams** to appear (full name, short name, nickname, location+nickname, or abbreviation ≥ 2 letters as a whole word), and the programme to start within ±4 h of game start. Prefer live airings over replays (titles with "replay", "encore", "classic" rank lower). League words in the guide category/title break ties between same-city teams.
3. **Channel name.** Event-style channels (e.g. `NBA LEAGUE PASS 07 | LAL vs BOS`, `PPV 3: Lakers @ Celtics`): both teams present in the channel name using the same team-token rules. Optional league hint from group-title.

**User overrides** (persisted, take priority): long-press a stream → "Always use this for <network>" (pins channel to a network alias for that source) or "Wrong game" (excludes channel for that game id). Overrides apply on the next match pass.

**Ranking within a list:** override pins first, then score, then HD/FHD over SD, then source order. "Watch" button plays the top item from the first non-empty list in order Broadcast → Guide → Name.

Matching runs off-main whenever schedule, channels, or guides change; results cached per game id.

### 6.4 Playback (Playback)

- Single-stream player: full-screen `AetherPlayerSurface`, live load options per `docs/api.md`, subscribe to live recovery signals before first load, auto-retry with backoff, show a non-blocking error with "Try next stream" (next item in the match list).
- Controls: play/pause, mute, close, "Add to Multiview", stream info (channel, source). Keep screen awake while playing. Audio session `.playback`.
- **Multiview:** `MultiviewSession` owns up to 4 tiles, each with its own engine instance (secondary output role per AetherEngine docs). Exactly one tile has audio; tap a tile to move audio there. Layouts: **Grid** and **Focus** (one large + rest small). iPhone portrait: max 2 (stacked); iPhone landscape and iPad: up to 4. Long-press a tile: swap stream / remove. Each tile shows a small overlay with teams and score. Idle engines are stopped.

### 6.5 Persistence (Storage)

- Small structured data (sources minus secrets, favorites, hidden leagues, league order, overrides): SwiftData or Codable files — builder's call; prefer whichever keeps `SpotterKit` testable without a running app.
- Large caches (channels, guide window, last ESPN response): files in Caches directory.
- Secrets: Keychain.

## 7. UI (iPhone/iPad)

Dark appearance first (team colors and glass read better on dark); support light mode without special art.

### 7.1 Tabs
`TabView` with Liquid Glass tab bar that minimizes on scroll (`tabBarMinimizeBehavior(.onScrollDown)`), and a **separate search tab role** rendered as the floating search button on the trailing side that expands into a floating search field (iOS 26 `Tab(role: .search)`).

Tabs: **Games**, **Multiview**, **Sources**, **Settings**, + **Search**.

### 7.2 Games (home)
- Large title "Spotter" with a **Today / Tomorrow** segmented control.
- Filter chip row (horizontal scroll): **● Live** toggle + one chip per sport present that day. Sport chips narrow league rows and Featured.
- **Featured** row: large hero cards (team colors gradient, logos, score or start time, live badge with clock, league + national network, "N streams ›"). Contents: live games first, then upcoming games involving favorite teams, sorted by start time; max ~10. Hidden leagues are excluded unless a favorite team is playing.
- **League rows:** one per league with games that day, default order by game count, user-reorderable. Each row scrolls horizontally with compact cards (two teams, score/time, network). Header "NBA · 8 games ›" opens a vertical full list for that league.
- Long-press a league header → Hide league. Long-press a game card → ★ Team A / ★ Team B.
- Empty states: no sources → schedule still shows, banner "Add an IPTV source to find streams". No games → friendly message.

### 7.3 Game page
- Header: team-color gradient, logos, names with ★ toggle per team, score/clock or start time, live badge, league + national and local networks. Big **Watch** button (best match). ⊞ opens Multiview.
- Segmented tabs: **Broadcast · n**, **Guide · n**, **Name · n** (opens on first non-empty, in that order). Broadcast tab sectioned National / Local.
- Rows: channel logo, channel name, guide "now" text (Guide tab) or group/source, "also in X" tags, ＋ (add to Multiview). Tap row → play. Long-press → Always use for <network> / Wrong game.
- No matches → message + button that opens Search prefilled with team names (searching channels).
- Live score refreshes every 30 s while open.

### 7.4 Multiview tab
Current session tiles (or empty state explaining how to add from a game page). Grid/Focus toggle, tile interactions per §6.4. (iOS redesigned 2026-12-31: see the decision log.)

### 7.5 Sources tab
List of sources with status (channel count, last refresh, guide status, errors). Add source flow: choose M3U or Xtream → fields → validate (Xtream auth / M3U fetch) → save. Edit, refresh now, enable/disable, delete. Optional guide URL override.

### 7.6 Search
Searches teams (from schedule; result rows offer ★ and open next game), games, and channels (all sources; tap to play).

### 7.7 Settings
Favorites (reorder/remove), Hidden leagues (unhide), League order, Appearance (system/dark/light), Refresh intervals (sensible defaults, optional), and **About**:
- App version, GPL-3.0 + App Store exception notice, link to source repo.
- Data: "Schedule data from ESPN. Spotter is not affiliated with ESPN." Spotter provides no content; users supply their own IPTV service.
- **Open-source disclosures** per AetherEngine `docs/licensing.md`: AetherEngine (LGPL-3.0 + App Store exception, link to the exact tag built against); FFmpeg LGPL-2.1-or-later with link to the FFmpegBuild release source, plus dav1d (BSD-2-Clause), zimg (WTFPL), libzvbi (LGPL-2.0+/MIT parts) — full license texts reproduced from FFmpegBuild `LICENSES/`; libdovi (MIT); Anime4K (MIT, © 2019–2021 bloc97). License texts bundled as resources.
- **Built with agent skills:** credit `github.com/dpearson2699/swift-ios-skills` and `github.com/conorluddy/ios-simulator-skill` (and Superpowers), with links.

## 8. tvOS (phase 2, design notes only)

Same `SpotterKit`. Top tab bar (system tvOS style) with Search as its own tab; focus-driven cards; game page and Multiview adapted for the Siri Remote (each tile has its own buttons). Requires installing a tvOS simulator runtime. Planned separately after iOS v1 works.

## 9. Testing

- `SpotterKit` unit tests (Swift Testing) with recorded fixtures: ESPN header responses for several sports, M3U samples (including messy names, VOD entries, `###` headers), Xtream JSON with string/int mix, XMLTV (gzip and plain, multi-day). Matching gets the most tests: true positives, near-misses (`ESPN` vs `ESPN2`, same-city teams across leagues, replays).
- App: SwiftUI previews with fixture data; build and smoke-run on the iOS simulator (ios-simulator-skill) for each feature; screenshots for visual checks.
- No live network in unit tests.

## 10. Process

- Development tracked in `AGENTS.md` (status, conventions, rules incl. the Rivulet clean-room rule and model assignments: coding subagents `claude-agent/sonnet` (Sonnet 5.5), research `opencode-go/muse-spark-1.3-contributor`, review `openai/gpt-6-luna#max`).
- Superpowers workflow: this spec → implementation plan (`docs/superpowers/plans/`) → subagent-driven development → reviews → finish branch.

## 11. Left to the builder

- Exact ESPN sport slug list and response field paths (verify against live responses, then freeze as fixtures).
- SwiftData vs Codable files for small persistent data.
- Exact network alias table contents beyond the list in §6.3.
- Visual polish details (spacing, typography, animations) within the layouts above.
- App icon (placeholder acceptable for v1).
- Bundle identifier and team signing (use a placeholder; user sets their team).
