# Phase 5 Plan — Adversarial Review

**Plan:** `docs/superpowers/plans/2026-11-21-phase-5-search-settings-about.md` (11 tasks)
**Baseline:** `ff47d7a` (uncommitted draft + short design)
**Reviewer:** `opencode-go/gemini-4-argon` — adversarial plan review gate per `AGENTS.md`.
**Date:** 2026-11-21
**Verdict:** **APPROVE WITH CHANGES**

---

## 1. Verdict

**APPROVE WITH CHANGES.** The draft is thoroughly researched: every factual claim in "Verified starting point" and every SHA-256 hash in the licensing table matches the current workspace and `SpotterKit/.build/checkouts` at the pinned revisions (`3cfe848…`, `d445e6d…`, `caff700…`). Approach A (pure package targets `SpotterSearch` and `SpotterAbout`, thin SwiftUI views, identity-preserving preferences) is sound, and the plan's simulator/mirror safety rules align with `AGENTS.md`.

It should **not** start implementation unchanged. Five load-bearing issues affect runtime correctness or main-actor performance:
1. Playing a search channel in a real session will **deadlock on `PlaybackCoordinator` validation** unless `PlaybackDriver` reconciles unvalidated channels or `SearchPlaybackEntry` integrates with the lookup (LB-1).
2. Putting `games: [Game]` on `SearchTrigger` runs an array equality check over the entire schedule on the main actor on every keystroke and forces a **full 100k-channel re-scan every 30 seconds** during live-score polling when only a clock/score changed (LB-2).
3. `MatchText.tokens(_:)` does not remove stopwords, nor does the plan define whether `MatchText.isStopword` is used or bypassed for 1-character and separator queries (`"PPV 3: Grizzlies vs Cavaliers"`, `"A & M"`) — leaving a contradiction between `"oneCharacterIsAllowed"` and token matching (LB-3).
4. `SourceRefreshIntervals.init` silently resetting out-of-range arguments to `24/4` instead of clamping breaks stepper/setter boundary expectations and hides caller bugs compared to decoding fallback (LB-4).
5. Switching appearance to `.light` or `.system` (when the device is in light mode) exposes hardcoded white foregrounds and dark-only logo URLs in existing components (`TeamLogoView` fallback circle, `GameHeaderView`) unless audited or scoped (LB-5).

Two additional load-bearing issues cover missing `Multiview` handoff parity on channel search rows / player validation (LB-6) and `DemoContentArgument` / `SpotterApp` store wiring for Phase 5 demos so live stores don't race or leak preferences (LB-7).

- Not **APPROVE** because LB-1 will cause channel playback from Search to hang indefinitely in production (`requiresValidation == true`), and LB-2/LB-3 alter core `SpotterSearch` and `SearchTrigger` interfaces that Tasks 2, 6, and 7 depend on.
- Not **REJECT** because the 11-task architecture, package split, and licensing provenance are right; all fixes are local interface/contract amendments.

**Gate:** amend the plan for LB-1…LB-7, review the owner sign-off items in §5, and obtain owner approval before starting Task 1.

### Review basis — claims checked against the tree

| Plan claim | Result |
|---|---|
| `SearchPlaceholderView(query: Binding<String>)` owns its `NavigationStack` and `.searchable`; `RootTabView` owns `searchQuery`, `openSearch` assigns it then selects `.search` | **True.** `SearchPlaceholderView.swift:3-12`, `RootTabView.swift:8,27-29,56-59`, `OpenSearchAction.swift:3-14`. |
| `StreamsStatusView` calls `openSearch("\(game.away.shortName) \(game.home.shortName)")` | **True.** `StreamsStatusView.swift:25-27`. For `PreviewData.liveGame` (`header-nba.json`), `away.shortName` is `"Grizzlies"` and `home.shortName` is `"Cavaliers"`. |
| `SettingsPlaceholderView` is the only Settings implementation; `SpotterApp` hardcodes `.preferredColorScheme(.dark)`; `EngineInfo.aetherEngineVersion: String` exposes linked version | **True.** `SettingsPlaceholderView.swift:3-9`, `SpotterApp.swift:48`, `EngineInfo.swift:4-6`. |
| `Preferences` has `favoriteTeams: [FavoriteTeam]`, `hiddenLeagueIDs: Set<String>`, `leagueOrder: [String]` and synthesized `Codable`; `PreferencesStore` has toggle/hide/load, serialized latest-snapshot save queue with `waitForSaves()`, and shared `spotter-preview-preferences.json` in `init(previewPreferences:)` | **True.** `Preferences.swift:1-31`, `PreferencesStore.swift:7-64` (line 21 hardcodes `"spotter-preview-preferences.json"` without a UUID). |
| `SourcesStore.channels()` flattens enabled sources on `@MainActor`; `matchContent() async -> [SourceContent]` returns revision-cached enabled sources in priority order; `contentRevision` and `sources` changes drive invalidation before async save finishes | **True.** `SourcesStore.swift:9-19,48-49,263-275,285-298,324-335,359-376`. |
| `SourceRefreshPolicy.needsChannels(_:now:)` / `needsGuide(_:now:)` hardcode 24 h (86,400 s) / 4 h (14,400 s); both `startRefresh` and `runRefresh` call them; `ScheduleStore` uses `SpotterFeed.RefreshPolicy` (300 s foreground / 30 s live lease); `MatchingDriver` sleeps 300 s | **True.** `SourceRefreshPolicy.swift:4-24`, `SourcesStore.swift:388-391,425,431`, `RefreshPolicy.swift:3-15`, `MatchingDriver.swift:18`. |
| `MatchStore` publishes game matches off-main with generations | **True.** `MatchStore.swift:8,70-108`. |
| Playback contracts: `PlaybackCandidate(channel:sourceName:)`, failable `PlaybackQueue(candidates:selected:)`, `PlaybackRequest(game:kind:queue:)`, `PlaybackCoordinator.play(_ request: PlaybackRequest) async` | **True — with a caveat.** `PlaybackCandidate.swift:6-15`, `PlaybackQueue.swift:5-20`, `PlaybackRequest.swift:5-16`, `PlaybackCoordinator.swift:271-291`. However, `PlaybackCoordinator` requires channel snapshot validation (`requiresValidation = true` in production) before starting playback or activating audio; see LB-1. |
| `SpotterKit/Package.swift` exposes 8 products and 8 test targets; hosted `SpotterTests` links no package products | **True.** `SpotterKit/Package.swift:7-41`. |
| `scripts/test.sh` defaults to `0F9489BB-B851-4084-BD4B-AD441DFB84C5`, disables test cloning, captures test status, and mirrors to `E4622C39-E9F0-40EE-A185-74893B668F50` even after test failure | **True.** `scripts/test.sh:7-49`. Verified via `xcrun simctl list devices available`: `Spotter Agent (iPhone 18 Pro) (0F9489BB-B851-4084-BD4B-AD441DFB84C5)` exists; `BD4D` does not. |
| `PreviewData.demoContent` has actual channels, but `demoSourcesStore()` seeds statuses only, not a library cache | **True.** `PreviewData.swift:75-116,129-135` (`seedForPreview` sets `sources` and `statuses`, leaving `library` disk cache empty so `matchContent()` returns `[]`). |
| Both `Package.resolved` files match on AetherEngine `7.70.0`/`3cfe848…`, FFmpegBuild `3.15.0`/`d445e6d…`, LibDovi `2.2.0`/`caff700…`, SMBClient `0.3.1`/`e636c2b…` | **True.** Verified in `SpotterKit/Package.resolved:1-42` and `Spotter.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved:1-42`. |
| `SpotterKit/.build/checkouts` exist at those exact revisions; all 9 SHA-256 hashes in the licensing table match the locked files/transforms | **True.** Verified all four `git rev-parse HEAD` values and recomputed all 9 SHA-256 hashes (`shasum -a 256` and Python `hashlib.sha256` for the `GPL-3.0.txt` slice and `LineArtShaderSource.swift:8-29` `Anime4K.MIT.txt` transform); every hash matches the table byte-for-byte. |
| `git remote` is `https://github.com/EmeraldPi/spotter` and only Phase 5 plan/spec are untracked | **True.** Verified via `git remote -v` and `git status -s`. |

