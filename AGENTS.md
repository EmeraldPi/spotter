# AGENTS.md — Spotter

Guide for every agent (and human) working in this repo. Read it fully before changing anything.

Full history lives outside this file: **`docs/agents/decision-log.md`** (every decision, newest first) and **`docs/agents/gotchas.md`** (full gotcha text). This file keeps a digest. Before changing an area, search those files for it.

## What Spotter is

A free, open-source iPhone/iPad/Apple TV app that lists sports games on **today and tomorrow** from ESPN's unofficial API. It matches each game to the user's own IPTV channels (M3U or Xtream Codes, XMLTV guides) by **Broadcast network**, **Guide listing**, or **Channel name**, and plays streams with **AetherEngine**, including a 4-tile **Multiview**.

- Design (source of truth): `docs/superpowers/specs/2026-11-17-spotter-design.md`
- Roadmap: `docs/superpowers/plans/2026-11-17-spotter-roadmap.md`
- Plans: `docs/superpowers/plans/`. Verification records: `docs/superpowers/verification/`.

## Status

Phases 1–7 are done and owner-accepted (Foundation, IPTV Sources, Matching, Playback + Multiview, Search/Settings/About, Hardening, tvOS). Their plans and records are in `docs/superpowers/`.

| Work | Plan / record | State |
|---|---|---|
| Player essentials (iOS single player) | spec `docs/superpowers/specs/2026-11-28-player-essentials-design.md`; record `docs/superpowers/verification/2026-11-28-player-essentials.md` | Merged to `main`; owner device checks pending |
| iCloud sync (KVS metadata + CloudKit private-DB secrets) | spec `docs/superpowers/specs/2026-12-01-icloud-sync-design.md`; plan `docs/superpowers/plans/2026-12-01-icloud-sync.md`; record `docs/superpowers/verification/2026-12-01-icloud-sync.md` | Merged to `main`; pending: owner checks, device checklist, copy review, owner preflight (Developer portal KVS + CloudKit container; CloudKit schema Development → Production) |
| Sync gate fix | plan `docs/superpowers/plans/2026-12-06-sync-gate-fix.md`; record `docs/superpowers/verification/2026-12-05-sync-diagnostics.md` | Merged to `main` |
| Compact tennis scorecards (iOS + tvOS) | `TennisCardTests`; 2026-12-18 decision log | Simulator builds and automated tests passed; interactive VoiceOver not verified |

Update this table as work lands. Add notable decisions to `docs/agents/decision-log.md` and gotchas to `docs/agents/gotchas.md` in the same commit that introduces them. Add a digest line here only if every agent needs it.

## Hard rules

1. **No Rivulet code.** Rivulet (`github.com/l984-451/Rivulet`) is PolyForm Noncommercial; Spotter is GPL-3.0. You may *read* Rivulet to understand an approach. Never copy, paste, or closely paraphrase its code, and never open it side by side while writing the equivalent file. Write from the spec and Apple/AetherEngine docs.
2. **AetherEngine from its docs only.** Integrate from `docs/api.md` in the AetherEngine repo. Do not copy its `Examples/`. Product `AetherEngine` only; no `AetherEngineSMB`; no optional traits. Keep FFmpeg frameworks dynamically linked. If you ever patch the engine, those changes must be published under LGPL.
3. **No data leaves the device** except requests to ESPN, the user's IPTV/EPG servers, ESPN logo URLs, channel logo URLs listed in the user's playlists (loaded through the private no-cache loader, memory-only), and the user's own iCloud (sync). No analytics, no crash SDKs, no backend.
4. **Secrets in Keychain only** (Xtream passwords, credential-bearing URLs). Never log them; redact in errors.
5. **No new third-party dependencies** without asking the project owner.
6. **Out of scope forever:** Xtream VOD/series, DVR/recording/catch-up, full EPG grid guide. Don't add hooks for them.
7. **Shared code stays platform-neutral.** Nothing in `SpotterKit` imports UIKit (tvOS reuses it).
8. **Never push `main` (or merge into it) without the project owner's explicit say-so.** Stage work on branches and wait for the order. TestFlight publishing is manual (`scripts/testflight-upload.sh`); Xcode Cloud automatic builds are being turned off by the owner, so a push no longer ships a build by itself.

