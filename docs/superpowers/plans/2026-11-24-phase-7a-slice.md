# Phase 7 Slice 7A — Execution Plan (targets, scripts, TV automation, root context, Games home)

> **For the coding subagent (`claude-agent/sonnet`):** execute task by task, in order, in worktree `/Users/connor/Documents/GitHub/spotter/.worktrees/phase-7a` (branch `phase-7a`, cut from `phase-7-tvos` at `70c344c`). Checkbox steps. Commit after each task. Merge happens **only** into `phase-7-tvos`, by the orchestrator, after the implementation review (`openai/gpt-6-luna#max`). Never merge to `main`.

**Parent plan:** `docs/superpowers/plans/2026-11-24-phase-7-tvos.md` (approved 2026-11-24), Slice 7A, Tasks 1–5. **Where this file and the parent disagree, this file wins for 7A**, and every disagreement is listed in §2 with its reason. Interfaces copied from the parent are marked *(parent, verbatim)*.
**Spec:** `docs/superpowers/specs/2026-11-23-spotter-tvos-design.md`. **Review:** `docs/superpowers/plans/2026-11-24-phase-7-tvos-REVIEW.md`. Findings 1, 5, 9 and 10 apply to 7A (§3).
**Planner:** `claude-agent/opus`. **Plan reviewer:** `openai/gpt-6.2-astra`.

---

## 0. Review amendments (mandatory; they supersede any conflicting text below)

Source: `2026-11-24-phase-7a-slice-REVIEW.md` (`openai/gpt-6.2-astra`, ACCEPT WITH CHANGES). Plan amended 2026-11-24 by the coding agent before Task 0; the draft is landed (committed) first, so the clean-status check works.

**A1 — Membership checks (correction 1).** Compare three sets, never the manifest to itself via the compiler alone: **approved task inventory → pbxproj exception list → actual compiled `SwiftFileList`**.
- Unescape `\ ` → space in `SwiftFileList` entries (Xcode writes `Preview\ Content`; `find` and pbxproj decode to `Preview Content`). Use literal path prefixes (`$PWD/Spotter/`, `$PWD/SpotterTests/`, `$PWD/SpotterTV/`), not regexes built from `$PWD`.
- The inventory is written down in the task (Task 1: the 53 `.swift` + 3 resources; Task 4: +`SourceRefusalPresentation.swift` = 54; Task 5: +18 = **72**, or **71** if `FilterChipRow` becomes a counterpart; carry the net change into later phase inventories). The exception list is parsed from the pbxproj block. The compiled set is parsed from the file list.
- `SpotterTVTests` has its own inventory/check: 1 shared test file (`PrivacyManifestTests.swift`) after Task 1, then 4 after Task 4 (+`FakePlaybackEngine`, `FakePlaybackRuntime`, `PlaybackAppFixtures`).
- iOS check is unfiltered: the iOS `Spotter.SwiftFileList` (unescaped, `$PWD/Spotter/` prefix) equals `find Spotter -name '*.swift'`, and **no** `$PWD/SpotterTV` or `$PWD/SpotterTVTests` path appears in it.
- A small `python3 -I` helper in the scratchpad performs the three-way comparison (not committed).

**A2 — Result recipe (correction 2).** Replace §4.1's count line:
- `xcrun xcresulttool get test-results summary --path <bundle>` (JSON is the default; **there is no `--format`**). Native summary counts (`passedTests`/`failedTests`/`skippedTests`) are recorded separately from argument executions.
- **A fresh `-resultBundlePath` for every red and every green invocation** (derived data may be reused; a result bundle path may not).
- Executions come from `xcrun xcresulttool get test-results tests --path <bundle>`; for the nine license arguments, inspect that output for nine distinct passing argument cases, and do not assume `passedTests` expands them.
- Failing-closed rules (`test-tv.sh` and by hand): build/test failure → fail; missing or unreadable bundle → fail; zero executions → fail; any unexpected skip → fail; a **required case or suite missing** from the tests output → fail. The zero-match path (`-only-testing:SpotterTVTests/NoSuchSuite`) is exercised once and must fail.
- Corrected counts: filtered `TVBundleTests` red = **5 functions / 13 executions: 1 failed, 12 passed**. Full host green milestones (functions/executions): **7/15 → 9/17 → 13/21**, assuming two distinct league-label test functions (`TVLeagueRowTests`). 14 passing is for the full host only.
- UI that is explicitly opted out, or genuinely undrivable, is named **BLOCKED**, never a passing gate. A failed focus assertion is **not** a runner outage.

**A3 — Task 5 oracle and red order (correction 3, D11 rejected as written).**
- `PreviewData.games[8]` is `401861196`. Its `game.shortName` is **"2026-27 UEFA Nations League"**, not a team name; do not use it as the oracle. A scheduled card speaks the competitors' short names (`Game+Display.swift:40–41`), e.g. **Romania**.
- `TVDemoFixtureTests.tomorrowDemoGameIsStable` pins: id `401861196`, start date `isDateInTomorrow`, no index < 8 is tomorrow, and that the card's accessibility summary (`accessibilitySummary(at:)` with the fixture clock the card would use, or the same string the TV card composes) contains the tomorrow-only fragment (the Romania-side competitor short names). The fragment literal is read from the real data by the coder and recorded in the test and in `TVUI.tomorrowGameFragment`. A stable card `accessibilityIdentifier` is acceptable as the UI oracle in addition. A hosted test must **not** import `TVUI`.
- UI test: assert the fragment element is **absent** on Today and **appears** after select.
- **Red order:** run the fixture characterization (`TVDemoFixtureTests`) **before** adding the deliberately uncompilable `TVLeagueRowTests` (suite filtering changes discovery, not compilation of the hosted target).
- Establish actual card focus (`TVUI.focused`) before Select / held Select; after Menu, compare the restored card's **identity** (label/identifier) with the card focused before.

**A4 — Simulator guard on smoke and probe (correction 4).** Every direct `simctl install/launch` (Task 1 smoke, Task 3 probe) first validates: full literal UDID `8D12AB7B-BBAA-418F-BE22-3F2A0879688C`; the app's `CFBundleIdentifier == com.emeraldpi.spotter`, `DTPlatformName == appletvsimulator`, product name `SpotterTV.app`; `simctl list devices -j` places the UDID under a `tvOS-` runtime; state `Booted`. Task 1's smoke verifies launch/PID only (no direct screenshot); the first clean capture is Task 3's guarded `--tv` path. In-process probe/remote attachments are labeled separately from clean-install captures. If `idb describe-all` succeeds, save the tree and run `scripts/ax-audit.py` on it. The owner-iPhone in-place mirror stays exclusively on the iOS script path (`scripts/test.sh`).