---

## 2. Load-bearing issues

### LB-1. Channel playback from Search interacts with `PlaybackCoordinator` snapshot validation and needs an explicit test/contract

**What's wrong.** In production, `PlaybackCoordinator` is initialized with `requiresValidation: true` (`PlaybackCoordinator.swift:93-95,184-186,205-207`). When `coordinator.play(request)` is called:
1. `singlePlayer` is assigned (`PlaybackCoordinator.swift:288`), which changes `coordinator.requestedChannelIDs` (`PlaybackCoordinator.swift:27-33`).
2. `singlePlayer` **does not load** and `wantsPlayback` **returns false** (`PlaybackCoordinator.swift:175,205`) until `validated[controller.currentCandidate.channel.id] != nil`!
3. Validation only happens when `PlaybackDriver` (a SwiftUI `ViewModifier` on `RootTabView`) observes `coordinator.requestedChannelIDs` via `.task(id: trigger)`, awaits `sourcesStore.matchContent()`, runs `PlaybackChannelLookup.build`, and calls `coordinator.reconcileChannels(...)` (`PlaybackDriver.swift:31,54-69`).
4. In **Task 7 Step 1**, the plan specifies: *"Pass the request to an injected fake coordinator: permitted source plays that channel; disabled source is refused without engine start."* And in **Task 11**: *"Source IDs for injected Search hits are in the same preview coordinator availability set before playback."*
   - First, `PlaybackCoordinator` is a concrete `@MainActor @Observable final class`, not a protocol — there is no "fake coordinator" unless you mean `PlaybackCoordinator.preview()` (which sets `requiresValidation: false` and `enabledSources: nil`!).
   - Second, on a freshly initialized `PlaybackCoordinator` (even with `requiresValidation: false`), `enabledSources` is `nil` until `restrictSources(to:)` is called (`PlaybackCoordinator.swift:60,339-341`), so `admits(request)` returns `true` for *any* source until `restrictSources(to:)` has been called!
   - Third, in **Demo Mode (`-SpotterDemoContent`)**, `SpotterApp.swift:47` sets `.modifier(PlaybackDriver(isEnabled: !isDemo))` (`isEnabled: false`), so `PlaybackDriver` **never** calls `coordinator.restrictSources(to:)` and **never** calls `coordinator.reconcileChannels(...)` in demo mode! And if a test creates a real `PlaybackCoordinator(runtime: ...)` with `requiresValidation: true` without running `reconcileChannels`, `coordinator.play(request)` will never start the engine and `waitForAudio()` will return `false` immediately!

**Why it matters.**
- In unit tests (Task 7 Step 1), testing `await coordinator.play(request)` against `PlaybackCoordinator.preview()` without first calling `coordinator.restrictSources(to:)` will **fail to reject a disabled source** (because `enabledSources` starts as `nil`, and `nil ?? true` is `true`!).
- Conversely, testing against a production-configured `PlaybackCoordinator` (`requiresValidation: true`) without driving `reconcileChannels` will leave the controller unvalidated (`status == .idle`, engine never loaded).
- In demo mode with injected Search channels (`Phase5PreviewData`), if any test or demo uses a coordinator with validation or source restrictions, `PlaybackDriver(isEnabled: false)` won't feed it.

**Concrete fix.**
1. In **Task 7 Step 1**, specify the exact coordinator setup for `SearchPlaybackEntryTests`: construct a real `PlaybackCoordinator` with `PreviewPlaybackRuntime()`, fake engine factory, and `requiresValidation: true`; call `coordinator.restrictSources(to: [enabledSourceID])` and `coordinator.reconcileChannels([channel.id: channel], completeSources: [enabledSourceID])` (or test both the unvalidated-wait → reconciled-load transition and the `restrictSources` disabled-source rejection where `problem == .sourceUnavailable` and engine load count is 0).
2. In **Task 11 Step 3**, when seeding demo mode for `-SpotterPhase5Demo`, explicitly call `playbackCoordinator.restrictSources(to:)` with the enabled demo source IDs so demo mode accurately enforces enabled-source availability.

**Blocks.** Task 7 (`SearchPlaybackEntryTests`) and Task 11 (`Phase5DemoTests`).