## Layout

```
Spotter.xcodeproj         iOS + tvOS project (file-system-synchronized groups — add files on disk, not in pbxproj)
Spotter/                  iOS/iPadOS SwiftUI app target
SpotterTV/                tvOS SwiftUI app target; shares Spotter/ files by exception-set membership (…0104; tests …0133)
SpotterTests/             hosted iOS unit tests (Swift Testing)
SpotterTVTests/           hosted tvOS unit tests (Swift Testing); no tvOS UI-test target exists
SpotterUITests/          iOS XCUITest (single-player flows, `SpotterUI` scheme; in the `test.sh` gate — see Gate discipline)
SpotterKit/               local Swift package: SpotterModels, ESPNClient, IPTVKit, Matching, Storage, Playback, SpotterSearch, SpotterAbout, sync
SpotterKit/Tests/         Swift Testing suites + Fixtures/ (recorded ESPN JSON, M3U, Xtream JSON, XMLTV)
docs/superpowers/         specs/, plans/, verification/
docs/agents/              decision log, gotchas, issue tracker conventions
scripts/                  build/test/capture/check helpers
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

```bash
# tvOS (agent Apple TV simulator 8D12AB7B-… only; never mirrors). Build + hosted unit tests
# fail on zero/skipped/failed executions. There is no tvOS UI leg: never add or run tvOS UI
# automation, screenshots, rendered-window, or OCR tests (owner policy 2026-12-27).
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh
scripts/release-check.sh "$(mktemp -d)"   # 17 PASS lines: 9 iOS + 6 tv-* + 2 entitlements (the directory must exist)
scripts/rules-check.sh                     # 22 PASS + 1 INFO
```

**Gate discipline (owner-ordered 2026-12-02; gate at the right level, not every level). There is no tvOS UI automation (owner policy 2026-12-27): never add or run tvOS UI tests, hosted screenshots, rendered-window, or OCR tests — TV UI behavior is verified with non-UI unit tests and manual owner checks.**
- Iteration (fix rounds, exploration): package tests plus FOCUSED suites only, via raw `xcodebuild -only-testing:<Suite>` (or `SPOTTER_TV_ONLY_TESTING` / `SPOTTER_UI_ONLY_TESTING` for a scoped probe — note the script's required-suite gate still fails a scoped run by design, so scoped runs are evidence, never green gates). No full `test-tv.sh` per iteration, and no full `test.sh` per iOS iteration.
- Per-task gate (before claiming a task done): run the suites the diff touches plus their dependents — package-only changes gate on package + affected suites; a task touching TV gates the default `test-tv.sh` (build + hosted units; any UI behavior is a manual owner check, never an automated UI test); a task touching iOS player/UI (`Spotter/Features/Player/`, player chrome, `SpotterUITests/`, the `SpotterUI` scheme) gates the full `scripts/test.sh`, whose required `ios-ui` leg is fail-closed. A persistent derived-data dir is allowed for iteration AND per-task gates so builds stay incremental.
- Cold gates (fresh `mktemp -d`, from-scratch build) are required only for the FINAL whole-branch verification (`test.sh`, `test-tv.sh`, `release-check.sh`) — that is where staleness masking gets caught. `release-check.sh` always runs cold (it validates the built product). A cold `test.sh` includes the `ios-ui` leg (6 required `PlayerUITests` executions). A cold default `test-tv.sh` proves build + hosted units only.
- Unchanged: `test-tv.sh`'s build/hosted-unit legs and the `test.sh` `ios-ui` leg fail on zero/skipped/failed executions; the required-suite lists are the contract. `SPOTTER_IOS_SKIP_UI=1` prints `ios-ui: SKIPPED (not green)` and fails (iOS policy unchanged); agent simulators only, never owner devices.

Toolchain: Xcode 27.2, Swift 6.4, Swift 6 language mode, strict concurrency. Deployment target iOS 26.0 / tvOS 26.0.

## Code conventions

Follow the repo-level Swift/SwiftUI guide (Senior iOS Engineer rules: `@Observable` + `@MainActor` stores, `@State`/`@Environment` injection, async/await, `foregroundStyle`, `clipShape(.rect(cornerRadius:))`, `Tab` API, `navigationDestination(for:)`, FormatStyle not Formatters, Dynamic Type, no `GeometryReader` when a modern alternative works, no `AnyView`, no GCD, `Task.sleep(for:)`, `localizedStandardContains` for user filtering). Additionally:

- One type per file; folders by feature (`Spotter/Features/Games/…`, `Spotter/Features/Sources/…`).
- Views are small structs; no computed-property sub-views.
- Decoding of ESPN/Xtream JSON is tolerant: optional fields, unknown enum cases map to `.unknown`, numbers-as-strings accepted.
- Tests use Swift Testing (`@Test`, `#expect`) with fixtures; **no live network in unit tests**. XCTest only for UI automation.
- Commit after each task with a conventional message (`feat:`, `fix:`, `test:`, `docs:`, `chore:`).