**A5 — Demo hooks and bookkeeping (correction 5, D8).**
- Single-player demo seeds (`runPlaybackDemo`, `-SpotterPlaybackDemo`) → **Task 8**; ordinary Multiview tile seeds (`seedMultiviewDemo` for `two|four|focus|connection-limit`; Task 9's UI tests and captures launch `four`) → **Task 9**; chooser/swap interactions (`replacement|swap`, `presentMultiviewDemoInteraction`) → **Task 10**. 7B/7C inherit these dependencies; record them in the handoff.
- The draft slice plan is committed **before** any code (`docs(phase7): …`). Plan checkboxes are staged with each task commit (per `AGENTS.md`). The clean-status check runs **after** each commit, not before.

**D-table outcomes.** D1, D2, D3, D4, D5, D6, D7 (downscale default; inspect full-res originals first; label resized copies and resized exported attachments), D9, D10, D12, D13 (subject to A2), D14 (measured; zero/missing package or hosted results rejected even for baseline) — **accepted**. D8 — accepted as deferral with the 8/9/10 split (A5). D11 — rejected as written, replaced by A3. Q2: downscale unless owner overrides. Q3: defer unpresentable demos; not all Multiview hooks wait until Task 10. Q4: `com.emeraldpi.spotter` for the agent build per spec §3 (owner confirmation of the listing still pending). Q5: `Game.isLive` allowed in TV view rendering under the existing rule; helpers with a `now`, store logic and cutoff tests still use `isLive(at:)`.

---

## 1. Worktree state (read-only probes, 2026-11-24)

| Probe | Result | Matches parent? |
|---|---|---|
| `git status` / HEAD | clean, `70c344c`, branch `phase-7a` | yes |
| `SpotterTV/`, `SpotterTVTests/`, `SpotterTVUITests/` | absent | yes (to create) |
| pbxproj IDs `5A00000000000000000001xx` | none in use; existing IDs stop at `…0036` and `…00A1` | yes, free |
| Spotter sync group / SpotterTests sync group | `5A0000000000000000000004` (has `exceptions = (…00A1)`); `5A0000000000000000000021` (no `exceptions` key yet) | yes. The coder **adds** an `exceptions` array to `…0021` |
| Project-level settings | `SDKROOT = iphoneos` and `IPHONEOS_DEPLOYMENT_TARGET = 26.0` at **project** level; `SWIFT_VERSION = 6.0` and `SWIFT_STRICT_CONCURRENCY = complete` at project level | TV targets must override `SDKROOT = appletvos` (parent says so) |
| Package product deps | local ones have no `package =` key; only AetherEngine has `package = …0012` | parent's table is right |
| Shared Task 1 set | `App/*.swift` 22 − 2 = 20, `App/Playback` 12, `Stores` 8, 6 Preview Swift + 2 JSON, 6 Feature files, `Game+Display.swift`, `PrivacyInfo.xcprivacy`. **53 `.swift` / 56 entries**, all exist | yes |
| `find Spotter -name '*.swift' \| wc -l` | **175** | yes |
| `#if os(` in `SpotterKit/Sources` | exactly `Storage/KeychainSecretStore.swift`, `Storage/EncryptedFileStore.swift` | yes |
| `#if os(` in `Spotter`, `SpotterTests` | **none** | yes (`SHARED_OS_BRANCHES` starts empty) |
| `userInterfaceIdiom` | only `Spotter/App/RootTabView.swift:133` | yes |
| `import UIKit` in `Spotter/` | `PlaybackRuntime`, `RootTabView`, `ChannelLogoCache`, `ChannelLogoView` | `PlaybackRuntime` and `ChannelLogoCache` are shared in Task 1 (parent: compiles for tvOS) |
| `PrivacyManifestTests` | 2 `@Test` functions, no app import | yes |
| `PlaybackAppFixtures`/`FakePlaybackRuntime` | each has one `@testable import Spotter`; `FakePlaybackEngine` imports only `Playback`; none reference other test helpers | yes, the 3-file share closes over itself |
| `rules-check.sh` | 10 `check` calls + `engine-product` + `hosts` = **12 PASS + 1 INFO** | yes |
| `release-check.sh` | **9** PASS lines | yes |
| `PreviewData.liveGame` | `games[0]` = first `header-nba.json` event **`401910007`** | yes |
| `PreviewData.games` day split | indices 0–7 are today (offset 14 h + i·40 min; 0 and 6 are re-dated live); **8–10 are tomorrow** (soccer fixture rows 3–5) | new fact, used in Task 5 |
| Agent TV sim | `8D12AB7B-…` **Booted**, runtime `tvOS-27-2`, Spotter **not installed** | yes |
| `simctl io … enumerate` / `screenshot` | one display, `TVOut` 3840×2160; plain `screenshot` exits 0 and defaults to TVOut; PNG ≈ **5.5 MB** | new fact (§2 D7) |
| `idb ui describe-all --udid 8D12…` (no app running) | **exit 1** | as the review found; re-probe with the app running in Task 3 |
| `idb`, `ffmpeg` | `/opt/homebrew/bin` | yes |

---

## 2. Deltas from the parent plan (reviewer: accept or reject each)

- **D1 Branch/worktree.** The parent's Global Constraints say "branch `phase-7-tvos` (worktree `.worktrees/phase-7-tvos`)". That predates the per-slice flow. For 7A: commit on `phase-7a` in `.worktrees/phase-7a`. All `$PWD` greps below are anchored to this worktree.
- **D2 Task 1 behavioral red is not reachable as written.** With `INFOPLIST_FILE = SpotterTV/Info.plist` set and the file missing, the **build** fails; no test runs. Fix: pass 1 omits `INFOPLIST_FILE` (and the `…0103` exception set). The red is then `allowsPlainHTTPForUserSources` failing at `#require` while the other 14 executions pass. Pass 2 adds the plist, the setting and `…0103`.
- **D3 No committed capture in Task 1** (review finding 9: the sole clean-capture recipe). Task 1 does an install/launch **smoke** only. Its screenshot goes to the scratchpad, gets inspected, and is not committed. The first committed TV capture is Task 3 Step 5 through `agent-capture.sh --tv`.
- **D4 Negative `rules-check` test on a disposable copy** (review finding 9). The parent still appends to the live `Spotter/App/AppTab.swift`. Instead, copy the checked dirs plus `scripts/` into a scratch directory, mutate the copy there, and run that copy's `rules-check.sh`.
- **D5 `hosts` and the INFO line are not driven by `DIRS`.** Both hard-code `Spotter SpotterKit/Sources`. Task 2 edits them explicitly to `Spotter SpotterTV SpotterKit/Sources`. Without that, "covers SpotterTV" is false.
- **D6 `agent-capture.sh --tv` validates more than the path suffix** (review finding 9). Before any terminate/uninstall/install it checks four things, each failure exiting 2:
  - `SPOTTER_APP` ends in `/SpotterTV.app`;
  - its `Info.plist` has `CFBundleIdentifier == com.emeraldpi.spotter` and `DTPlatformName == appletvsimulator`;
  - `simctl list devices -j` places the UDID under a `tvOS-` runtime;
  - the device state is `Booted` after the boot attempt.
- **D7 Capture size.** TVOut screenshots are 3840×2160, about 5.5 MB each, and 7A alone commits about 8. Proposal: `agent-capture.sh --tv` writes the full-res PNG, and the committed file is a `sips -Z 1920` downscale (1920×1080). The script records both sizes in its output. **Open question Q2** (the owner may prefer full-res).
- **D8 (accepted as deferral only; split 8/9/10 per §0 A5)** `runPlaybackDemo` and the playback/multiview demo hooks are not added in Task 4.** 7A has no player cover and no admission sheet. `-SpotterPlaybackDemo` would start a fake engine with no surface and no Menu-dismissal path. `-SpotterMultiviewDemo replacement` would leave an unpresented `pendingAddition`. Review finding 5 asks for no presentation layer without its modal contract. The hooks move to Task 8 (cover) and Task 10 (chooser). Task 4 keeps the refusal alert, `openTab`, `openSearch`/`searchNavigation` and the playback context. **Open question Q3.**
- **D9 iOS build + membership check after every pbxproj edit** (review finding 9). Tasks 3 and 5 edit the pbxproj too, not just Tasks 1 and 4. Each runs the iOS-set check (§4.3) and `scripts/test.sh` at the slice gate.
- **D10 Task 5 needs `FeedCardLayout.swift` shared.** `CompactGameCard`'s footer uses `FeedCardLayout.footerLineLimit(for:)`, and the parent says `TVCompactGameCard` reproduces that content. `FeedCardLayout` is a pure `enum` (SwiftUI `DynamicTypeSize` only), so it passes the sharing rule. Add `Features/Games/FeedCardLayout.swift` to the Task 5 share list (17 → 18 files). The TV cards keep the parent's fixed widths (560/400) and do **not** call `width(scaled:available:)`.
- **D11 (REJECTED as written; replaced by §0 A3 — the oracle is id `401861196` + a competitor-short-name fragment of the card summary, not `games[8].shortName`).** Tomorrow-only UI assertion becomes deterministic.** The parent says to read a tomorrow game "from the capture". Instead, pin `PreviewData.games[8]` (the first tomorrow game) in hosted `TVDemoFixtureTests` and mirror its id and label fragment as `TVUI.tomorrowGameID`/`tomorrowGameFragment`. That mirrors the `liveGameID` mechanism.
- **D12 League-row label wording is pinned on TV.** `LeagueRowView.accessibilityLabel(leagueName:gameCount:)` lives in a non-shared file. `TVLeagueRow` gets its own `static func accessibilityLabel(leagueName:gameCount:)`, and a hosted test pins `"NBA, 1 game"` and `"NBA, 3 games"`. That keeps the same wording without sharing the phone row.
- **D13 Executed-count discipline** (review finding 10). `test-tv.sh` writes result bundles (`-resultBundlePath`) and prints `passed/failed/skipped` from `xcrun xcresulttool get test-results summary`. It exits non-zero when the executed count is 0 or `failed > 0`. Every expected count below is given as **functions / executions** (unit) or **tests** (UI).
- **D14 iOS baseline measured, not forecast.** Task 0 records the real `scripts/test.sh` package/hosted totals before any change. Every "unchanged" claim compares with that baseline, not with the parent's 660/467.

---

## 3. Review findings that apply to 7A, and how this slice discharges them

| Finding | 7A obligation | Where |
|---|---|---|
| 1 (storage) | Owner chose **best-effort**; verification is Task 11 (7D). 7A must not touch `StorageLocation`, stores or Keychain. Hosted TV tests run with `-SpotterUnitTestHost` (no store I/O). UI tests and captures use `-SpotterDemoContent` (no production writes). | boundary check §4.4 |
| 5 (modal contract) | 7A adds **no** cover, sheet or root overlay. The only presentation is the system `.alert` for source refusal. Demo hooks are deferred (D8). | Task 4 |
| 9 (commands/boundary) | Canonical TV destination only. Validate platform/product/UDID before install. No direct capture outside `agent-capture.sh --tv` (D3). Shared-set check via SwiftFileList **sets**. Disposable-copy negative test (D4). Untracked files in the final boundary check. Never mirror a TV build. | Tasks 1–5, §4 |
| 10 (bookkeeping) | Scaffolding gates are labeled as such. Each behavioral red names its assertion. Functions and executions are counted separately. Zero executed / skipped is never PASS (D13). | every task |

---

## 4. Shared conventions for this slice

### 4.1 Commands

```bash
cd /Users/connor/Documents/GitHub/spotter/.worktrees/phase-7a
TV_DEST='platform=tvOS Simulator,id=8D12AB7B-BBAA-418F-BE22-3F2A0879688C'
D=$(mktemp -d "${TMPDIR:-/tmp}/spotter-7a.XXXXXX")
# TV unit run
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTV -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$D/unit.xcresult" -only-testing:SpotterTVTests/<Suite>
# TV UI run (from Task 3)
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTVUI -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$D/ui.xcresult" -only-testing:SpotterTVUITests/<Class>
# Counts (never trust a green line alone)
xcrun xcresulttool get test-results summary --path "$D/unit.xcresult"   # JSON by default (no --format); see §0 A2: fresh bundle per run
# Full
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh        # from Task 2
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh           # iOS: agent clean build/test + in-place owner-iPhone mirror (unchanged script)
```

- Never `name=`, `booted`, or any UDID other than `8D12AB7B-…` (TV) / `0F9489BB-…` (iPhone, via `test.sh` only).
- Never install a TV build anywhere but the agent TV sim. Never touch `F282C27C-…`, `5CA7633F-…` or any owner device.

### 4.2 TV shared-set check (`$TVL` = `$D/Build/Intermediates.noindex/Spotter.build/Debug-appletvsimulator/SpotterTV.build/Objects-normal/arm64/SpotterTV.SwiftFileList`)

Build the expected set from the pbxproj block `Exceptions for "Spotter" folder in "SpotterTV" target`: its `.swift` entries prefixed with `$PWD/Spotter/`, unquoted, sorted. Compare it with `grep "^$PWD/Spotter/" "$TVL" | sort`. The two must be **identical**, with `diff` printing nothing. Resources: every non-Swift manifest entry exists in the Debug `SpotterTV.app`, except the two JSON fixtures, which are absent in Release. A small `python3 -I` helper in the scratchpad is fine; it is not committed.

### 4.3 iOS set check (after any pbxproj edit)

Build iOS into `$D`. Then `grep "^$PWD/Spotter/.*\.swift$" <iOS SwiftFileList> | sort` must equal `find "$PWD/Spotter" -name '*.swift' | sort` (175 today; plus any new shared iOS file, of which 7A adds none). `$PWD/SpotterTV` never appears in the iOS list.

### 4.4 Boundary check (end of every task; mandatory at the slice gate)

```bash
git status --porcelain                      # empty after commit (catches untracked files)
git diff --name-only phase-7-tvos...HEAD    # ⊆ allowlist below
git diff --stat phase-7-tvos -- SpotterKit  # empty
```

**Allowlist:**
- `Spotter.xcodeproj/project.pbxproj`, `Spotter.xcodeproj/xcshareddata/xcschemes/SpotterTV{,UI}.xcscheme`
- `SpotterTV/**`, `SpotterTVTests/**`, `SpotterTVUITests/**`
- `scripts/{test-tv.sh,release-check.sh,rules-check.sh,agent-capture.sh}`, and `scripts/ax-audit.py` only if Task 3 enables describe
- `Spotter/App/Playback/MultiviewViewport.swift`, `SpotterTests/PlaybackAppFixtures.swift`, `SpotterTests/FakePlaybackRuntime.swift`
- `docs/screenshots/phase-7/**`, `docs/superpowers/**`, `AGENTS.md`

For every shared-file diff, inspect it by eye: only the seam lines named in its task.

---

## Task 0: Baseline (no commit)

- [x] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh`. Record the package total (`swift test` "N tests") and the hosted executed count (xcresult or log) as `BASE_PKG`/`BASE_HOSTED`. Also record `scripts/rules-check.sh` (12 PASS + INFO n) and `scripts/release-check.sh "$(mktemp -d)"` (9 PASS). If anything fails, **stop and report**: 7A doesn't start on a red baseline.

---

## Task 1: TV targets, scheme, app entry and the shared core

**Files**
- Modify `Spotter.xcodeproj/project.pbxproj`. Hand-editing it is the parent's sanctioned exception, because a new target can only be declared there. Objects as in the parent's table, *(parent, verbatim)*:
  - IDs `5A00000000000000000001` + `00…0A`, `10…1A`, `20…2A`, `30…3B`;
  - `targets` += `…0100`, `…0130`; `TargetAttributes` (`CreatedOnToolsVersion = 27.2`, tests `TestTargetID = …0100`);
  - main group += `…0102`, `…0132`; Products += `…0101`, `…0131`;
  - group `…0004` `exceptions` += `…0104`; group `…0021` gets a **new** `exceptions = (…0133)`.
- Create `Spotter.xcodeproj/xcshareddata/xcschemes/SpotterTV.xcscheme`. It has the shape of `Spotter.xcscheme` with BlueprintIdentifiers `…0100`/`…0130`, BuildableNames `SpotterTV.app`/`SpotterTVTests.xctest`, TestAction args `-SpotterDemoContent -SpotterUnitTestHost`, and `shouldUseLaunchSchemeArgsEnv = "NO"`.
- Create `SpotterTV/Info.plist` (byte-identical to `Spotter/Info.plist`, `cmp` silent), `SpotterTV/App/SpotterTVApp.swift`, `SpotterTV/App/TVRootView.swift`, `SpotterTV/App/TVPendingTabView.swift`.
- Create `SpotterTVTests/TVBundleTests.swift`.
- Shared membership `…0104`: the 56 entries listed in parent Task 1, **sorted**, relative to `Spotter/`, quoted where a path contains a space or `+` (`"Preview Content/…"`, `"Features/Games/Game+Display.swift"`). `…0133`: `PrivacyManifestTests.swift`.
- `…0103` (`membershipExceptions = (Info.plist)` on `SpotterTV`'s own group) lands in pass 2 (D2).
- Modify `AGENTS.md`: Layout gains `SpotterTV/` and `SpotterTVTests/`, plus the Decision-log line below.

**Build settings:** exactly the parent's lists for `SpotterTV` (Debug/Release; Release adds `EXCLUDED_SOURCE_FILE_NAMES`) and for `SpotterTVTests`. No asset catalog and no `ASSETCATALOG_*` keys. `SpotterTVTests` also gets `SUPPORTED_PLATFORMS = "appletvos appletvsimulator"` so `-destination` resolves. This is a slice addition; harmless if redundant.

**Interfaces**

*Consumes (parent, verbatim):* `ScheduleStore()`, `PreferencesStore()`, `MatchStore()`, `SourcesStore(library:loading:refreshIntervals:)`, `SourceLibrary(secrets: KeychainSecretStore())`, `LiveSourceLoading()`, `PlaybackCoordinator(runtime: PlaybackRuntime.live())`, `PlaybackCoordinator.preview(scenario:)`, `PreviewData.scheduleStore()/preferencesStore(_:)/matchStore()/demoSourcesStore()/preferences`, `Phase5PreviewData.preferences(for:)/availableSourceIDs(playbackDemoActive:)`, `InitialPlaybackArgument.value`, `InitialMultiviewArgument.value`, `InitialPhase5Argument.value`, `InitialTabArgument.value`, `DemoContentArgument.isEnabled/isUnitTestHost`, `MatchingDriver(isEnabled:)`, `PlaybackDriver(isEnabled:)`, `AppearancePreference.colorScheme`, `ChannelLogoCache()`, `\.channelLogoCache`, `EngineInfo.aetherEngineVersion`, `AboutCatalog.aetherEngineVersion`, `LicenseBundle.text(for:)`, `LicenseResource.allCases`.

*Produces (parent, verbatim):*
- `@main struct SpotterTVApp: App` is a fresh file with the same three branches as `SpotterApp.init`/`body`: demo, unit-test host (`Color.clear`) and live.
  - It injects the same six root values: `ScheduleStore`, `PreferencesStore`, `SourcesStore`, `MatchStore`, `PlaybackCoordinator`, `\.channelLogoCache`.
  - It applies the same `MatchingDriver`/`PlaybackDriver` modifiers and the one `.preferredColorScheme(preferencesStore.preferences.appearance.colorScheme)`.
  - It has the same scene-phase and refresh-interval `onChange`s and the same `.task` start order. Its root is `TVRootView()`.
  - *Slice note:* `SpotterApp.swift`'s file-private `previewCoordinator()` is not shared. `SpotterTVApp.swift` carries its own file-private copy with the same `#if DEBUG` body, written fresh.
- `struct TVRootView: View` has `@State private var selection: AppTab = InitialTabArgument.value ?? .games` and a `TabView(selection:)` with:
  - `Tab("Games", systemImage: "sportscourt", value: AppTab.games)`, `"Multiview"`/`"rectangle.split.2x2"`, `"Sources"`/`"antenna.radiowaves.left.and.right"`, `"Settings"`/`"gearshape"`, `Tab(value: AppTab.search, role: .search)`;
  - every tab shows `TVPendingTabView(title:)`.
- `struct TVPendingTabView: View { let title: String }` renders `ContentUnavailableView(title, systemImage: "tv", description: Text("Coming in this phase."))`. It is temporary (deleted in Task 14).

**Steps**
- [x] **1. Write the tests.** `SpotterTVTests/TVBundleTests.swift` holds the parent's five functions, verbatim (`allowsPlainHTTPForUserSources`, `identityIsTheAppleTVApp`, `linkedEngineIsThePinnedDisclosure`, `everyBundledLicenseLoads` ×9 args, `debugHostBundlesThePreviewFixtures`); `@Suite struct TVBundleTests`, `import Testing`, `import SpotterAbout`, `@testable import SpotterTV`.
- [x] **2. Scaffolding gate (not a behavior test).** The TV unit command with `-only-testing:SpotterTVTests/TVBundleTests` fails with `does not contain a scheme named "SpotterTV"`.
- [x] **3. Pass 1 (D2):**
  - add the targets, scheme, `…0104`/`…0133` membership, `SpotterTVApp`, `TVRootView` and `TVPendingTabView`, with **no** `INFOPLIST_FILE` and no `…0103`;
  - `plutil -lint Spotter.xcodeproj/project.pbxproj` → `OK`;
  - run `TVBundleTests`. **Behavioral red:** exactly 1 failure, `allowsPlainHTTPForUserSources` at `#require` (ATS dictionary nil), with 12 passing. That is 5 functions, 13 executions (4 + 9).
  - If anything else fails, fix that first. The red must be the ATS one alone.
- [x] **4. Pass 2:** add `SpotterTV/Info.plist` (`cmp Spotter/Info.plist SpotterTV/Info.plist` silent), `INFOPLIST_FILE = SpotterTV/Info.plist` and `…0103`. Rerun → **green: 13/13**.
- [x] **5. Project and membership verification:**
  - `xcodebuild -list` shows targets `Spotter`, `SpotterTests`, `SpotterTV`, `SpotterTVTests` and schemes `Spotter`, `SpotterTV`.
  - `xcodebuild -project Spotter.xcodeproj -scheme SpotterTV -destination "$TV_DEST" -derivedDataPath "$D" build` → `** BUILD SUCCEEDED **`.
  - §4.2 set check: the `diff` is empty (53 files), `RootTabView.swift`/`SpotterApp.swift` are absent, and the Debug app contains `header-nba.json`, `header-soccer-discovery.json` and `PrivacyInfo.xcprivacy`.
  - Release build into a second `$D2`: both JSON fixtures are absent from `Release-appletvsimulator/SpotterTV.app`, and `PrivacyInfo.xcprivacy` is present.
  - §4.3 iOS set check passes.
  - **STOP:** if the shared files are missing from `$TVL`, Xcode is treating `…0104` as an exclusion. Report BLOCKED with the pbxproj block. Do **not** add `Spotter` to `SpotterTV`'s synchronized groups.
- [x] **6. Full TV unit run:** `-only-testing:SpotterTVTests` → **7 functions / 15 executions pass, 0 failed, 0 skipped** (`TVBundleTests` 5/13 + `PrivacyManifestTests` 2/2), confirmed from xcresult.
- [x] **7. Launch smoke (D3, no committed evidence):**
  - `xcrun simctl boot 8D12AB7B-… || true`;
  - check that `plutil -extract CFBundleIdentifier raw` on the Debug app's Info.plist prints `com.emeraldpi.spotter`, and `DTPlatformName` prints `appletvsimulator`;
  - `simctl install 8D12AB7B-… <Debug SpotterTV.app>`, then `simctl launch 8D12AB7B-… com.emeraldpi.spotter -SpotterDemoContent`, which prints a PID;
  - after ≥ 5 s, `simctl io 8D12AB7B-… screenshot <scratchpad>/t1-smoke.png`;
  - read the image and note whether it shows the top tab bar with five tabs and the placeholder. Not committed.
- [x] **8. iOS non-regression:** `scripts/test.sh` exits 0. Package = `BASE_PKG`, hosted = `BASE_HOSTED`.
- [x] **9. `scripts/rules-check.sh`** → 12 PASS + INFO (it doesn't scan `SpotterTV` yet; Task 2 changes that).
- [x] **10. Boundary (§4.4), then commit:**

```bash
git add Spotter.xcodeproj SpotterTV SpotterTVTests AGENTS.md
git commit -m "feat(tv): SpotterTV and SpotterTVTests targets with the shared store and playback core"
```

Decision-log line: the parent's Task 1 line, verbatim, plus: "First committed capture deferred to Task 3 (`agent-capture.sh --tv`); Task 1 is a launch smoke only."

---

## Task 2: TV test, release and rules scripts

**Files:** create `scripts/test-tv.sh`. Modify `scripts/release-check.sh`, `scripts/rules-check.sh`, and `AGENTS.md` (Commands TV block + Gotcha).

**Interfaces** *(parent, verbatim, with slice amendments in italics)*
- `scripts/test-tv.sh`:
  - destination `SPOTTER_TV_TEST_DESTINATION`, default `platform=tvOS Simulator,id=8D12AB7B-BBAA-418F-BE22-3F2A0879688C`;
  - the value must **equal** that string exactly, or the script exits 2 before any work;
  - `SPOTTER_TV_TEST_GUARD_ONLY=1` prints `guard ok` and exits 0;
  - derived data comes from `SPOTTER_DERIVED_DATA` or `mktemp -d`;
  - it runs `build -scheme SpotterTV`, then `test -scheme SpotterTV -parallel-testing-enabled NO -disable-concurrent-destination-testing -only-testing:SpotterTVTests` *with `-resultBundlePath "$DERIVED/tv-unit.xcresult"`, then prints `tv-unit: passed=P failed=F skipped=S` from `xcresulttool` and exits 1 if `P+F == 0` or `F > 0` (D13)*;
  - it never mirrors or installs elsewhere, and exits with the first failing step's status.
- `scripts/release-check.sh`:
  - keeps the 9 iOS checks;
  - `demo-strings-list` scans `Spotter SpotterTV`;
  - `DEMO_PATTERN` += `SpotterSurfaceSpike|SpotterSurfaceSpikeTiles|TVSurfaceSpike`;
  - it then builds `-scheme SpotterTV -configuration Release -destination "platform=tvOS Simulator,id=$TV_UDID"` into the same `$D`, with `TVAPP=$D/Build/Products/Release-appletvsimulator/SpotterTV.app`;
  - it prints `tv-fixtures`, `tv-manifests`, `tv-demo-strings`, `tv-ffmpeg-set`, `tv-licenses` and `tv-plist` (keys as in the parent), reusing the iOS bodies as functions `check_fixtures <app>`, `check_manifests <app>`, `check_demo_strings <app> <binary>`, `check_ffmpeg <app>`, `check_licenses <app>`;
  - exit 0 only with **15 PASS**.
  - *Probe hook for the negative test (no build):* `SPOTTER_RELEASE_CHECK_PROBE="demo-strings <app> <binary>" scripts/release-check.sh` runs only that function and exits 0 on PASS, 1 on FAIL.
- `scripts/rules-check.sh`:
  - `DIRS=(Spotter SpotterTV SpotterKit/Sources)`, *and the `hosts` grep and the INFO grep are edited to `Spotter SpotterTV SpotterKit/Sources` (D5)*;
  - new checks `kit-os-branches`, `shared-os-branches` (`SHARED_OS_BRANCHES=()`), `tv-no-idiom`, `tv-app-wiring` (the parent's ten tokens, all present in `SpotterApp.swift` today), and `tv-manifest-exists`, as defined in the parent;
  - expected **17 PASS + 1 INFO**.

**Steps**
- [x] **1. Guard proof.** Record the 4 exit codes for the commit body:

  | Input | Expected |
  |---|---|
  | `SPOTTER_TV_TEST_GUARD_ONLY=1 scripts/test-tv.sh` | `guard ok`, exit 0 |
  | `SPOTTER_TV_TEST_DESTINATION='platform=tvOS Simulator,name=Spotter Agent (Apple TV)'` | exit 2 |
  | lowercase UDID | exit 2 |
  | `…id=0F9489BB-B851-4084-BD4B-AD441DFB84C5` | exit 2 |
  | *Extra:* `"$TV_DEST,arch=arm64"` | exit 2 (exact match, no substring) |

- [x] **2. Run** `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → exit 0, `tv-unit: passed=15 failed=0 skipped=0`.
- [x] **3. release-check red → green.**
  - Red: `SPOTTER_RELEASE_CHECK_PROBE="demo-strings <Debug SpotterTV.app from step 2> SpotterTV"` → `FAIL`, exit 1 (Debug contains `SpotterDemoContent`, and/or a `*.debug.dylib` exists). Proves the check can fail.
  - Green: `scripts/release-check.sh "$(mktemp -d)"` → 15 `PASS`, exit 0.
- [x] **4. rules-check red → green (D4).**
  - Red, on a disposable copy:

    ```bash
    C=<scratchpad>/rules-copy
    rsync -a Spotter SpotterTV SpotterTests SpotterKit scripts Spotter.xcodeproj "$C/"
    printf '#if os(tvOS)\n#endif\n' >> "$C/Spotter/App/AppTab.swift"
    "$C/scripts/rules-check.sh"
    ```

    Expected: `FAIL shared-os-branches` naming `Spotter/App/AppTab.swift`, non-zero exit.
  - Second red, on the copy: delete `KeychainSecretStore()` from the copy's `SpotterTV/App/SpotterTVApp.swift` → `FAIL tv-app-wiring`.
  - Green: live `scripts/rules-check.sh` → 17 PASS + 1 INFO, exit 0. `git status` shows only the intended script edits.
- [x] **5. Boundary, then commit:**

```bash
git add scripts/test-tv.sh scripts/release-check.sh scripts/rules-check.sh AGENTS.md
git commit -m "chore(tv): agent-TV-only test script, TV release checks and TV rules"
```

Gotcha line: parent's verbatim, plus "`test-tv.sh` fails on zero executed tests (xcresult summary)."

---

## Task 3: TV UI automation (idb probe, `SpotterTVUITests`, `--tv` capture)

**Files**
- Modify the pbxproj: `SpotterTVUITests` IDs `…0140`–`…014A` and settings as in the parent, verbatim, plus `SUPPORTED_PLATFORMS = "appletvos appletvsimulator"`. `targets` += `…0140`; main group += `…0142`; Products += `…0141`; `TargetAttributes` `TestTargetID = …0100`.
- Create `Spotter.xcodeproj/xcshareddata/xcschemes/SpotterTVUI.xcscheme` (testable `SpotterTVUITests`, no arguments).
- Create `SpotterTVUITests/TVUI.swift` and `SpotterTVUITests/TVShellUITests.swift`.
- Modify `scripts/agent-capture.sh` (`--tv`, D6/D7), `scripts/test-tv.sh` (UI step), and `scripts/ax-audit.py` **only if** describe works. Also `AGENTS.md` (Gotcha).
- Create `docs/screenshots/phase-7/automation/` (the first committed capture).

**Interfaces** *(parent, verbatim)*

```swift
@MainActor enum TVUI {
    static let liveGameID = "401910007"   // pinned by TVDemoFixtureTests (Task 5)
    /// Launches SpotterTV with "-SpotterDemoContent" prepended to `arguments`.
    static func launch(_ arguments: [String]) -> XCUIApplication
    static func press(_ button: XCUIRemote.Button, times: Int = 1)
    /// The element whose `hasFocus` is true (predicate query over `app.descendants(matching: .any)`).
    static func focused(in app: XCUIApplication) -> XCUIElement
}
```

- UI test classes are `@MainActor final class …: XCTestCase` with `continueAfterFailure = false`.
  - Attachments: `XCTAttachment(screenshot: XCUIScreen.main.screenshot())`, `.keepAlways`, named `<test>-<step>`.
  - Export: `xcrun xcresulttool export attachments --path <xcresult> --output-path <dir>`.
  - *Slice addition:* `focused(in:)` waits ≤ 5 s for exactly one `hasFocus == true` element and fails with the element count otherwise. No unbounded loops; every `press` is followed by a bounded wait.
- `scripts/agent-capture.sh <out.png> --tv [--appearance light|dark] [--wait <s>] [--describe <json>] -- <args>`:
  - hard-coded UDID `8D12AB7B-…` and bundle `com.emeraldpi.spotter`;
  - the D6 validations run before terminate/uninstall/install (each exits 2);
  - `--content-size` with `--tv` exits 2; `--describe` with `--tv` exits 2 unless `TV_DESCRIBE=1`;
  - `--appearance` with `--tv` exits 2 unless `TV_APPEARANCE=1` (set from Step 1);
  - D7: writes `<out>` downscaled to 1920 px wide (full-res kept only if Q2 says so) and prints both sizes;
  - iOS behavior without `--tv` is byte-for-byte unchanged in its effect (the diff touches only the new branch and option parsing).

**Steps**
- [x] **1. Probe (record only).**
  - Install and launch through a temporary direct path: same validations as D6, launch args `-SpotterDemoContent -SpotterInitialTab games`.
  - With the app **running**, run `idb ui describe-all --udid 8D12AB7B-… --json > <scratchpad>/probe.json`. Record the exit code, whether an `Application` element with a frame exists, and whether five tab buttons are listed. (Today, with no app running, it exits 1.)
  - `idb ui key --udid 8D12AB7B-… 79`, with scratchpad screenshots before and after. Record whether the PNGs differ (`cmp`) **and**, by reading them, whether Multiview shows focus.
  - `xcrun simctl ui 8D12AB7B-… appearance light; xcrun simctl ui 8D12AB7B-… appearance`. Record whether it reads back `light`, then restore `dark`.
  - Set `TV_DESCRIBE`/`TV_APPEARANCE` from the results.
- [x] **2. Scaffolding gate:** the TV UI command fails with no scheme `SpotterTVUI`.
- [x] **3. Add the target, scheme and `TVUI`**, plus `TVShellUITests.testRemoteMovesFocusAcrossTabs` *(parent, verbatim)*:
  - launch `["-SpotterInitialTab","games"]`;
  - wait ≤ 10 s for `app.tabBars.buttons["Games"]`;
  - assert that the focused label is `Games`;
  - `press(.right)`;
  - assert that the focused label is `Multiview`;
  - attach before/after screenshots.
  - `plutil -lint`, then the §4.3 iOS set check.
- [x] **4. Run it.** Expected **1 test passed, 0 skipped** (xcresult). This is a **characterization** test of the system tab bar: there is no product code to turn it red, and the review accepts that if it's labeled so.
  - **VERIFY branch A:** focus starts in content, not on the tab bar. Assert on the label after a bounded `press(.up)` instead and record it.
  - **VERIFY branch B:** the runner cannot launch or drive the headless agent TV. Record **BLOCKED** with the log excerpt. Every later `SpotterTVUITests` step in 7A (Tasks 4 and 5) becomes a named owner check carried to Task 18's record, and the hosted suites still run. Don't try other tools. Exception, carried for 7B: the Task 6 surface gate keeps its `simctl` second runner and stays mandatory. Not 7A's job; record it in the handoff.
- [x] **5. `--tv` capture proof.**
  - `SPOTTER_APP="$D/Build/Products/Debug-appletvsimulator/SpotterTV.app" scripts/agent-capture.sh docs/screenshots/phase-7/automation/games-placeholder.png --tv -- -SpotterDemoContent` → exit 0. Record the `sips` size. Read the image: tab bar plus placeholder.
  - Negative cases (no device state changes; check with `simctl listapps` that nothing was reinstalled for an exit-2 case):
    - iOS `Spotter.app` with `--tv` → exit 2;
    - a copy of `SpotterTV.app` renamed `SpotterTV.app` whose plist `DTPlatformName` was rewritten to `iphonesimulator` (in the scratchpad) → exit 2;
    - `--tv --content-size large` → exit 2;
    - `--tv --describe x.json` with `TV_DESCRIBE=0` → exit 2.
- [x] **6. UI step in `test-tv.sh`.** After the unit step, run `test -scheme SpotterTVUI … -only-testing:SpotterTVUITests -resultBundlePath "$DERIVED/tv-ui.xcresult"` (summary line `tv-ui: …`, zero executed = fail) unless `SPOTTER_TV_SKIP_UI=1`, which prints `tv-ui: SKIPPED (not green)`. Run the full script → exit 0, unit 15, UI 1.
- [x] **7. Boundary, then commit:**

```bash
git add Spotter.xcodeproj SpotterTVUITests scripts/agent-capture.sh scripts/test-tv.sh docs/screenshots/phase-7/automation AGENTS.md
# + scripts/ax-audit.py only if Step 1 enabled describe
git commit -m "test(tv): remote-driven UI tests and the agent TV capture path"
```

Gotcha line: the parent's template with the probe results filled in, plus "TV screenshots: one TVOut display, 3840×2160; committed copies downscaled to 1920 (D7/Q2)."

---

## Task 4: Root playback context, TV viewport, refusal alert; VERIFY the tab bar and appearance

**Files**
- Modify `Spotter/App/Playback/MultiviewViewport.swift`: shared seam, the additive `#if os(tvOS)` block only.
- Modify `SpotterTV/App/TVRootView.swift`.
- Modify `SpotterTests/PlaybackAppFixtures.swift` and `SpotterTests/FakePlaybackRuntime.swift`: replace the single `@testable import Spotter` with `#if os(tvOS)` / `@testable import SpotterTV` / `#else` / `@testable import Spotter` / `#endif`. Nothing else changes.
- Shared membership:
  - `…0133` += `FakePlaybackEngine.swift`, `FakePlaybackRuntime.swift`, `PlaybackAppFixtures.swift` (sorted);
  - `…0104` += `Features/Player/SourceRefusalPresentation.swift`.
- Create `SpotterTVTests/TVViewportTests.swift`.
- Modify `SpotterTVUITests/TVShellUITests.swift`, `scripts/rules-check.sh` (`SHARED_OS_BRANCHES=(Spotter/App/Playback/MultiviewViewport.swift SpotterTests/FakePlaybackRuntime.swift SpotterTests/PlaybackAppFixtures.swift)`), `AGENTS.md`.

**Interfaces**

*Consumes (parent, minus the D8 demo items):* `PlaybackCoordinator.applyContext(selectedTab:scenePhase:visibleLimit:)`, `multiviewNavigationID`, `acknowledgeMultiviewNavigation(id:)`, `SourceRefusalPresentation.isPresented(coordinator:)`, `coordinator.sourceRefusalMessage`, `OpenTabAction`, `OpenSearchAction`, `SearchNavigationState.open(_:)`, `Phase5PreviewData.query(for:)`, `PlaybackEnv`, `PlaybackAppFixtures.request(_:)`, `settle()`, `MultiviewSession.expandedLimit`.

*Produces (parent, verbatim):*

```swift
#if os(tvOS)
/// tvOS always takes the large-screen path: four tiles at any size; no portrait rule, no rotation, no idiom.
static var televisionLimit: Int { 4 }
#endif
```

- `TVRootView.applyPlaybackContext()` calls `coordinator.applyContext(selectedTab: selection, scenePhase: scenePhase, visibleLimit: MultiviewViewport.televisionLimit)`.
  - It is driven by `.onChange(of: selection, initial: true)`, `.onChange(of: scenePhase)`, and the `multiviewNavigationID` hook (select `.multiview`, acknowledge, apply), the same behavior as `RootTabView` lines 42–47.
  - There is no `onGeometryChange`: TV has no viewport input.
- `TVRootView` also adds:
  - `.alert("Stream unavailable", isPresented: SourceRefusalPresentation.isPresented(coordinator:)) { Button("OK", role: .cancel) {} } message: { Text(coordinator.sourceRefusalMessage ?? "") }`;
  - `@State private var searchNavigation = TVRootView.makeSearchNavigation()`, the same DEBUG Phase 5 open as `RootTabView.makeSearchNavigation()`;
  - `.environment(\.openTab, OpenTabAction { selection = $0 })`;
  - `.environment(\.openSearch, OpenSearchAction { searchNavigation.open($0); selection = .search })`.
- **Not in 7A (D8):** `runPlaybackDemo()`, `seedMultiviewDemo`, `presentMultiviewDemoInteraction`, `play(PlaybackPreviewData…)`, and any `.fullScreenCover`, `.sheet` or `.overlay`.

**Steps**
- [x] **1. Write the tests.** `@MainActor @Suite struct TVViewportTests`:
  - `televisionLimitIsTheExpandedLimit`;
  - `fourTilesStayVisibleAndAFifthOpensTheChooser`. *(parent, verbatim.)*
- [x] **2. Red:** `-only-testing:SpotterTVTests/TVViewportTests` fails to **compile**, with `televisionLimit` and `PlaybackEnv` not in scope. That is a compile red: the seam and the fixture share are both missing, and it is named as such.
- [x] **3. Implement** the seam, the import seam, the membership and the `TVRootView` hooks.
  - Inspect `git diff Spotter/ SpotterTests/`: exactly the 3 `#if os(tvOS)` blocks; no other line changes.
- [x] **4. Green, both platforms:**
  - `TVViewportTests` → 2/2.
  - `scripts/test-tv.sh` → unit **9 functions / 17 executions**, UI 1.
  - `scripts/test.sh` → package `BASE_PKG`, hosted `BASE_HOSTED` (the fixture import seam compiles the `#else` branch on iOS), `MultiviewViewportTests` included.
  - §4.2 TV set check (54 `.swift`), §4.3 iOS set check.
  - `scripts/rules-check.sh` → 17 PASS + INFO.
- [x] **5. VERIFY the tab bar and search tab** *(parent)*. Add `TVShellUITests.testTabBarListsFiveTabs`: `app.tabBars.buttons` contains `Games`, `Multiview`, `Sources`, `Settings`, `Search`. Expected: UI 2/2.
  - Capture `docs/screenshots/phase-7/7a/tab-bar.png` (`--tv -- -SpotterDemoContent`) and read it.
  - **Branch:** if there is no `"Search"` element, or it renders without an icon, change the tab to `Tab("Search", systemImage: "magnifyingglass", value: AppTab.search)`, rerun, and record it.
- [x] **6. VERIFY appearance** *(parent)*:
  - `appearance-light-over-dark.png`: `--appearance dark` (only if `TV_APPEARANCE=1`) with `-SpotterDemoContent -SpotterPhase5Demo appearance-light`;
  - `appearance-dark-over-light.png`: the reverse;
  - read both. Each must follow the forced preference.
  - If `TV_APPEARANCE=0`, capture both forced preferences under the sim's current appearance (read it with `simctl ui … appearance` if possible), and record that "over the opposite system appearance" is unproven, for an owner check.
  - **Branch:** `.preferredColorScheme` has no effect → stop this item and record it for the owner. No UIKit override.
  - Restore the sim to dark.
- [x] **7. Boundary, then commit:**

```bash
git add Spotter/App/Playback/MultiviewViewport.swift SpotterTests/PlaybackAppFixtures.swift SpotterTests/FakePlaybackRuntime.swift \
  Spotter.xcodeproj SpotterTV SpotterTVTests SpotterTVUITests scripts/rules-check.sh docs/screenshots/phase-7/7a AGENTS.md
git commit -m "feat(tv): root playback context with the four-tile TV viewport and refusal alert"
```

Decision-log line: the parent's template filled in, plus "Playback/Multiview DEBUG demo hooks deferred to Tasks 8/10 (no presenter in 7A)."

---

## Task 5: Games home

**Files**
- Create `SpotterTV/Features/Shared/TVChoiceButtons.swift`.
- Create `SpotterTV/Features/Games/`: `TVGamesView`, `TVFeaturedRow`, `TVHeroGameCard`, `TVLeagueRow`, `TVCompactGameCard`, `TVLeagueGamesView`, `TVGameDetailView`, `TVGameHeaderView`, `TVGameHeaderTeam`, `TVSourcesBanner` (`.swift` each).
- Modify `SpotterTV/App/TVRootView.swift`: the Games tab becomes `TVGamesView()`.
- Shared membership `…0104` += the parent's 17 `Features/Games/` files **+ `FeedCardLayout.swift` (D10)** = 18. The TV `.swift` set becomes 54 + 18 = **72**.
- Create `SpotterTVTests/TVDemoFixtureTests.swift`, `SpotterTVTests/TVLeagueRowTests.swift` (D12), `SpotterTVUITests/TVGamesUITests.swift`.
- Modify `SpotterTVUITests/TVUI.swift`: `tomorrowGameID` and `tomorrowGameFragment` (D11).

**Interfaces**

*Consumes (parent, verbatim):* `HomeFeedBuilder.build(games:day:filter:preferences:now:calendar:)`, `FeedFilter`, `ScheduleDay.allCases/.title`, `GamesEmptyPresentation.resolve(hasFetched:isRefreshing:problem:filter:)`, `GamesEmptyState(presentation:day:filter:retry:)`, `FilterChipRow(filter:availableSports:)`, `LeagueRow`, `Game.involvesFavorite(in:)`, `accessibilitySummary`, `TeamColor.gradient(for:)`, `HeroTeamColumn(competitor:)`, `GameScoreOrTimeView(game:scoreFont:timeFont:startFormat:)`, `LiveBadge(text:)`, `StreamCountLabel(game:style:showsSeparator:)`, `StreamCountLabel.visibleCount(for:matchStore:sourcesStore:)`, `StreamCountLabel.text(count:)`, `CompactTeamLine(competitor:showsScore:)`, `TeamLogoView(competitor:size:)`, `.gameContextMenu(for:)`, `.liveScoreLease(hasLive:)`, `PreferencesStore.setHidden(_:leagueID:)`, `toggleFavorite(_:)`, `InitialDayArgument.value`, `InitialGameArgument.value`, `\.openTab`. *Slice addition:* `FeedCardLayout.footerLineLimit(for:)`.

*Produces:* the parent's Task 5 list, verbatim (`TVChoiceButtons`, `TVGamesView`, `TVFeaturedRow`, `TVHeroGameCard` 560 pt, `TVCompactGameCard` 400 pt, `TVLeagueRow`, `TVLeagueGamesView` 3-column `LazyVGrid`, `TVGameHeaderView`/`TVGameHeaderTeam`, `TVGameDetailView`, `TVSourcesBanner`). Slice amendments:
- `TVLeagueRow` exposes `static func accessibilityLabel(leagueName: String, gameCount: Int) -> String`, the same formula as `LeagueRowView` (D12).
- Live checks in the TV views use the same `Game.isLive` view convenience as `GamesView`, per the Gotcha: views only. TV views join the set of views allowed to call `.isLive`; record this in the Decision log. The Phase 6 T1 Task 9 audit named `Spotter/Features/` only.
- No `.refreshable`, no `DayPicker`, no `@ScaledMetric` widths, no `.buttonStyle(.plain)` anywhere in `SpotterTV/`. Grep check in Step 4.

**Steps**
- [x] **1. Write the tests.**
  - `TVDemoFixtureTests` (hosted):
    - `liveDemoGameIDIsStable`: `PreviewData.liveGame.id == "401910007"` *(parent, verbatim)*;
    - `tomorrowDemoGameIsStable` (D11): `PreviewData.games[8]` has a start date in tomorrow (`Calendar.current.isDateInTomorrow`), its id equals the literal the coder reads from the fixture now (record it), and `shortName` contains `TVUI.tomorrowGameFragment`'s literal (team abbreviation). Also no game at index < 8 is tomorrow.
  - `TVLeagueRowTests` (hosted, D12): `TVLeagueRow.accessibilityLabel(leagueName: "NBA", gameCount: 1) == "NBA, 1 game"`, and `… 3) == "NBA, 3 games"`.
  - `TVGamesUITests`: the parent's four tests, with these amendments:
    - `testDayButtonsSwitchOnClickNotOnFocus`:
      - focus `"Tomorrow"` with bounded presses (≤ 6 `.up`, then ≤ 3 `.right`, checking `TVUI.focused` after each);
      - assert no element whose label contains `TVUI.tomorrowGameFragment` exists;
      - **and** assert `"Today"` still has the `.isSelected` trait (`value`/`isSelected`);
      - `press(.select)`, then assert that the fragment element appears within ≤ 5 s.
    - `testDownMovesBetweenRowsAndRightWithinARow`: as in the parent; from the first Featured card, the label checks use `hasFocus`, not an assumed index.
    - `testLongPressOnACardOffersFavoriteItems`: as in the parent (`press(.select, forDuration: 1.5)`; a `"★ Favorite "` button appears; `press(.menu)` dismisses it, so that button no longer exists and the card has focus again).
    - `testCardOpensTheGamePage`: as in the parent.
    - Each test attaches its focused-state screenshot.
- [x] **2. Red:**
  - UI `-only-testing:SpotterTVUITests/TVGamesUITests` → **4 failures**: the placeholder has no `Tomorrow` button and no cards. Record the first failing assertion of each.
  - `TVLeagueRowTests` → compile red (`TVLeagueRow` not in scope).
  - `TVDemoFixtureTests` is a **characterization** test and passes already (`PreviewData` is shared). If `liveDemoGameIDIsStable` fails, put the real id in both literals and record it.
- [x] **3. Implement** the views and the membership. `plutil -lint`.
- [x] **4. Green and VERIFY gates.**
  - Unit: **13 functions / 21 executions** (17 + `TVDemoFixtureTests` 2 + `TVLeagueRowTests` 2). The parent says 18; the +3 are D11/D12, and the parent's 18 already included `liveDemoGameIDIsStable`.
  - UI: `TVShellUITests` 2 + `TVGamesUITests` 4 = **6 tests**.
  - §4.2 TV set (72), §4.3 iOS set.
  - `grep -rn 'buttonStyle(.plain)\|refreshable\|ScaledMetric' SpotterTV` → empty.
  - **focusSection branch** *(parent)*: if `press(.down)` doesn't land on the next row's first card, add `.focusSection()` on each `LazyHStack` too, rerun, and record which arrangement passed.
  - **contextMenu branch** *(parent)*: if no menu appears on a `.card` button, keep the menus (they serve VoiceOver), add `Button("Hide League", systemImage: "eye.slash")` to `TVLeagueGamesView`'s header, retarget the test to the fallback buttons, and record it.
  - **FilterChipRow focus VERIFY (slice addition):** if a focused chip's lift is clipped by the shared row's horizontal `ScrollView` (seen in the capture), add `.scrollClipDisabled()` at the TV call site only (not in the shared file). If that isn't enough, write a `TVFilterChipRow` counterpart and drop `FilterChipRow.swift` from `…0104`. Record it.
- [x] **5. Captures** (`--tv`, `-SpotterDemoContent`; read each and write down what it shows and whether a focus highlight is visible):
  - `docs/screenshots/phase-7/7a/games-today.png`;
  - `games-tomorrow.png` (`-SpotterInitialDay tomorrow`);
  - `game-header.png` (`-SpotterOpenGame 401910007`);
  - export the `TVGamesUITests` attachments into `docs/screenshots/phase-7/7a/ui/`.
- [x] **6. Slice gate:** §5 below.
- [x] **7. Commit:**

```bash
git add SpotterTV SpotterTVTests SpotterTVUITests Spotter.xcodeproj docs/screenshots/phase-7/7a AGENTS.md
git commit -m "feat(tv): Games home with focus rows, card focus, day buttons and league list"
```

Decision-log line: the parent's template filled in, plus "`FeedCardLayout` shared (pure); TV views may use the `Game.isLive` view convenience; league-row label pinned by `TVLeagueRowTests`."

---

## 5. Slice 7A exit gate (before handing to the implementation reviewer)

- [x] `scripts/release-check.sh "$(mktemp -d)"` → **15 PASS**, exit 0.
- [x] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → exit 0: unit 13/21, UI 6, 0 skipped (or Task 3 branch B recorded: UI = BLOCKED, named owner checks listed, **not** reported green).
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` → exit 0, package `BASE_PKG`, hosted `BASE_HOSTED`. **Not exit 0 in this environment:** package 657 / hosted 467 (64 suites) are equal to the Task 0 baseline and `TEST SUCCEEDED`, but the script exits 149 because its in-place owner-iPhone mirror cannot install into the Shutdown owner simulator (same at baseline). Reported, not claimed green.
- [x] `scripts/rules-check.sh` → 17 PASS + 1 INFO.
- [x] `swift test --package-path SpotterKit` totals = `BASE_PKG`; `git diff --stat phase-7-tvos -- SpotterKit` empty.
- [x] §4.4 boundary: allowlist only, no untracked files. Shared-file diffs = the 3 `#if os(tvOS)` seams. (checked after the last commit: clean tree, SpotterKit diff empty)
- [x] Agent TV sim restored (appearance dark). No owner simulator or device touched other than `test.sh`'s existing in-place iPhone mirror.
- [x] `AGENTS.md` Status row 7: "In progress (7A done <date>, awaiting implementation review; 7B next)". Decision log and Gotchas from Tasks 1–5 present.
- [x] Handoff note to the orchestrator: test counts, the D-decisions taken, VERIFY branch outcomes (search tab, appearance, focusSection, contextMenu, chip clipping, Task 3 probe), and any BLOCKED item.

---

## 6. Open questions

- **Q1 (reviewer):** accept D1–D14? The material ones are D2 (pass-1 without the plist), D3 (no committed Task 1 capture), D8 (demo hooks deferred) and D10 (share `FeedCardLayout`).
- **Q2 (owner):** do committed TV captures stay full-res 3840×2160 (≈ 5.5 MB each, ≈ 45 MB for 7A), or get downscaled to 1920×1080 (D7)? Default if unanswered: downscale, with full-res kept only in the scratchpad.
- **Q3 (reviewer/owner):** confirm deferring `runPlaybackDemo` and the Multiview demo hooks from Task 4 to Tasks 8/10 (D8). The alternative is adding them now, inert until a presenter exists, which leaves a fake engine running with no UI under `-SpotterPlaybackDemo`.
- **Q4 (owner, carried):** bundle ID `com.emeraldpi.spotter` for `SpotterTV` (parent open question 2) is still marked "pending owner confirmation" in the parent. 7A builds with it. A different ID changes the two `PRODUCT_BUNDLE_IDENTIFIER` lines, `TVBundleTests.identityIsTheAppleTVApp`, `agent-capture.sh --tv`, `release-check` `tv-plist` and `test-tv.sh`.
- **Q5 (reviewer):** `.isLive` convenience in TV views (Task 5). Accept this extension of the Phase 6 T1 Task 9 audit set, or require `isLive(at: now)` with a single `now` per body?