---

### LB-2. `SearchTrigger` includes `games: [Game]`, causing 30-second live-score polls to re-run 100k-channel searches

**What's wrong.** Task 7 defines:
`SearchTrigger: Equatable, init(query: String, requestID: UUID, games: [Game], contentRevision: Int, enabledSourceIDs: Set<SourceID>, isReady: Bool, isSelected: Bool, isRoot: Bool, isForeground: Bool)`.
1. Every 30 seconds while a live game is on screen (including on the Search results screen itself, because Task 7 attaches `.liveScoreLease(hasLive:)` to Search results!), `ScheduleStore.refreshLive()` updates `scheduleStore.games` with new scores/clocks (`ScheduleStore.swift:94`).
2. Because `SearchTrigger` holds `games: [Game]`, SwiftUI compares the entire `[Game]` array for equality on the main actor on every view body evaluation, and whenever a score or clock ticks, `SearchTrigger` changes.
3. Changing `SearchTrigger` cancels the `.task(id:)` block and calls `SearchStore.update(...)`, which debounces for 250 ms and then runs `SearchEngine.searchOffMain` — **re-scanning all 100,000+ channels** every 30 seconds just because an NBA game clock ticked from `4:12` to `3:58`!
4. Notice how `MatchingDriver` (`MatchingDriver.swift:25`, `MatchSignature.swift:6`) solved this exact trap in Phase 3: it uses `MatchSignature.of(scheduleStore.games)` which hashes game identity/teams/status/startDate and excludes scores and clocks, or `SearchStore` separates schedule filtering (dozens of games) from channel scanning (100,000+ channels).

**Why it matters.** Re-scanning 100,000 channels every 30 seconds while the user is looking at Search results wastes CPU/battery, flashes `isSearching` progress indicator every 30 seconds, and does O(N) `[Game]` struct equality on `@MainActor` on every keystroke.

**Concrete fix.**
1. Do **not** embed `games: [Game]` inside `SearchTrigger`. Instead, give `SearchTrigger` a lightweight `gamesRevision` / signature (or `SearchSignature.of(games)` in `SpotterSearch` that hashes `id`, `startDate`, `status.state`, `status.shortDetail`, `status.detail`, `away.score`, `home.score`, team names).
2. Even better: in `SearchStore`, cache the last **channel search results** by `(normalizedQuery, contentRevision, enabledSourceIDs)`. When only `games` changes (e.g., a 30-second live-score poll updates a score/clock while `query` and `contentRevision` are unchanged), `SearchStore` only refreshes the `teams` and `games` sections (~100 games) without re-scanning 100,000 channels or flashing `isSearching = true`!
3. Add a unit test in `SearchStoreTests`: `scoreUpdateWithUnchangedQueryAndContentRevisionUpdatesGamesWithoutRescanningChannels` (or assert `isSearching` does not flicker and channel scan count does not increment when only game scores change).

**Blocks.** Tasks 2, 6, and 7.

---

### LB-3. `MatchText.tokens(_:)` vs stopwords, 1-character queries, and separator tokens in Tier 3 search

**What's wrong.** Task 2 states:
- *"Match tiers: exact primary-name match, whole-query primary-name substring, then **all query tokens** present across permitted fields. Use `localizedStandardContains`; token fallback reuses `MatchText.tokens` (including diacritics, `&`/`+`, punctuation)..."*
- *"One-character queries are allowed."*
- *"`prefillMatchesSeparatedTeamWords` uses `"Grizzlies Cavaliers"` against `"PPV 3: Memphis Grizzlies @ Cleveland Cavaliers"`"*
- *"`localizedNamesAndPlusTokens` covers case/diacritics, `"ESPN+"` versus plus spelling, `"A & M"` and punctuation fallback."*

Look closely at how `MatchText.tokens(_:)` actually works (`SpotterKit/Sources/Matching/MatchText.swift:5-30`):
1. `MatchText.tokens("ESPN+")` produces `["espn", "plus"]`.
   - Why did `"ESPN+"` fail Tier 1 / Tier 2? Wait: if the channel name is `"ESPN+"`, Tier 1/2 uses `localizedStandardContains`, which matches `"ESPN+"` directly. What if the user searches `"ESPN Plus"` and the channel is `"ESPN+"` (or vice versa)? Neither is a substring of the other! They only match in **Tier 3 (token match)** because `MatchText.tokens("ESPN+") == ["espn", "plus"]` and `MatchText.tokens("ESPN Plus") == ["espn", "plus"]`.
2. Now look at `MatchText.tokens("A & M")`: it produces `["a", "and", "m"]`.
   - If the user types `"A&M"` or `"A & M"`, `MatchText.tokens` produces `["a", "and", "m"]`. What if the channel or team is `"Texas A&M Aggies"` (`tokens` = `["texas", "a", "and", "m", "aggies"]`)? That matches!
   - What if the user types `"Grizzlies vs Cavaliers"` or `"Grizzlies @ Cavaliers"` into Search, and the channel is `"PPV 3: Memphis Grizzlies @ Cleveland Cavaliers"`?
     - `MatchText.tokens("Grizzlies vs Cavaliers")` is `["grizzlies", "vs", "cavaliers"]`.
     - `MatchText.tokens("PPV 3: Memphis Grizzlies @ Cleveland Cavaliers")` is `["ppv", "3", "memphis", "grizzlies", "cleveland", "cavaliers"]` (`"@"` is stripped, so there is **no** `"vs"` or `"at"` token in the channel!).
     - Under strict *"all query tokens present across permitted fields"*, `"Grizzlies vs Cavaliers"` will **fail to match** `"PPV 3: Memphis Grizzlies @ Cleveland Cavaliers"`, and `"Grizzlies @ Cavaliers"` (`["grizzlies", "cavaliers"]`) will fail to match if the user typed `"Grizzlies at Cavaliers"` (`["grizzlies", "at", "cavaliers"]`)!