## Agent workflow

- Orchestration is gentle-ai (ODD workflow; feature task docs in `odd/tasks/`). Superpowers is no longer used; `docs/superpowers/` is kept only as the archive of past specs, plans and verification records.
- **Subagent cleanup (owner-ordered 2026-11-29):** before returning, every subagent deletes what it created: `SPOTTER_DERIVED_DATA` / `mktemp -d` build folders and their logs, scratch script copies (e.g. a trimmed `test-tv.sh`), and throwaway worktrees (`git worktree remove --force`, then check `git worktree list`). Anthropic (Claude) models also leave a SECOND temp folder outside `$TMPDIR`: `/private/tmp/claude-<uid>/<project>/<session>/scratchpad` — clear it too. A full disk breaks builds. Never delete anything you did not create, and never touch the owner's simulators or files.

## Key decisions (digest — full entries in `docs/agents/decision-log.md`)

**Identity, storage, privacy**
- License GPL-3.0 (v3 only) + App Store/DRM exception; clean-room implementation.
- Bundle ID `com.emeraldpi.spotter` for iOS and tvOS (one universal App Store listing). Keychain service `com.emeraldpi.spotter.secrets`, `AfterFirstUnlockThisDeviceOnly`. No migration from the old `io.github…` IDs, ever.
- Small persistent data (favorites, hidden leagues, league order, sources, overrides) = Codable JSON via the `JSONFileStore` actor, not SwiftData. iOS base: Application Support. tvOS base: `Caches/Spotter/` (the only base that works on device; purgeable, best-effort).
- `sources.json` holds no secrets. Channel and guide caches are AES-GCM encrypted with a per-install key (`CacheKeyProvider`). M3U playlists are streamed and never touch disk. No URLCache/cookies for source traffic.
- Plain HTTP allowed via the partial `Spotter/Info.plist` ATS exception; TLS is never weakened (no self-signed HTTPS).
- Channel logos load only through `ChannelLogoCache` (never `AsyncImage`); ESPN team logos use `AsyncImage`.
- `PRIVACY.md` + `PrivacyInfo.xcprivacy`: Data Not Collected. No `UserDefaults` anywhere.

**Sources and schedule**
- Source order = priority. TV lists sources in stored order with no reorder UI.
- Refresh defaults: channels 24 h, guide 4 h; editable 1…168 / 1…24 h. No periodic IPTV timer. Guide window = [now−6h, start of the day after tomorrow).
- Sport coverage: team sports + tennis + MMA. Racing and golf are deferred.
- ESPN client: retry a failed URL once after 2 s, for 5xx and `-1001` timeouts only (never 429, decode errors, offline or cancellation). A failed slug-less header discovery falls back to one personalized scoreboard request per sport.
- Live treatment expires through `LiveGameValidity`: soccer 4 h, basketball 5 h, baseball/football/hockey 6 h, tennis 8 h, MMA 9 h. Stored games are never dropped.
- Schedule Diagnostics are memory-only and redacted (`ScheduleRequestLabel`), in a ring of 200 entries.

**Matching**
- Network key = alias from `SpotterKit/Sources/Matching/Resources/network-aliases.json`, else `name:<normalized broadcast name>`. Regional networks are deliberately absent.
- An undated event channel goes only to the earliest non-final game of that team pair. A local affiliate needs a number or place after the network name ("ABC 7 New York"), never a sub-brand ("FOX News").
- Tennis game IDs are `eventID~competitionID`. UFC rows are merged per event (earliest start, main-event competitors).

**Playback and Multiview**
- One engine per tile; **stable primary, volume-only audio** (audio selection never reloads an engine). iPhone portrait admits new tiles only below two; iPad, landscape and TV allow four.
- `.background` and audio interruptions suspend. The iOS single player keeps playing in the background only while PiP or AirPlay external video is active.
- Only the iOS single player uses `.pictureInPicture`; tiles, transfers and the TV player stay `.standard`.
- Swap Stream never rewrites `.ts`/`.m3u8` URLs. Recovery is bounded (four attempts); no automatic retry on rate limit / 509.
- Owner decisions: captions go to AVKit only on a language-matching native rendition (OD1-A); every full load resets Fit (OD2); a screen recording reads as mirroring (OD3).
- AirPlay: auto-move on a pre-existing route is desired. Copy: "This video is playing on AirPlay."
- Engine strings pass a positive allowlist sanitizer (`PlaybackFactSanitizer`). Untrusted names pass `PlaybackDisplayText.safe`.

**UI**
- One global `.preferredColorScheme` from preferences (default system). The only other production appearance overrides are the player's `.dark`, the scoped gradient `.dark`s and the active Multiview chrome.
- Search caps results at 20 teams / 30 games / 50 channels, with a 250 ms debounce.

**tvOS**
- Full port: the `SpotterTV` target reuses `SpotterKit` unchanged and shares `Spotter/` files by exception set. Phone `.plain` views and the phone `Picker` are not shared.
- Click selects, focus only highlights (Multiview audio, choice buttons, day picker).
- Swap dismissal is scoped through `TVSwapDismissal.binding` (rule `tv-no-unscoped-swap`).

**iCloud sync**
- KVS holds metadata (server field is origin only), CloudKit private DB holds secrets. ON by default (D2). The Keychain `sync-enabled` flag is authoritative. Read the 2026-12-02 and 2026-12-06 decision log entries before touching sync (binding/fencing, write-ahead stamps, contact gate, account-switch barrier).
- Before any merged build: KVS + CloudKit capability in the Developer portal, and CloudKit schema deployed to Production (owner steps).

## Gotchas (digest — full text in `docs/agents/gotchas.md`)