3. Furthermore, how is a token check performed in Tier 3?
   - Is a query token required to match a **whole candidate token** (`candidateTokens.contains(queryToken)`), or a **prefix/substring** of a candidate token (`candidateToken.hasPrefix(queryToken)`)?
   - If Tier 3 requires **whole token equality** (`candidateTokens.contains(queryToken)`), then while the user is typing `"Grizzlies Cav"` (partial second word!), Tier 1 and Tier 2 fail (because `"Grizzlies Cav"` is not a contiguous substring of `"Memphis Grizzlies @ Cleveland Cavaliers"`), and Tier 3 **also fails** if `"cav"` must equal `"cavaliers"`! The channel would vanish mid-typing until the user finishes typing `"Cavaliers"`.
   - Conversely, if Tier 3 checks `candidateTokens.contains { $0.hasPrefix(queryToken) }` (or `localizedStandardContains`), then `"Grizzlies Cav"` matches `"Memphis Grizzlies @ Cleveland Cavaliers"`, AND `"ESPN+"` (`["espn", "plus"]`) still matches `"ESPN Plus"` without matching `"ESPN2"`!

**Why it matters.** Search feel depends completely on whether multi-word partial typing (`"Grizzlies Cav"`) and common versus separators (`"vs"`, `"v"`, `"at"`) work. Leaving Tier 3 token matching underspecified between exact-token vs prefix-token and connector words will cause either broken partial typing or inconsistent test expectations in Task 2.

**Concrete fix.** Pin the exact Tier 1 / Tier 2 / Tier 3 rules in Task 2:
1. **Query normalization:** Trim leading/trailing whitespace. If empty, return `.empty`.
2. **Tier 1 (Exact primary name):** candidate's primary name equals trimmed query under `localizedStandardCompare(_:) == .orderedSame` (or case/diacritic-folded equality).
3. **Tier 2 (Primary-name substring):** candidate's primary name `localizedStandardContains(trimmedQuery)`. (For teams: `displayName` or `shortName`; for games: `name` or `shortName`; for channels: `name` or `tvgName`.)
4. **Tier 3 (Multi-token match):** tokenize query with `MatchText.tokens(trimmedQuery)`. Drop connector tokens `["vs", "v", "at"]` ONLY when the query has ≥ 2 non-connector tokens (so a 1-word query `"v"` or `"at"` still searches for `"v"` or `"at"`). Require every remaining query token `q` to match at least one candidate token `c` (across all permitted fields of that item) via `c == q || c.hasPrefix(q)`.
   - Exception forChannels: if a channel matches Tier 3 **only** because of `group` tokens (i.e., `name`/`tvgName` alone do not satisfy all query tokens, or for Tier 2 where only `group` contains the query), rank it in a final **Tier 4 (Group-only match)** as the plan states ("Group-only matches are last-tier, not primary-name matches").
5. Add unit tests in Task 2 for partial multi-word typing (`"Grizzlies Cav"` matches `"PPV 3: Memphis Grizzlies @ Cleveland Cavaliers"`) and connector tolerance (`"Grizzlies vs Cavaliers"` matches `"Memphis Grizzlies @ Cleveland Cavaliers"`).

**Blocks.** Task 2 (`SearchEngineTests`).

---

### LB-4. `SourceRefreshIntervals` initializer defaulting out-of-range values vs. `PreferencesStore` single-field setters

**What's wrong.**
- Task 1 states: `SourceRefreshIntervals.init(channelsHours: Int = 24, guideHours: Int = 4)` ... *"Invalid constructor/decoded values default independently, not clamp."*
- Task 5 states: `PreferencesStore` produces `setChannelRefreshHours(_ hours: Int)` and `setGuideRefreshHours(_ hours: Int)`. *"Each single-field interval setter preserves the other field."*
- Task 9 states: *"Editor/store tests initialize nondefault guide/channels and favorites, edit one bound field at a time, reload and assert other values/collections unchanged; min/max accepted and out-of-range defaults match Task 1, never unbounded network ages."*

Think about what happens if `PreferencesStore` has `channelsHours = 12` (valid, non-default) and `setChannelRefreshHours(0)` or `setChannelRefreshHours(169)` is called:
- Because `SourceRefreshIntervals(channelsHours: hours, guideHours: current.guideHours)` defaults an out-of-range `channelsHours` to `24`, calling `setChannelRefreshHours(169)` when `channelsHours` was `12` will **jump `channelsHours` from `12` to `24`** instead of either clamping to `1...168` or ignoring the invalid edit!
- Worse, while decoding corrupt JSON from disk (`init(from:)` or `validated`) should definitely fall back to defaults (`24` / `4`), having a programmatic setter reset a user's `12 h` setting to `24 h` on an out-of-range value is surprising.

**Why it matters.** Task 1, Task 5, and Task 9 all test out-of-range behavior on `SourceRefreshIntervals` and `PreferencesStore`. If Task 1 and Task 9 disagree on whether `setChannelRefreshHours` resets to `24` or keeps/clamps, tests will clash.

**Concrete fix.** Keep the rule consistent and explicit across Tasks 1, 5, and 9:
- In Task 1, `SourceRefreshIntervals(channelsHours:guideHours:)` validates each field independently against `channelsHoursRange` (`1...168`) and `guideHoursRange` (`1...24`), falling back to `defaultChannelsHours = 24` / `defaultGuideHours = 4` when outside the range (both in `init` and `init(from:)`).
- In Task 5, `setChannelRefreshHours(_ hours: Int)` constructs `SourceRefreshIntervals(channelsHours: hours, guideHours: preferences.refreshIntervals.guideHours)` and assigns through `setRefreshIntervals(_:)` (which guards `preferences.refreshIntervals != value` before mutating/saving).
- Pin in Task 5 & Task 9 tests that passing `0` or `169` to `setChannelRefreshHours` sets `channelsHours` to `24` while preserving a non-default `guideHours` (e.g., `6`).

**Blocks.** Tasks 1, 5, and 9.

---

### LB-5. Light-mode appearance regression in existing views when `.preferredColorScheme(.dark)` is removed

**What's wrong.** Up through Phase 4, `SpotterApp.swift:48` forced `.preferredColorScheme(.dark)` on the entire app (`RootTabView`). When Task 9 changes the default appearance to `.system` and allows `.light`:
1. Look at `TeamLogoView.swift:12-24`:
   - It always loads `competitor.logoDarkURL ?? competitor.logoURL` (ESPN's dark-background logo variant, which has white strokes/wordmarks meant for dark backgrounds!).
   - When the logo is missing or loading, its fallback initials badge uses `.foregroundStyle(.white)` on `.background(.white.opacity(0.18), in: .circle)` (`TeamLogoView.swift:20-23`).
   - On a dark card (`HeroGameCard`, `GameHeaderView`), white-on-translucent-white works. On a **light-mode system list row or card** (`CompactGameCard` which uses `.background(.fill.tertiary)`, and the new **`SearchTeamRow` / `SearchGameRow`** in Task 7!), a fallback circle with `.foregroundStyle(.white)` on `.white.opacity(0.18)` over a white/light-gray background is **completely invisible (white text on white background)**!
2. Look at `PlayerView.swift:52`: it already has `.preferredColorScheme(.dark)` on the full-screen player (good). What about `MultiviewView`? `MultiviewView` has a black video canvas (`MultiviewCanvas`) and top scrim with white text, plus `.toolbar` items. In light mode, if `MultiviewView` has active tiles, the status bar and navigation bar over the dark top scrim could turn dark-text-on-dark-scrim unless `MultiviewView` (or its active-tiles branch) prefers dark color scheme or adapts properly.

**Why it matters.** Task 11 captures `appearance-light.png` and tests light/dark previews in Tasks 7 and 9. If `TeamLogoView` renders white-on-white initials in `SearchTeamRow`, `SearchGameRow`, and `CompactGameCard` in light mode (especially in offline/unit-test/demo environments where logos fail or haven't loaded), the light-mode UI and screenshots will be broken.

**Concrete fix.**
1. In **Task 7 / Task 9**, audit `TeamLogoView`: replace `.foregroundStyle(.white)` and `.background(.white.opacity(0.18), in: .circle)` in the fallback initials view with adaptive styling (or `.foregroundStyle(.primary)` on `.background(.fill.tertiary, in: .circle)`, while `HeroGameCard` and `GameHeaderView` already set `.environment(\.colorScheme, .dark)` or `.foregroundStyle(.white)` on their dark team-color gradient cards!). Even simpler: put `.environment(\.colorScheme, .dark)` on `HeroGameCard` and `GameHeaderView` (which always have dark team-color gradient backgrounds regardless of light/dark mode) and let `TeamLogoView` use `@Environment(\.colorScheme)` to pick `colorScheme == .dark ? (competitor.logoDarkURL ?? competitor.logoURL) : (competitor.logoURL ?? competitor.logoDarkURL)` and `.foregroundStyle(.primary)` / `.background(.fill.tertiary, in: .circle)`.
2. Check `MultiviewView` in light mode when tiles are active vs empty state: when `!session.tiles.isEmpty`, the video canvas is black edge-to-edge, so `.toolbarColorScheme(.dark, for: .navigationBar, .tabBar)` (or `.preferredColorScheme` / dark environment on the active canvas) keeps chrome readable.

**Blocks.** Tasks 7, 9, and 11 (`appearance-light.png`).

---

### LB-6. Channel search rows and `SearchPlaybackEntry` vs Multiview and `StreamInfoRows`

**What's wrong.**
1. Task 7 specifies: *"Tapping a channel creates a one-candidate, `game: nil`, `kind: .name` request... Existing Add-to-Multiview controls inside the player remain available."*
2. What happens when the user plays a channel from Search (so `request.game == nil`) and taps **Add to Multiview** inside `PlayerView`, or opens `MultiviewStreamPicker` (Swap Stream) on that tile later?
   - Let's check existing Phase 4 code: `MultiviewTile.game` is `controller.request.game` (`Game?`). `MultiviewScoreOverlay` handles `game == nil` by showing the channel name. `MultiviewStreamPicker` shows current queue + other games' matched streams.
   - However, does `SearchChannelRow` have a secondary/context action or `+` button to add directly to Multiview, or is it tap-to-play only? The spec (§7.6) says *"channels (all sources; tap to play)"* and the short design says *"channels (all enabled sources, tap to play)"*, so tap-to-play only (with Add-to-Multiview inside the player) matches the spec.
   - **Wait:** look at `SearchChannelRow(result: ChannelSearchResult, onPlay: () -> Void)` in Task 7 Step 4:
     *"Filter the at-most-50 visible channel rows against current enabled IDs immediately; coordinator revalidation remains mandatory."*
     If a source is disabled while Search is open, `sourcesStore.sources` updates immediately (before `persist()` finishes, `SourcesStore.swift:263`). Because `SearchTrigger` includes `enabledSourceIDs: Set<SourceID>`, disabling a source changes `SearchTrigger`, which triggers a re-search.
     **However**, in `SourcesStore.setEnabled(_:id:)` (`SourcesStore.swift:263-275`), `sources[index].isEnabled = enabled` happens **before** `await persist()`, whereas `contentRevision += 1` happens **after** `await persist()`!
     And `sourcesStore.matchContent()` (`SourcesStore.swift:359-360`) starts with:
     ```swift
     let revision = contentRevision
     if contentCacheRevision == revision { return contentCache }
     ```
     **Look at that bug in `SourcesStore.matchContent()`:**
     When `setEnabled(false, id:)` is called, `sources[index].isEnabled` becomes `false` immediately, **but `contentRevision` has NOT been incremented yet** while `await persist()` is in flight!
     If `SearchTrigger` fires immediately because `enabledSourceIDs` changed (before `persist()` completes), `SearchStore` calls `sourcesStore.matchContent()`, which sees `contentCacheRevision == contentRevision` and **returns the stale `contentCache` that still contains the disabled source's `SourceContent`**!
     And then, if `SearchStore` caches its `SearchSnapshot` keyed only by `contentRevision` (Task 6 Step 4: *"Cache source snapshots by revision as `@ObservationIgnored`"*), `SearchStore` will cache the snapshot under the old `contentRevision` or miss the enabled change!

**Why it matters.** Task 6 Step 4 says *"Cache source snapshots by revision as `@ObservationIgnored`"* and Task 7 Step 3 says *"SearchTrigger: ... contentRevision: Int, enabledSourceIDs: Set<SourceID>"*. If `enabledSourceIDs` changes before `contentRevision` increments (or if `SearchStore.update` only takes `contentRevision: Int` and not `enabledSourceIDs: Set<SourceID>`), `SearchStore` will reuse its cached `SearchSnapshot` for `contentRevision` and return channels from the disabled source!

**Concrete fix.**
1. Either pass `enabledSourceIDs: Set<SourceID>` into `SearchStore.update(...)` (or filter `sources` by `enabledSourceIDs` when building/searching `SearchSnapshot`), OR ensure `SearchView` filters displayed `results.channels` by `enabledSourceIDs` AND `SearchStore` keys its cached snapshot by `(contentRevision, enabledSourceIDs)`.
2. Add a test in `SearchStoreTests`: `disablingSourceBeforeRevisionBumpExcludesItsChannels` (or verify `enabledSourceIDs` filtering).

**Blocks.** Tasks 6 and 7.

---

### LB-7. Phase 5 demo mode (`-SpotterPhase5Demo`) startup wiring in `SpotterApp` and `RootTabView`

**What's wrong.** Look at `SpotterApp.init()` (`SpotterApp.swift:17-28`):
```swift
if DemoContentArgument.isEnabled {
    isDemo = true
    _scheduleStore = State(initialValue: PreviewData.scheduleStore())
    _preferencesStore = State(initialValue: PreviewData.preferencesStore(PreviewData.preferences))
    _matchStore = State(initialValue: PreviewData.matchStore())
    _sourcesStore = State(initialValue: PreviewData.demoSourcesStore())
    _playbackCoordinator = State(initialValue: PlaybackCoordinator.preview(scenario: InitialPlaybackArgument.value))
    return
}
```
In Task 11:
1. Scenarios like `settings`, `favorites`, `hidden`, `order`, `appearance-light`, and `appearance-dark` need scenario-specific `Preferences` (`Phase5PreviewData.preferences(for: scenario)`), and `search` / `prefill` / `search-empty` / `search-large` need initial `SearchNavigationState` (`Phase5PreviewData.query(for: scenario)`) and injected demo `[SourceContent]`.
2. In `SpotterApp.init()`, if `_preferencesStore` is initialized with `PreviewData.preferences` instead of `InitialPhase5Argument.value.map(Phase5PreviewData.preferences(for:)) ?? PreviewData.preferences`, then launching with `-SpotterDemoContent -SpotterPhase5Demo appearance-light` or `favorites` or `hidden` won't have those preferences in the root `preferencesStore`!
3. Furthermore, look at `SpotterApp.body` (`SpotterApp.swift:35-36` vs Task 3):
   In Task 3, the plan says: *"App wiring: construct one local `PreferencesStore`, inject the same instance into app State and source closure."*
   And in Task 9: *"Root replaces hardcoded `.preferredColorScheme(.dark)` with the same PreferencesStore's `preferences.appearance.colorScheme`."*
   Wait: in `SpotterApp`, if `preferencesStore.preferences.appearance` defaults to `.system`, what happens to existing Phase 1–4 demo screenshot commands that expect dark mode if the agent simulator happens to be in light appearance?
   - Existing previews have `.preferredColorScheme(.dark)` explicitly, and `SpotterAgent` simulator is normally light unless set or unless `PreviewData.preferences` sets `appearance`.Wait: in Task 11, `appearance-light` sets `.light`, `appearance-dark` sets `.dark`, and other demo scenarios use the default (`.system`).
4. Also check how `SearchView` gets `loadDemoContent` in `RootTabView`:
   Task 11 says: *"Search keeps its production initializer `SearchView(navigation:isSelected:)` and adds a DEBUG-only overload with `loadDemoContent: @escaping @MainActor @Sendable () async -> [SourceContent]`."*
   If `RootTabView` always calls `SearchView(navigation: searchNavigation, isSelected: selection == .search)` in production, how does `RootTabView` pass `loadDemoContent` when `DemoContentArgument.isEnabled` is true?
   And what if the user runs `-SpotterDemoContent` (without `-SpotterPhase5Demo`), opens a game with no streams, and taps "Search Channels"? If `loadDemoContent` is only wired when `-SpotterPhase5Demo` is non-nil, then normal `-SpotterDemoContent` would have an empty `SourcesStore` cache (`demoSourcesStore()` seeds statuses only, not channels!) and Search in normal demo mode would find 0 channels!

**Why it matters.** If `RootTabView` only injects `Phase5PreviewData.content` when `-SpotterPhase5Demo` is present, `-SpotterDemoContent` alone has broken channel search. And if `SpotterApp.init()` doesn't seed `preferencesStore` from `InitialPhase5Argument.value` in demo mode, the `favorites`, `hidden`, `order`, `appearance-light`, and `appearance-dark` demo launches won't work at the app root.

**Concrete fix.**
1. In `SpotterApp.init()` (`#if DEBUG`), when `DemoContentArgument.isEnabled` is true:
   - Seed `preferencesStore` with `InitialPhase5Argument.value.map(Phase5PreviewData.preferences(for:)) ?? PreviewData.preferences`.
   - Call `playbackCoordinator.restrictSources(to: [PreviewData.demoSourceA.id, PreviewData.demoSourceB.id])` (per LB-1).
2. In `RootTabView` (`#if DEBUG`), when `DemoContentArgument.isEnabled` is true:
   - Initialize `searchNavigation` with the initial query from `InitialPhase5Argument.value.map(Phase5PreviewData.query(for:)) ?? ""` (using `SearchNavigationState.open(_:)` when non-empty).
   - Pass `loadDemoContent: { await Phase5PreviewData.content(for: InitialPhase5Argument.value ?? .search) }` to `SearchView` whenever `DemoContentArgument.isEnabled` is true (so even plain `-SpotterDemoContent` searches `PreviewData.demoContent`!).
   - Pass `initialPath: Phase5PreviewData.settingsPath(for: InitialPhase5Argument.value)` to `SettingsView`.

**Blocks.** Task 11.

---

## 3. Minor issues / nits

### Interfaces and data flow

1. **`TeamSearchResult.team` displayName/abbreviation determinism when a team plays multiple games.**
   In the two-day schedule, a team (e.g., an NBA team playing a back-to-back today and tomorrow) appears in two `Game` values. ESPN's `displayName` / `abbreviation` across those two games is normally identical, but which `Game`'s `Competitor` builds `TeamSearchResult.team: FavoriteTeam`? Specify: use the `Competitor` from `nextGame` if non-nil, else from the earliest game in the two-day window for that `TeamKey`.
2. **Games included in Search (`HomeFeedBuilder.games(_:on:now:calendar:)`).**
   Task 2 says: *"Consumes: ... `HomeFeedBuilder.games(_:on:now:calendar:)`"* and *"Games/teams come from today's/tomorrow's local-calendar schedule, including carried-over live games."*
   Note that `HomeFeedBuilder.games(all, on: .today, now: now, calendar: calendar) + HomeFeedBuilder.games(all, on: .tomorrow, now: now, calendar: calendar)` is disjoint (because `.today` includes `|| game.isLive` and `.tomorrow` has `&& !game.isLive`), **except** if `all` itself contains duplicate game IDs. Deduplicate the union by `game.id` (preserving first occurrence) before extracting teams and games.
3. **`ChannelSearchResult` duplicate `ChannelID` deduplication.**
   Task 2 Step 1 mentions *"duplicate ChannelID deduplication (same names from different sources remain distinct)"*. Since `ChannelID` is scoped by `sourceID` (`ChannelID(sourceID:key:)`), two channels from different sources always have distinct `ChannelID`s; duplicates only occur if a single source has two channels with the same key. First occurrence in source/playlist order wins.
4. **`SettingsCatalog.orderedLeagues` game deduplication and tie-breaking.**
   Task 5 says: *"League-order projection is saved order first, then new schedule leagues by game count descending/name/id; includes absent saved IDs, deduplicates games by ID, and never mutates persistence while rendering."*
   Check which games are passed to `SettingsCatalog.orderedLeagues(games:preferences:)`: is it `scheduleStore.games` (all cached games) or the two-day window? `GamesView` passes `scheduleStore.games` to `HomeFeedBuilder.build` per day (`.today` or `.tomorrow`). If `SettingsCatalog` takes `scheduleStore.games` directly (deduplicated by `game.id`), a league with games on either Today or Tomorrow appears in the order editor with its proper `League.name`. Make sure `SettingsCatalog` uses `localizedStandardCompare` (or `<` matching `HomeFeedBuilder.swift:62`: `a.league.name < b.league.name`) — pick one and keep it consistent with `HomeFeedBuilder`.
5. **Known league names for absent schedule leagues.**
   Task 5 says: *"Hidden projection includes all hidden IDs, known names or raw-ID fallback"*. Where do "known names" come from when a league is absent from `games`? Only from `games` (if present in `scheduleStore.games`), otherwise raw ID fallback (unless a small static dictionary is intended). State explicitly: resolve `name` from `games.first { $0.league.id == id }?.league.name ?? id`, so implementers don't invent a separate persistent league-name cache.
6. **`LicenseBundle.text(for:)` concurrency annotation.**
   Task 4 specifies `@concurrent public static func text(for resource: LicenseResource) async throws -> String`. Reading a 35 KB bundled file off-main via `@concurrent` is fine and avoids main-thread file I/O when opening `LicenseTextView`. Ensure `LicenseBundleError` (or the thrown error when a resource is missing) is `Sendable`.
7. **`AboutCatalog` version check vs `EngineInfo.aetherEngineVersion`.**
   In `SpotterKit`, `SpotterAbout` has *"no external dependencies"* (it does not link `AetherEngine`). Therefore `AboutCatalog` stores `"7.70.0"` as a constant on the `aetherengine` disclosure, `AboutView` in the app target displays `EngineInfo.aetherEngineVersion`, and `AboutPresentationTests` in `SpotterTests` asserts `EngineInfo.aetherEngineVersion == "7.70.0"` and equals `AboutCatalog`'s `aetherengine` disclosure version. This is clean and keeps `SpotterAbout` independent of `AetherEngine`.

### Views and UX

8. **Keyboard dismissal / scroll behavior in `SearchView`.**
   Add `.scrollDismissesKeyboard(.immediately)` (or `.interactively`) on the Search results `List`/`ScrollView` so users on iPhone can scroll results below the fold and so Task 11 screenshots note how much of the list is visible when the search field is focused.
9. **Independent button hit targets in `SearchTeamRow`.**
   In a SwiftUI `List`, if a row contains both a `NavigationLink` (to the next game) and a favorite `Button` (★), default `List` row button coalescing will make tapping anywhere on the row trigger both or only the link unless the ★ button uses `.buttonStyle(.borderless)` (or the link and star are separate buttons/links with explicit button styles, as `StreamRow.swift:59,67` does with `.buttonStyle(.plain)` and `.buttonStyle(.borderless)`). Mention this explicitly in Task 7 Step 4 so the star action never pushes the game page.
10. **`.liveScoreLease(hasLive:)` placement in `SearchView`.**
    Task 7 Step 4 says: *"Apply `.liveScoreLease(hasLive:)` to the results content, not the outer stack: its hasLive is gated by selected tab + empty Search path and includes live games/visible teams' live next games."*
    Putting `.liveScoreLease(hasLive:)` inside the root view of `NavigationStack` (just like `GamesView` / `LeagueGamesView` / `GameDetailView`) or gating `hasLive` by `isSelected && navigation.path.isEmpty && (results.games.contains(where: \.isLive) || results.teams.contains { $0.nextGame?.isLive == true })` ensures pushing a `GameDetailView` onto the Search stack releases Search's own lease while `GameDetailView` acquires its own lease. Very clean.

---

## 4. Missing tests

### Package tests (`SpotterKit`)

- **Partial multi-word token prefix test (`SpotterSearchTests`):** `"Grizzlies Cav"` matches `"PPV 3: Memphis Grizzlies @ Cleveland Cavaliers"` in Tier 3 (LB-3).
- **Versus/at connector tolerance test (`SpotterSearchTests`):** `"Grizzlies vs Cavaliers"` and `"Grizzlies at Cavaliers"` match `"PPV 3: Memphis Grizzlies @ Cleveland Cavaliers"` even though the channel uses `@` instead of `vs`/`at` (LB-3).
- **Duplicate game IDs across schedule input (`SpotterSearchTests`):** if `SearchSnapshot.games` contains duplicate `Game.id` entries, `SearchResults.games` and `TeamSearchResult` deduplicate by `Game.id`.
- **Single-field interval setter out-of-range fallback preserves sibling field (`SpotterModelsTests` / `SpotterTests`):** setting channel hours to `0` or `169` when channels was `12` and guide was `6` results in `channelsHours == 24, guideHours == 6` (LB-4).

### App hosted tests (`SpotterTests`)

- **Search playback validation lifecycle (`SearchPlaybackEntryTests`):** test with a coordinator where `requiresValidation == true`, verifying that `play(request)` waits for `reconcileChannels` before loading the engine, and that `restrictSources(to:)` rejects a disabled source with `problem == .sourceUnavailable` (LB-1).
- **Live score update during active Search (`SearchStoreTests`):** when `games` updates with new scores/clocks while `query` and `contentRevision` are unchanged, `results.games` and `results.teams` reflect the updated scores without re-scanning 100k channels or clearing results (LB-2).
- **Source disabled before `contentRevision` save finishes (`SearchStoreTests` / `SearchTriggerTests`):** `enabledSourceIDs` change immediately hides/excludes disabled-source channels even if `contentRevision` has not incremented yet (LB-6).

---

## 5. Open questions for the owner (confirming Locked Builder Decisions)

The plan's §"Locked builder decisions" and §"Sign-off questions and execution handoff" list 6 items for owner sign-off. Below is the reviewer assessment of each:

1. **Default appearance = `.system` (superseding the original spec's dark-first default), with `.dark` and `.light` persisted.**
   - *Reviewer note:* Short design §"Owner decisions in this design" explicitly proposed `system` as default ("proposal — correct me if you want dark kept as default"). If the owner prefers dark-first on fresh install (matching `2026-11-17-spotter-design.md` §7), changing the default case in `AppearancePreference` from `.system` to `.dark` is a one-line change in Task 1. Either way, LB-5 must be applied so `.light` and `.system` (in light mode) render legibly.
2. **Refresh interval ranges and steps: integer hours, channels `1...168` (default 24), guides `1...24` (default 4), step `1 h`, stepper UI, immediate foreground re-evaluation on edit, no new periodic IPTV background timer, and fixed schedule/match polling (300 s / 30 s / 5 min).**
   - *Reviewer recommendation:* **Confirm.** Simple, bounded, impossible to type invalid text or cause sub-hour provider hammering, and respects the existing scene-phase/launch refresh model.
3. **Search parameters: 250 ms debounce, caps `20` teams / `30` games / `50` channels with truncation footers, 1-character queries allowed, Tier 1/2/3 ranking (with LB-3's prefix/connector refinement), finals-only teams show star + `"No upcoming game today or tomorrow"` (no link to a final), and tapping a channel plays a 1-candidate `game: nil, kind: .name` request.**
   - *Reviewer recommendation:* **Confirm** (with LB-3). One-candidate playback for a direct channel tap is much better than queuing 49 unrelated search results into "Try next stream".
4. **Settings preserves unknown/absent league IDs (showing raw ID as fallback label) and omitted favorites across reorders/edits, without auto-pruning against today's two-day slate.**
   - *Reviewer recommendation:* **Confirm.** Essential so off-season or off-day leagues (e.g., NFL on a Tuesday, or a tournament on break) aren't silently wiped when the user reorders leagues.
5. **Dedicated agent simulator UDID `0F9489BB-B851-4084-BD4B-AD441DFB84C5` (`BD4B`, not `BD4D`) and in-place mirroring to owner iPhone `E4622C39-E9F0-40EE-A185-74893B668F50`.**
   - *Reviewer recommendation:* **Confirm.** Verified via `xcrun simctl list devices available` and `AGENTS.md`.
6. **License provenance inspected from `SpotterKit/.build/checkouts` at the exact locked revisions (`3cfe848…`, `d445e6d…`, `caff700…`), with byte-pinned SHA-256 tests for all 9 bundled license files.**
   - *Reviewer recommendation:* **Confirm.** Every hash and attribution requirement in `AetherEngine/docs/licensing.md` and `FFmpegBuild/LICENSES/README.md` was independently verified.

---

## Appendix — what is already sound (do not regress)

- **Off-main search architecture:** `SourcesStore.channels()` is rightly flagged as main-actor flattening and avoided; `SearchSnapshot` retains COW arrays from `SourcesStore.matchContent()` and `SearchEngine.searchOffMain` is explicitly `@concurrent` with periodic cancellation checks and bounded per-tier buffers.
- **Prefilled search navigation handoff:** `SearchNavigationState` with an explicit `requestID: UUID` bumped on `open(_:)` even for identical query text solves the classic SwiftUI bug where tapping "Search Channels" a second time from a game page fails to pop a deeper Search detail stack or re-trigger search.
- **Tolerant preference migration:** Decoding each `Preferences` property independently with per-field fallbacks guarantees that corrupt or legacy JSON never wipes `favoriteTeams`, `hiddenLeagueIDs`, or `leagueOrder`.
- **Running-store interval re-evaluation:** Injecting `@MainActor () -> SourceRefreshIntervals` into `SourcesStore` and re-reading it in both `startRefresh` and `runRefresh` (including before the guide decision after a channel load finishes), plus `.onChange` foreground re-evaluation that coalesces with in-flight tasks without cancelling them, is clean and race-free.
- **Complete, hash-pinned offline licensing:** All seven required disclosures (`aetherengine`, `ffmpeg`, `dav1d`, `zimg`, `libzvbi`, `libdovi`, `anime4k`), both `libzvbi` texts (`LGPL-2.1.txt` + `libzvbi-ure.MIT.txt`), `AetherEngine`'s incorporated `GPL-3.0.txt`, `quietvoid` attribution for `libdovi`, `bloc97` attribution for compiled-in `Anime4K` shaders, exclusion of unlinked `SMBClient`/`LibTrueHD`, and the three skill credits are accurate and verified by SHA-256.
- **Action seams for SwiftUI testability:** `SearchPlaybackEntry`, `SearchTrigger`, `SettingsEditActions`, and `AppBuildInfo.versionText(info:)` give hosted unit tests real behavioral coverage without pretending Swift Testing can tap SwiftUI lists.