**Simulators and devices**
- **Agents never uninstall or erase on the owner's simulators** (iPhone 18 Pro `E4622C39-E9F0-40EE-A185-74893B668F50`, iPad Pro 11-inch `414A8906-…`): uninstalling deletes the app's data. Clean installs and screenshots use ONLY **"Spotter Agent (iPhone 18 Pro)"** `0F9489BB-B851-4084-BD4B-AD441DFB84C5` and **"Spotter Agent (Apple TV)"** `8D12AB7B-BBAA-418F-BE22-3F2A0879688C`. Always target by UDID, never by name or `booted`.
- Every iOS build an agent installs goes to BOTH iPhone simulators: clean install on the agent simulator, and an in-place `xcrun simctl install E4622C39-E9F0-40EE-A185-74893B668F50 <Spotter.app>` on the owner's (no uninstall, no demo arguments). TV builds go to the agent TV only.
- `scripts/test.sh` exits 149 when the owner iPhone is Shutdown (the mirror fails); compare test counts, not just the exit status.
- Captures: `scripts/agent-capture.sh` (`--tv` for TV) and `scripts/ax-audit.py`. There is no `Simulator.app` with Xcode 27, so rotation is impossible (`agent-rotate.sh` exits 2): landscape is an owner check.
- idb: prefer AX-label taps over coordinates. On tvOS `idb ui describe-all` doesn't work, and there is no tvOS UI-test target: TV UI checks are manual (owner).

**Build and test**
- **TestFlight publishing is manual** via `scripts/testflight-upload.sh` (repurposed from Barb; Xcode Cloud automatic builds are being turned off). Never bump `CURRENT_PROJECT_VERSION` in the project — the script passes it on the CLI. Never print/copy/commit the App Store Connect `.p8` key (referenced by path only).
- Hosted `SpotterTests` must not link package products (duplicate static types).
- `-only-testing:` with a single Swift Testing test name can match nothing and falsely pass: use suite-level filters and check the count.
- `#Preview` blocks that use `Preview Content` must be inside `#if DEBUG`. Run the Release recipe (`release-check.sh`) before claiming a phase done.
- Swift 6.4 plain `nonisolated async` functions run on the caller's actor: heavy parsing must be `@concurrent`. `@Observable` notifies on equal assignments: guard no-op writes.
- `URL.lines` is unsuitable for playlists. `INFOPLIST_KEY_*` can't express nested dictionaries (use the partial `Info.plist`).
- Pure code with a `now` calls `Game.isLive(at:)`, never the `.now` convenience `Game.isLive`.
- DEBUG launch args: `-SpotterDemoContent`, `-SpotterOpenGame <id>`, `-SpotterInitialStreamKind`, `-SpotterPlaybackDemo`, `-SpotterMultiviewDemo`, `-SpotterPhase5Demo`, `-SpotterSyncDemo` (the demo ones need `-SpotterDemoContent`). Release must contain none of these strings.

**ESPN**
- Header endpoint = one league per call. Sport-wide discovery (no `league`) works for soccer, hockey, baseball, MMA, tennis; 400 for football, basketball, racing.
- College football: use the site/v2 scoreboard (single date). College basketball header needs `groups=50&limit=500` (never `groups=50` on football). Tennis header: one day at a time. Never use the no-parameter header (curated mix).
- No rate limiting seen; `Cache-Control: max-age=1–10`, so polling faster than ~10 s is pointless. Live polls are lease-driven: never poll without a lease.

**AetherEngine**
- It's a `@MainActor ObservableObject`: wrap it in an `@Observable` controller. One engine per tile, one `.primary`, others `.secondary`; set `logTag` before `load()`; always `stop()` every engine before releasing. A panel at its connection cap surfaces as 509.
- Pins: AetherEngine 7.85.0, FFmpegBuild 4.2.2, LibDovi 2.2.0 (SMBClient 0.3.1 resolved, not linked). Both `Package.resolved` files must match.

**tvOS focus**
- A focusable container around focusable children kills directional movement. A full-screen cover starts with no focus: claim it with `FocusState`. Corner controls need a full-width `.focusSection()`.
- A Button whose content uses `.accessibilityElement(children: .ignore)` becomes an `Other` in XCUI.

**iCloud**
- A CloudKit subscription-only deploy shows an empty Deploy dialog: click **Deploy anyway**.
- Sync tests have strict delivery-path rules: read the sync entries in `docs/agents/gotchas.md` first.
