# Phase 7 Slice 7B — Execution Plan (surface spike, game page, single player)

> **For the coding subagent (`claude-agent/sonnet`):** execute task by task, in order, in worktree `/Users/connor/Documents/GitHub/spotter/.worktrees/phase-7b` (branch `phase-7b`, cut from `phase-7-tvos` at `7c46c3d`, which contains landed 7A). Checkbox steps. **Commit this plan file first** (`docs(phase7): slice 7B execution plan`) once the plan reviewer has accepted it and its amendments are folded into §0; then commit after each task. The orchestrator merges **only** into `phase-7-tvos`, after the implementation review (`openai/gpt-6-luna#max`). Never merge to `main`.

**Parent plan:** `docs/superpowers/plans/2026-11-24-phase-7-tvos.md`, Slice 7B, Tasks 6–8. **Where this file and the parent disagree, this file wins for 7B.** Every disagreement is listed in §2 with its reason. Interfaces copied from the parent are marked *(parent, verbatim)*.
**Spec:** `docs/superpowers/specs/2026-11-23-spotter-tvos-design.md` §7 (and §10 risk 1). **Phase review:** `2026-11-24-phase-7-tvos-REVIEW.md`; findings 2, 4, 5 drive this slice (§3), and 6 and 10 apply in part. **7A precedent:** `2026-11-24-phase-7a-slice.md` §0 (A1–A5) and `2026-11-24-phase-7a-slice-REVIEW.md`.
**Planner:** `claude-agent/opus`. **Plan reviewer:** `openai/gpt-6.2-astra`.

---

## 0. Review amendments

Reviewer `openai/gpt-6.2-astra`: **ACCEPT WITH CHANGES** (`2026-11-24-phase-7b-slice-REVIEW.md`, committed `b741514`). These amendments supersede any conflicting text below.

**Rulings on Q1–Q6**
- **Q1 yes.** One composed TV menu (`StreamRowMenuButtons` + Add), mirrored accessibility actions, adjacent button with the same **row's** closure. The phone menu modifier is not shared. `…0104` goes **72 → 72 → 82 → 90**; `…0133` stays 4. Compare actual path sets, not just totals.
- **Q2 yes.** Assert Search selected **and** the exact prefill on `search-placeholder` (query by identifier across element types). Instrumentation is DEBUG-demo only and is removed in **Task 12** (not Task 14). D11's `.searchable` probe is input for Task 12, not proof of editable Search.
- **Q3 yes.** Only the gated spike test is excluded from the default UI run (`tv-spike: NOT RUN (gated; not green)` + evidence link); never excluded from the explicit spike command. Play/Pause test stays required. Before any expected failure: show the on-screen action works and isolate remote-event non-delivery from handler/ID/focus/query faults. `XCTExpectFailure` scoped to the delivery assertion only; inspect the real xcresult known-issue details; exactly one expected issue, of that reason, in `TVPlayerUITests/testPlayPauseButtonOnTheRemoteToggles()`. Report "18 passed + 1 known issue", never 19 passed. Missing/skip/unrelated/unexpected-pass/unknown/nonzero still fail.
- **Q4 accept as corroboration, with controls.** Use full-res originals; verify dimensions; same centered overlay-free fraction (1600×900 of 3840×2160); fixed pixel format/range; absolute **luma-plane** difference of the two crops. Controls: identical frame vs itself scores 0 (fails `>1`), black fails `YAVG > 24`, two advancing fixture frames pass with the same pipeline. Record both values per runner plus visible pattern displacement. A failed control → diagnose the measurement and rerun; never lower thresholds.
- **Q5 BLOCKED:** commit reproducible evidence on `phase-7b` then stop (runtime block: minimal buildable DEBUG harness, memberships/allowlist, seam, tests, record, images/logs; docs-only block: record alone). No orphan tests, no next task, no merge, no engine/package patch; notify owner. Parent task left unchecked.
- **Q6** chooser-over-player remote test and ID-scoped TV swap dismissal (including stale A after B opens; never the unconditional `.swap` nil setter) → **Task 10** handoff. Task 8 keeps the hosted admission-binding test (same loaded player by identity, no reload, same four tiles, pending addition cleared). Task 10 also requires: Menu dismisses only the innermost chooser, Cancel reachable, background controls/tiles unfocusable, same player active.

**A1 — Spike (Task 6).** In **each** runner check the **current** state (not `contains("playing")`, which matches `failed · … seen: …playing…`), primary role, and no activation error at **both** captures of one continuous foreground launch; compare the actual PID during the simctl interval. Keep retained coordinator, single real surface, active lifecycle updates, ID-scoped teardown; guard cancellation/teardown **before** initiating play as well as after the await. `seen: reconnecting` is a UI observation; if recovery invocation can't be established, report "not verified". No audible-output claim. Credential-free loopback only: the parser accepts **only** the exact fixture (`http://127.0.0.1:8765/live.m3u8`, no userinfo/query/fragment/other port or path), validated **before** adding to launch arguments (runner side) and in the DEBUG parser; foreign hosts, userinfo and token-bearing variants rejected offline; an invalid spike invocation must not fall through into live ESPN startup. Hosted tests offline. No grid/four-tile dependency, packages, dependencies or engine edits. The policy-only `PlaybackAudioSession.swift` hunk, scoped `SHARED_OS_BRANCHES` entry, both platform policy assertions and a disposable negative rules check stay. Exact agent-TV destination, guarded install, nonconcurrent tests, fresh result paths for both runners. Skipped/inaccessible runner, missing crop, unreadable artifact or unconfirmed motion = **unverified, no Task 7**. Repair harness faults and rerun; if unresolved stop with the harness reason. Stop fixture processes on every exit. Write the decision log from observations, including on failure.

**A2 — Row wiring (Task 7).** Prove the **assigned channel** after selecting the non-best row (expose the demo tile's channel name on the Multiview placeholder, DEBUG demo only, like Q2). Exercise **both** placements (adjacent Add and menu Add) on fresh sessions with a fixture whose non-best row name differs from best. Menu assertions: query the presented menu (7A saw cells, not necessarily buttons), distinguish menu Add from the adjacent control, verify the pin/unpin item and Wrong Game, then Menu restores the row. If long-press fails, the adjacent Add does not replace pin/exclude for remote users: provide reachable equivalents and test them, or report the requirement blocked. Task 9 retains the tile UI follow-up.

**A3 — Modal lifetime (Task 8).** The stream-info sheet state/presentation lives on the **stable** `TVPlayerView`, not in the conditional `TVPlayerControls`. Hold the sheet open beyond the fade deadline in the Menu test. Verify: info disappears, same player remains, useful control focus returns, chrome has a fresh quiet window. Don't require AX of the obscured player during the sheet. Reset chrome on actual non-nil control focus changes/interactions, **not** on loss of focus when controls are removed. Gate `.onMoveCommand` to the hidden surface. `PlayerStatusOverlay` failure actions stay reachable. Stable `tv-player` marker present with controls hidden; assert dismissal by its disappearance **and focus restored to the initiating Watch button**; inspect the actual AX tree so the marker identifies one container without erasing or renaming controls. The opener test starts on the game page **without** `-SpotterPlaybackDemo single`. Arrow containment verified shown and hidden. Cover first; only on observed failure a full-screen push in the active stack with tab bar hidden and ID-scoped dismissal (`PlaybackController` is `Identifiable`, not `Hashable`: use an ID route). Root overlay requires prior explicit deviation approval plus focus/AX and live-score-demand exclusion.

**A4 — Ledger.** From 7A's 13 functions / 21 executions: Task 6 → **17 / 25**; Task 7 (2 fixture + 3 row + 1 request = 6 functions) → **23 / 31**; Task 8 (+3) → **26 / 34**. These are minima; update identities from the actual inventory and count every parameter execution. UI 6 → 11 → 19 (18 passed + 1 known issue if that branch triggers). Isolate characterization/behavioral reds from compile reds, name assertions. Fresh nonexistent result path per invocation (under a fresh `mktemp -d`). Exercise zero-match through the failing gate. Compare 7A base by **ancestry** (`git merge-base --is-ancestor`), not HEAD equality. Run clean-tree after the task commit. Update parent checkboxes as tasks land. Do not mark 7B landed/7C next until implementation review and integration. Wherever the body says 22/30, 25/33 or 17/25 UI baselines, these counts win.

**A5 — Normal-path gate.** Task 12 / 7D must: add the loopback playlist through Sources, reopen on the **same installation**, edit the real Search field, select exact `Loopback Sports HD`, observe the advancing pattern in the normal player, Menu back to that result; production source loading, `requiresValidation: true`, real `PlaybackDriver`, schedule offline. Neither the bypass spike, fake-engine demos nor D11 discharges it. `SpotterKit` unchanged; TV installs/captures agent-only.

---

## 1. Worktree state (read-only probes, 2026-11-24)

| Probe | Result | Consequence |
|---|---|---|
| HEAD / status | `7c46c3d`, clean, branch `phase-7b` | baseline |
| `…0104` (Spotter → SpotterTV) | 75 entries, **72 `.swift`** + 3 resources | 7A inventory confirmed. 7B grows it to 82 (Task 7) and 90 (Task 8) (§4.2) |
| `…0133` (SpotterTests → SpotterTVTests) | 4 `.swift` (`PrivacyManifestTests`, `FakePlaybackEngine`, `FakePlaybackRuntime`, `PlaybackAppFixtures`) | 7B adds **none**. `PlaybackAudioSessionPolicyTests` is iOS-only |
| `SHARED_OS_BRANCHES` (rules-check) | `MultiviewViewport`, `FakePlaybackRuntime`, `PlaybackAppFixtures` | Task 6 adds `Spotter/App/Playback/PlaybackAudioSession.swift` |
| `DEMO_PATTERN` (release-check) | already contains `SpotterSurfaceSpike`, `SpotterSurfaceSpikeTiles`, `TVSurfaceSpike` | no release-check edit in 7B. `tv-demo-strings` must stay PASS |
| `DEVELOPMENT_ASSET_PATHS` | `"\"Spotter/Preview Content\""` on all four configs (2 iOS, 2 TV) | Task 6 changes the **two SpotterTV** lines only |
| `test-tv.sh` | fails on **any** skip; required identities: 13 unit functions (21 executions), 6 UI | a gated, skipping spike class would fail the default gate. See D3 |
| `PlaybackAudioSession.activate()` | `setCategory(.playback, mode: .moviePlayback, policy: .default, options: [])` | the seam line for Task 6 |
| `PlayerPresentation.binding` | ID-captured, nil → `closeSingle(id:)` | shared as is (Task 8) |
| `MultiviewPresentation.swap` | **not** ID-scoped (`clearSwapRequest()`) | shared in Task 8 only because the file also holds `admission`. TV must **not** use `.swap` (handoff to Task 10, review 5) |
| `PlayerControls` / `PlayerView` | `.sheet` for stream info, `statusBarHidden`, tap toggles | not shared (parent plan-time facts). `TVPlayer*` counterparts |
| `PlayerFailureView` | already shows "Retry" and "Try next stream" on failure | D6: the controls' Try next is hidden while `.failed` |
| `StreamRowMenuButtons` | pin/unpin and Wrong Game only. The phone's add is a separate button | D1 (menu composition) |
| `PlaybackCoordinator.preview(scenario:)` | fake engines, `requiresValidation: false`, no-op runtime | TV demo seeds (Task 8) use it unchanged |
| `TVRootView` | no cover, no sheet, no `runPlaybackDemo` (7A D8) | Task 8 adds the cover and the **single-player** demo seed only |
| `Phase5PreviewData.availableSourceIDs(playbackDemoActive:)` | demo sources A/B, plus `PlaybackPreviewData.source` when a playback demo is active | game-page Watch/rows play through fake engines in demo mode |
| `PreviewData.demoSourceA/B` | `id: .new()` (random per process) | no channel or source UUID may appear in a UI-test literal. Use row indexes (D2) |
| `ffmpeg`, `python3`, `idb` | `/opt/homebrew/bin` | loopback fixture plus image checks (Task 6) |
| `find Spotter -name '*.swift' \| wc -l` | 175 | iOS set check (§4.3). 7B adds no `Spotter/` file |

---

## 2. Deltas from the parent plan (reviewer: accept or reject each)

- **D0 Branch/worktree.** Commits go on `phase-7b` in `.worktrees/phase-7b` (7A D1 precedent), not on `phase-7-tvos`.
- **D1 Stream-row menu composition (review 6).** Spec §6 reads "context menu = pin/exclude/+, add-to-multiview as a focusable row button alongside the menu". The phone menu (`StreamRowMenuButtons`) has no add item. The parent's "the same `onAddToMultiview` as the menu's add path" therefore points at a path that does not exist. Resolution: `TVStreamRow` composes **one** menu, `.contextMenu { StreamRowMenuButtons(…); Button("Add to Multiview", systemImage: "plus.rectangle.on.rectangle", action: onAddToMultiview) }`, and mirrors the same content in `.accessibilityActions`. The adjacent focusable button calls the **same** closure. `StreamRowMenu.swift` (the phone modifier) is **not** shared: applying it as well would make a second menu. Share count: 10 Streams files, not the parent's 11. **Q1** if the owner reads the spec otherwise; then the menu keeps only pin/Wrong Game, `StreamRowMenu` is shared, and the count is 11.
- **D2 Row identifiers.** Demo source IDs are random per launch, so tests address rows by position: play button `stream-row.<kind.rawValue>.<index>`, add button `stream-add.<kind.rawValue>.<index>`, the index being the position within the displayed list (National before Local under Broadcast, counted across both). Identifiers aren't visible. "Non-best row" = index 1 of a kind whose list has ≥ 2 rows. A hosted characterization pins that this kind and count exist for `401910007` (Task 7).
- **D3 Gated tests and `test-tv.sh` (review 2 and 10).** `TVSpikeUITests` skips without `SPOTTER_SPIKE_URL`. `test-tv.sh` (correctly) fails on any skip. Fix: the default UI run passes `-skip-testing:SpotterTVUITests/TVSpikeUITests` and prints `tv-spike: NOT RUN (gated loopback; evidence in docs/superpowers/verification/2026-11-24-phase-7-surface-spike.md; not green)`. The spike is run by hand per Task 6 Step 6. Its pass/fail is recorded in the spike record, never in the `tv-ui` line. Required-identity checks stay exact for everything that does run.
- **D4 Spike video-region check is measured, not only eyeballed (review 2).** The status overlay is pinned to the top-leading corner. Both screenshots of each runner are center-cropped to 1600×900 of the 3840×2160 TVOut frame (`sips --cropToHeightWidth 900 1600`), which excludes the overlay and all chrome. Then, with the build-machine `ffmpeg` (never committed):
  - **non-black:** `signalstats` `YAVG` of each crop > 24;
  - **advancing:** `blend=all_mode=difference` of the two crops, then `signalstats` `YAVG` > 1.
  The images are also read by eye: the moving `testsrc2` pattern must be visible. Numbers and eye check both go in the record.
- **D5 Spike liveness while measuring.** Between the two `simctl` screenshots, `xcrun simctl spawn 8D12AB7B-BBAA-418F-BE22-3F2A0879688C launchctl list | grep 'UIKitApplication:com.emeraldpi.spotter'` must show the PID that `simctl launch` printed. Foreground is evidenced by the spike overlay itself appearing in both screenshots (only the foreground app's UI is on TVOut). There is no post-teardown `launchctl` grep.
- **D6 "Try next stream" placement.** On failure, the parent's player control would duplicate `PlayerFailureView`'s button (two focusable elements with one label, which makes UI queries ambiguous). The TV control is shown when `controller.hasNextStream && controller.status != .failed`. On failure, the overlay owns Retry/Try next. New placement, existing string (parent Copy rule).
- **D7 Hidden controls are removed, not faded.** On tvOS an `opacity(0)` button stays focusable. `TVPlayerControls` is rendered only while `showsControls`. While hidden, the player root is `.focusable(true)` and the only focus target, so Select, arrows and Play/Pause reach it.
- **D8 Chrome reset on control-focus movement (review 5).** `TVPlayerControls` takes a `FocusState<TVPlayerControls.Control?>.Binding`, and `TVPlayerView` calls `chrome.interact()` in `.onChange(of: focusedControl)`. The stream-info sheet's `onDismiss` calls `chrome.interact()` too. The parent's `.onMoveCommand` remains for the hidden state only.
- **D9 Dismissal oracle (review 5).** The player root carries `.accessibilityIdentifier("tv-player")`, present whether or not the controls are shown. "Dismissed" means that element is gone; "Close player" disappearing alone is not dismissal (it also happens on the 4 s fade). "Returned to the opener" means the focused element after Menu is the element that opened the player (`Watch, …` on the game page).
- **D10 Search handoff oracle before Task 12.** The Search tab is still `TVPendingTabView` in 7B, so the parent's test can only assert the tab is selected. Slice addition: the **Search** placeholder gets `.accessibilityIdentifier("search-placeholder")` and `.accessibilityValue(searchNavigation.query)`. These are non-visible, add no copy, and go away with the placeholder in Task 14. With them the UI test can assert the prefilled query actually arrived. **Q2**: the alternative is to accept "tab selected" only.
- **D11 `.searchable` VERIFY is a record-only probe (spec §11; review 4).** The joined loopback Search → player flow belongs to Task 12 (7D). 7B records what Task 12 will meet:
  - on a **disposable copy** (7A D4 recipe), replace the Search placeholder with `NavigationStack { List { }.searchable(text: <binding to searchNavigation.query>) }`;
  - build it, install it through the guarded path (§4.5) and launch it with `-SpotterDemoContent -SpotterInitialTab search -SpotterPhase5Demo search`;
  - capture into the scratchpad and record whether the field shows the prefilled text and whether the keyboard auto-raises.
  Nothing is committed but the finding (slice handoff plus a Gotcha line).
- **D12 Playback demo seeds (7A A5).** Task 8 adds TV `runPlaybackDemo()` with **only** the `InitialPlaybackArgument` branch (`single|reconnecting|error|connection-limit|replacement`), mirroring `RootTabView.runPlaybackDemo`'s single-player part. Multiview tile seeds wait for Task 9 and chooser/swap demos for Task 10. Under `-SpotterMultiviewDemo` in 7B the TV root does nothing (no unpresentable state).
- **D13 Chooser-over-player UI test deferred to Task 10.** The chooser sheet (`TVReplacementChooser`) and four-tile seeding land in 7C. 7B proves the **binding** contract in a hosted test (`menuOnTheChooserOverThePlayerCancelsOnlyTheAddition`). Task 10 owns the remote test (Menu on the chooser → the same controller keeps playing; Cancel reachable; tiles unreachable) and the ID-scoped TV swap dismissal. Recorded in the handoff.
- **D14 Measured counts.** Every expected count below is **functions / executions** (unit) or **tests** (UI), measured against Task 0. The iOS hosted total rises by exactly **+1** (`PlaybackAudioSessionPolicyTests`), and the package total is unchanged.

---

## 3. Review findings applying to 7B, and how they are discharged

| Finding | 7B obligation | Where |
|---|---|---|
| 2 (spike gate) | One real `PlaybackSurface`, no grid dependency. Credential-free loopback fixture in launch args only. Two runners (XCUITest + `simctl`), each with two captures from **one** running process. Measured changing, non-black **video region** (D4). Liveness while measuring (D5). `audioSessionMessage == nil` ≠ audible audio. Whether recovery ran is recorded. One retained coordinator; disappear/exit/background stop or suspend it; nothing starts after teardown. No advancing video by either runner → **BLOCKED**, no Task 7. Harness faults are distinguished from engine faults. No prewritten pass text. | Task 6 |
| 4 (joined loopback flow) | 7B **does not** discharge it (Sources and Search screens are 7D). 7B keeps hosted tests offline, keeps `requiresValidation: true` and the real `PlaybackDriver` in the live TV app, and records the `.searchable` probe (D11) for Task 12. Spike runs with `requiresValidation: false` and say so in the record; they are not evidence for the validation path. | Tasks 6, 7, handoff |
| 5 (Menu/cover contract) | Specified cover first, then the design's pushed fallback. A root overlay only with an explicit approved deviation plus focus/AX/polling exclusion. UI tests cover Menu from stream info → player, player → focused opener, and arrows never reaching the tabs. Chooser → Task 10 (D13). Chrome is revealed and reset on real control-focus moves and on sheet return (D8). Play/Pause failure stays a named, failing-visible owner item, never a deleted test. | Task 8 |
| 6 (menus, partial) | One composed stream-row menu plus an adjacent button with the same row's add action; a non-best row is tested (D1, D2). | Task 7 |
| 10 (bookkeeping) | Behavioral reds name their assertion; compile reds are labeled compile reds; functions and executions are counted separately; zero, skipped or unavailable is never PASS. | every task |

---

## 4. Conventions carried from 7A

### 4.1 Commands

```bash
cd /Users/connor/Documents/GitHub/spotter/.worktrees/phase-7b
TV_UDID=8D12AB7B-BBAA-418F-BE22-3F2A0879688C
TV_DEST="platform=tvOS Simulator,id=$TV_UDID"
D=$(mktemp -d "${TMPDIR:-/tmp}/spotter-7b.XXXXXX")
# TV unit (fresh -resultBundlePath for EVERY invocation, red or green)
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTV -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$D/r-$(date +%s).xcresult" -only-testing:SpotterTVTests/<Suite>
# TV UI
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTVUI -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$D/r-$(date +%s).xcresult" -only-testing:SpotterTVUITests/<Class>
# Counts: summary (JSON by default, no --format) and per-case tests output
xcrun xcresulttool get test-results summary --path <bundle>
xcrun xcresulttool get test-results tests --path <bundle>
# Full gates
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh     # iOS; exits 149 when the owner iPhone sim is Shutdown (Gotcha): compare counts
scripts/rules-check.sh                                 # 17 PASS + 1 INFO
scripts/release-check.sh "$(mktemp -d)"                # 15 PASS
```

- Never use `name=`, `booted`, or any UDID other than the agent TV (TV) or `0F9489BB-…` (iPhone, only via `test.sh`). Never install a TV build anywhere else. Never touch `F282C27C-…`, `5CA7633F-…` or any owner device.
- Fail closed (7A A2): build/test failure, missing or unreadable bundle, zero executions, any unexpected skip, or a missing required case → FAIL. Exercise a zero-match filter once in the slice (`-only-testing:SpotterTVTests/NoSuchSuite`, must not be reported as a pass).

### 4.2 TV shared-set check (three-way, 7A A1)

**approved inventory (below) → pbxproj `…0104` list → compiled `SpotterTV.SwiftFileList`.** Unescape `\ ` to space in file-list entries. Use the literal prefixes `$PWD/Spotter/` and `$PWD/SpotterTV/` (the trailing slash keeps `Spotter/` from matching `SpotterTV/`). Use a scratchpad `python3 -I` helper; it is not committed. Also check that TV-owned files `$PWD/SpotterTV/**.swift` in the file list equal `find SpotterTV -name '*.swift'`.

| After | `.swift` in `…0104` | Added (relative to `Spotter/`) |
|---|---|---|
| 7A | 72 | — |
| Task 6 | 72 | none (`PlaybackAudioSession.swift` is already shared; only its content changes) |
| Task 7 | **82** | `Features/Streams/StreamKindSelection.swift`, `StreamsStatus.swift`, `SearchPrefill.swift`, `GamePlaybackEntry.swift`, `StreamRowMenuItems.swift`, `StreamRowMenuButtons.swift`, `QualityBadge.swift`, `AlsoInTags.swift`, `ChannelLogoView.swift`, `WatchButton.swift` (D1: **not** `StreamRowMenu.swift`) |
| Task 8 | **90** | `Features/Player/PlayerPresentation.swift`, `PlayerStatusOverlay.swift`, `PlayerFailureView.swift`, `AudioSessionNotice.swift`, `StreamInfoRows.swift`, `PlayerControlButton.swift`, `Features/Multiview/MultiviewPresentation.swift`, `MultiviewPickerRoute.swift` |

`…0133` stays at 4. Resources: unchanged (3). The JSON fixtures are present in Debug and absent in Release.

### 4.3 iOS set check (after any pbxproj edit)

The iOS `Spotter.SwiftFileList` (unescaped, `$PWD/Spotter/` prefix) equals `find "$PWD/Spotter" -name '*.swift'` (175). No `$PWD/SpotterTV` or `$PWD/SpotterTVTests` path appears in any iOS file list, and the iOS `SpotterTests.SwiftFileList` contains `$PWD/SpotterTests/PlaybackAudioSessionPolicyTests.swift` after Task 6.

### 4.4 Boundary check (after every commit; mandatory at the slice gate)

```bash
git status --porcelain                        # empty (catches untracked files)
git diff --name-only phase-7-tvos...HEAD      # ⊆ allowlist
git diff --stat phase-7-tvos -- SpotterKit    # empty
```

**Allowlist:**
- `Spotter.xcodeproj/project.pbxproj`;
- `SpotterTV/**`, `SpotterTVTests/**`, `SpotterTVUITests/**`;
- `Spotter/App/Playback/PlaybackAudioSession.swift` (seam), `SpotterTests/PlaybackAudioSessionPolicyTests.swift` (new);
- `scripts/test-tv.sh`, `scripts/rules-check.sh`;
- `docs/screenshots/phase-7/7b/**`, `docs/superpowers/**`, `AGENTS.md`.

Inspect every shared-file hunk by eye. `PlaybackAudioSession.swift` gets exactly the static policy plus the one `policy:` argument change, nothing else.

### 4.5 Direct-install guard (7A A4)

Applies to every `simctl install/launch` outside `agent-capture.sh --tv`: the Task 6 second runner and the D11 probe. Before touching the device, check all of:
- the literal UDID `8D12AB7B-BBAA-418F-BE22-3F2A0879688C`;
- product `SpotterTV.app`;
- `CFBundleIdentifier == com.emeraldpi.spotter`;
- `DTPlatformName == appletvsimulator`;
- the UDID under a `tvOS-` runtime in `simctl list devices -j`;
- state `Booted`.

Any failure → stop, touch nothing. Captures from this path are labeled **in-process runner evidence**, not clean-install captures.

### 4.6 Captures

`SPOTTER_APP=<Debug SpotterTV.app> scripts/agent-capture.sh <out.png> --tv [--wait s] -- <args>` only (clean install). Inspect the full-res original (`$TMPDIR/spotter-tv-fullres`) before trusting the committed 1920×1080 copy. Exported XCUITest attachments are downscaled with `sips -Z 1920` and labeled resized in the record. Restore the agent TV sim (dark) at the end; `simctl ui appearance` is unsupported on tvOS, so there is nothing else to restore.

---

## Task 0: Baseline (no commit)

- [ ] `git status` clean at `7c46c3d` (plus the committed plan).
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → unit **13 / 21**, UI **6**, exit 0.
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` → record `BASE_PKG` (7A: 657) and `BASE_HOSTED` (7A: 467). Exit 149 with `TEST SUCCEEDED` is the known owner-sim state: record it, don't call it green.
- [ ] `scripts/rules-check.sh` 17 PASS + 1 INFO; `scripts/release-check.sh "$(mktemp -d)"` 15 PASS.
- [ ] Any other failure → **stop and report**. 7B doesn't start on a red baseline.

---

## Task 6: `AetherPlayerSurface` single-surface spike (STOP gate) and the audio-session policy seam

**Files**
- Modify `Spotter/App/Playback/PlaybackAudioSession.swift` (shared seam).
- Create `SpotterTests/PlaybackAudioSessionPolicyTests.swift` (iOS only).
- Create `SpotterTVTests/TVAudioSessionPolicyTests.swift` and `SpotterTVTests/TVSurfaceSpikeArgumentTests.swift`.
- Create `SpotterTV/Preview Content/TVSurfaceSpikeArgument.swift` and `SpotterTV/Preview Content/TVSurfaceSpikeView.swift`, both **entirely** inside `#if DEBUG`.
- Create `SpotterTVUITests/TVSpikeUITests.swift`.
- Modify:
  - `SpotterTV/App/SpotterTVApp.swift` (the DEBUG spike branch);
  - the pbxproj: the two **SpotterTV** `DEVELOPMENT_ASSET_PATHS = "\"Spotter/Preview Content\" \"SpotterTV/Preview Content\""`, and the iOS lines unchanged;
  - `scripts/rules-check.sh` (`SHARED_OS_BRANCHES` += `Spotter/App/Playback/PlaybackAudioSession.swift`);
  - `scripts/test-tv.sh` (D3 skip and `tv-spike` line, plus the new required unit identities);
  - `AGENTS.md`.
- Create `docs/superpowers/verification/2026-11-24-phase-7-surface-spike.md` and `docs/screenshots/phase-7/7b/spike/`.

**Interfaces**

*Consumes (parent, verbatim, minus `MultiviewGridLayout`/`multiview.tiles`/`addToMultiview`/`stopAllTiles` — single surface only):* `PlaybackCoordinator(runtime: PlaybackRuntime.live(), requiresValidation: false)`, `start()`, `restrictSources(to:)`, `applyContext(selectedTab:scenePhase:visibleLimit:)`, `play(_:)`, `singlePlayer`, `closeSingle(id:)`, `audioSessionMessage`, `PlaybackController.status`/`activeRole`, `PlaybackSurface(controller:)`, `PlaybackPreviewData.source`, `Channel(id:sourceID:name:normalizedName:quality:streamURL:)`, `PlaybackCandidate(channel:sourceName:)`, `PlaybackQueue(candidates:selected:)`, `PlaybackRequest(game:kind:queue:)`, `MultiviewViewport.televisionLimit`.

*Produces:*

```swift
// PlaybackAudioSession (actor) — (parent, verbatim)
/// AetherEngine docs/api.md "The audio session" (#116): tvOS declares `.longFormAudio`, iOS `.default`.
static let routeSharingPolicy: AVAudioSession.RouteSharingPolicy = {
    #if os(tvOS)
    .longFormAudio
    #else
    .default
    #endif
}()
// activate(): `policy: Self.routeSharingPolicy`; no other line changes.
```

```swift
#if DEBUG
/// `-SpotterSurfaceSpike <http/https URL>`: DEBUG-only real-engine loopback harness. No demo flag needed.
enum TVSurfaceSpikeArgument {
    struct Value: Equatable { let url: URL }
    static var value: Value? { parse(ProcessInfo.processInfo.arguments) }
    static func parse(_ args: [String]) -> Value?   // nil for a missing value, a non-http(s) scheme, or no host
}
#endif
```

`struct TVSurfaceSpikeView: View { let url: URL }` (DEBUG, single surface):
- `@State private var coordinator: PlaybackCoordinator?`. It is created **once** in `.task` (guarded `if coordinator == nil`), and retained for the view's lifetime.
- `.task` does, in order: `start()`; `restrictSources(to: [PlaybackPreviewData.source])`; `applyContext(selectedTab: .games, scenePhase: scenePhase, visibleLimit: MultiviewViewport.televisionLimit)`; then `await play(…)` of one one-candidate request on the channel with key `spike-0`, name `"Spike 0"`, source `PlaybackPreviewData.source`, `streamURL: url`, `game: nil`, `kind: .name`. After the await, `if Task.isCancelled || tornDown { closeSingle(id:) }`, so nothing starts after teardown.
- `.onChange(of: scenePhase)` re-applies the context, so background suspends through the coordinator's existing rules.
- `.onDisappear` and `.onExitCommand` both set `tornDown = true` and `closeSingle(id:)` the presented controller.
- It renders `PlaybackSurface(controller:)` full-screen (`.ignoresSafeArea()`). The overlay is **top-leading** (D4): `Text` with `.accessibilityIdentifier("spike-status-0")`, reading `"<status> · <role> · audio <ok|failed> · seen: <comma list of distinct statuses so far>"`. The `seen` list is how the record tells whether `.reconnecting` (live recovery) ever happened.
- `SpotterTVApp.body`, under `#if DEBUG`: `if let spike = TVSurfaceSpikeArgument.value { TVSurfaceSpikeView(url: spike.url) } else { <existing tree> }`. The existing `.task` start sequence belongs to the existing tree only, so it is skipped for the spike. The init path is unchanged; the live root coordinator is constructed but never started.

**Steps**
- [x] **1. Read the engine docs** (`"$D/SourcePackages/checkouts/AetherEngine/docs/api.md"`, after any build into `$D`): "Constructing and binding" (notes 1 and 2), "The audio session", "Stop every engine before you let go of it". Note every tvOS host requirement for `AetherPlayerSurface`. Any requirement the app layer can't meet → **STOP** (spec §10 risk 1): spike record with BLOCKED, report to the owner, no Task 7.
- [x] **2. Write the tests.**
  - iOS `PlaybackAudioSessionPolicyTests.iOSKeepsTheDefaultPolicy` (`routeSharingPolicy == .default`).
  - TV `TVAudioSessionPolicyTests.tvDeclaresLongFormAudioLikeTheEngine` (`== .longFormAudio`).
  - TV `TVSurfaceSpikeArgumentTests`:
    - `parsesURL` (`["-SpotterSurfaceSpike", "http://127.0.0.1:8765/live.m3u8"]` gives that URL);
    - `rejectsNonHTTPURLsAndMissingURL` (`file:///tmp/x`, a flag with no value, and the flag absent each give nil);
    - `needsNoDemoContentFlag` (parses without `-SpotterDemoContent`).
- [x] **3. Red (compile reds, named as such).**
  - iOS: `xcodebuild test -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' … -only-testing:SpotterTests/PlaybackAudioSessionPolicyTests` → compile error, `routeSharingPolicy` not a member.
  - TV: `-only-testing:SpotterTVTests/TVAudioSessionPolicyTests -only-testing:SpotterTVTests/TVSurfaceSpikeArgumentTests` → compile error (`routeSharingPolicy`, `TVSurfaceSpikeArgument` not in scope).
- [x] **4. Implement** the seam, the parser, the view, the App branch, the asset paths and the script edits.
  - D3 in `test-tv.sh`: the UI `xcodebuild test` call gets `-skip-testing:SpotterTVUITests/TVSpikeUITests`; after `tv-ui:` it prints the `tv-spike: NOT RUN …` line; and `TV_UNIT_REQUIRED` += the four new identities (`TVAudioSessionPolicyTests/tvDeclaresLongFormAudioLikeTheEngine()=1`, the three `TVSurfaceSpikeArgumentTests/…()=1`).
  - `plutil -lint` the pbxproj.
  - Green, focused: iOS 1/1; TV 4/4.
  - Full gates:
    - `scripts/test-tv.sh` → unit **17 / 25**, UI **6** (spike not run, line printed), exit 0;
    - `scripts/test.sh` → package `BASE_PKG`, hosted `BASE_HOSTED + 1`;
    - `scripts/rules-check.sh` 17 PASS + 1 INFO;
    - §4.2 (72), §4.3.
  - `git diff Spotter/` shows only the seam. Also a negative check on a disposable copy: removing the new `SHARED_OS_BRANCHES` entry in the copy makes the copy's `rules-check.sh` FAIL `shared-os-branches`.
- [x] **5. Loopback fixture** (build machine only; scratch dir, never committed; both jobs in the shell tool's background mode):

  ```bash
  S=$(mktemp -d "${TMPDIR:-/tmp}/spotter-spike.XXXXXX")
  ffmpeg -hide_banner -loglevel error -re -f lavfi -i testsrc2=size=1920x1080:rate=30 \
    -f lavfi -i sine=frequency=440:sample_rate=48000 -c:v libx264 -preset veryfast -tune zerolatency -g 60 \
    -pix_fmt yuv420p -c:a aac -b:a 128k -f hls -hls_time 2 -hls_list_size 6 -hls_flags delete_segments "$S/live.m3u8"
  python3 -m http.server 8765 --bind 127.0.0.1 --directory "$S"
  ```

  Check: `curl -sf http://127.0.0.1:8765/live.m3u8 | head -1` prints `#EXTM3U`, and a second fetch ≥ 4 s later lists a higher `#EXT-X-MEDIA-SEQUENCE` (the feed is live and advancing). A fixture failure here is a **harness** fault: fix it, don't start the spike.
- [x] **6. Run both runners against the same fixture.**
  - **Runner A (XCUITest)** `TVSpikeUITests.testLoopbackStreamPlaysWithAudio`:
    - `XCTSkip` unless `ProcessInfo.processInfo.environment["SPOTTER_SPIKE_URL"]` is set;
    - raw `XCUIApplication()` with `launchArguments = ["-SpotterSurfaceSpike", url]`, no demo flag;
    - within 20 s, `staticTexts["spike-status-0"].label` contains `"playing"`, `"primary"` and `"audio ok"`;
    - then two attachments, `spike-a-1` and `spike-a-2`, 2 s apart, from the **same** launch.
    - Command: `TEST_RUNNER_SPOTTER_SPIKE_URL=http://127.0.0.1:8765/live.m3u8 xcodebuild test -scheme SpotterTVUI … -only-testing:SpotterTVUITests/TVSpikeUITests` (inline prefix, never exported). Expected result: **1 passed, 0 skipped**. A skip here means the variable didn't reach the runner: a harness fault.
    - Export the attachments to `docs/screenshots/phase-7/7b/spike/` (resized copies, labeled).
  - **Runner B (`simctl`, no XCTest):**
    - §4.5 guard on the Debug app from the same `$D`;
    - `xcrun simctl terminate $TV_UDID com.emeraldpi.spotter || true`, then `simctl install $TV_UDID <app>`, then `simctl launch $TV_UDID com.emeraldpi.spotter -SpotterSurfaceSpike http://127.0.0.1:8765/live.m3u8` (record the PID);
    - wait 20 s, `simctl io $TV_UDID screenshot <scratch>/spike-b-1.png`;
    - the D5 liveness check (same PID);
    - wait 2 s, `spike-b-2.png`;
    - then `simctl terminate`.
    - If `screenshot` errors for the display, list outputs with `simctl io $TV_UDID enumerate` and pass `--display=<TVOut name>`; an inaccessible display is a **harness** fault.
  - **Acceptance, recorded per runner:**
    - (i) the status is `playing` · `primary` (A by assertion, B read off both screenshots);
    - (ii) the D4 crop metrics are non-black and advancing, and the moving pattern is visible by eye in both pairs;
    - (iii) B is alive while measured (D5).
    - Separately, `audio ok` means "no activation error reported", **not** "audible AAC/HDMI audio". Audible audio is an owner hardware item. Record whether `seen` ever contained `reconnecting` (expected: no; live recovery not exercised).
- [x] **7. Decide.**
  - **STOP** if either runner fails acceptance because of the surface or the engine: black or frozen video region while the status says playing, an `AetherPlayerSurface` crash, a load failure on this H.264/AAC HLS, or an audio activation failure under `.longFormAudio`. Then: write the spike record with the logs, metrics and images, mark it **BLOCKED**, commit only the record plus the seam/tests (`test(tv): AetherPlayerSurface tvOS spike — BLOCKED`), report to the orchestrator/owner, and do **not** start Task 7.
  - **Harness or app-layer faults** (fixture, display access, ATS, a harness bug) are fixed here and both runners are rerun. The record lists every rerun and why.
  - If both runners **pass**, write the record:
    - the commands;
    - the docs notes from Step 1;
    - the status strings;
    - the D4 numbers and image descriptions for both runners;
    - the D5 PID evidence;
    - the audio and recovery caveats;
    - "`requiresValidation: false` — not evidence for the validation path (review 4; Task 12)";
    - the verdict line `PASS: Phase 7 continues`, written only after the evidence above exists.
  - No prewritten pass log or commit message in either case.
  - Stop both background jobs and delete `$S`.
- [x] **8. Commit** (pass path; message chosen after the verdict):

  ```bash
  git add Spotter/App/Playback/PlaybackAudioSession.swift SpotterTests/PlaybackAudioSessionPolicyTests.swift \
    SpotterTV SpotterTVTests SpotterTVUITests Spotter.xcodeproj scripts/rules-check.sh scripts/test-tv.sh \
    docs/superpowers/verification/2026-11-24-phase-7-surface-spike.md docs/screenshots/phase-7/7b/spike AGENTS.md \
    docs/superpowers/plans/2026-11-24-phase-7b-slice.md
  git commit -m "test(tv): AetherPlayerSurface single-surface spike on the agent TV and long-form audio policy"
  ```

  Then run §4.4.

  Decision-log line (filled from evidence):
  - "Phase 7 Task 6: the single-surface spike <passed | was BLOCKED: …> on the agent TV sim. A loopback H.264/AAC HLS stream (ffmpeg + http.server, agent-only, never committed) went through the real coordinator (`requiresValidation: false`), runtime, engine and `AetherPlayerSurface` via DEBUG `-SpotterSurfaceSpike <url>` (`SpotterTV/Preview Content`, absent from Release per `tv-demo-strings`), under both runners: XCUITest and `simctl`, with a measured advancing center crop.
  - Per AetherEngine docs/api.md #116, `PlaybackAudioSession.routeSharingPolicy` is `.longFormAudio` on tvOS and `.default` on iOS (shared seam, allowlisted). 'audio ok' = no activation error; audible output is unverified. Live recovery was not exercised. The idle timer is unchanged."

  Gotcha: "`test-tv.sh` skips the gated `TVSpikeUITests` and prints `tv-spike: NOT RUN`; run it by hand with `TEST_RUNNER_SPOTTER_SPIKE_URL`."

---

## Task 7: Game page (Watch initial focus, click-to-select kinds, stream rows, Search handoff)

**Files**
- Modify `SpotterTV/Features/Games/TVGameDetailView.swift` and `SpotterTV/App/TVRootView.swift` (D10: the Search placeholder's identifier and value only).
- Create `SpotterTV/Features/Streams/TVGameStreamsSection.swift`, `TVStreamRow.swift`, `TVStreamsStatusView.swift`.
- Share (`…0104`): the 10 files in §4.2 (82).
- Create `SpotterTVTests/TVStreamRowTests.swift` and `SpotterTVTests/TVGameStreamsTests.swift`. Modify `SpotterTVTests/TVDemoFixtureTests.swift`.
- Create `SpotterTVUITests/TVGamePageUITests.swift`. Modify `SpotterTVUITests/TVUI.swift` (`noMatchGameID`, `multiRowKind`).
- Modify `scripts/test-tv.sh` (required identities) and `AGENTS.md`.

**Interfaces**

*Consumes (parent, verbatim, minus `.streamRowMenu`):* `MatchStore.matches(for:)`, `isPending(gameID:currentContentRevision:)`, `StreamsStatus.resolve(hasSources:hasEnabledSources:isPending:matches:)`, `StreamKindSelection.displayed(chosen:matches:)`/`.title(for:)`/`.emptyMessage(for:)`, `GameMatches.best/list(_:)/national/local`, `NetworkResolver().networks(for:)`, `GamePlaybackEntry.watch(game:matches:)/play(game:match:matches:)/add(game:match:matches:)`, `WatchButton(match:action:)`, `StreamRowMenuButtons(match:gameID:networks:)`, `ChannelLogoView(url:)`, `QualityBadge(quality:)`, `AlsoInTags(kinds:)`, `SearchPrefill.query(for:)`, `\.openSearch`, `\.openTab`, `InitialStreamKindArgument.value`, `coordinator.play(_:)`, `addToMultiview(_:)`, `TVChoiceButtons`, `TVSourcesBanner`.

*Produces:*
- `struct TVGameStreamsSection: View { let game: Game; @Binding var chosen: MatchKind?; var watchFocus: FocusState<Bool>.Binding }`. It has the same status resolution and play/add routing as `GameStreamsSection`:
  - `WatchButton(match: best) { … play(watch) }.focused(watchFocus)`;
  - `TVChoiceButtons(title: "Stream type", options: MatchKind.allCases, label: { "\(StreamKindSelection.title(for: $0)) · \(matches.list($0).count)" }, selection: Binding(get: { displayed }, set: { chosen = $0 }))` *(parent)*;
  - under `.broadcast`: "National" and "Local" headers (`.isHeader`) over `TVStreamRow`s, else one list;
  - the empty message; everything else via `TVStreamsStatusView`.
  - Row closures capture **that row's** `match`: play → `GamePlaybackEntry.play`, add → `GamePlaybackEntry.add` then `coordinator.addToMultiview`.
- `struct TVStreamRow: View { let match: StreamMatch; let gameID: String; let networks: [NetworkRef]; let index: Int; let onPlay: () -> Void; let onAddToMultiview: () -> Void }`. It is an `HStack`, `.focusSection()`, of:
  - the play `Button(action: onPlay)` with `.buttonStyle(.card)`, the label content of `StreamRow` (logo, name, quality, pin glyph, secondary line, also-in tags), `.accessibilityElement(children: .ignore)`, `.accessibilityLabel(Self.accessibilityText(for: match))`, `.accessibilityIdentifier("stream-row.\(match.kind.rawValue).\(index)")`, and **one** menu (D1): `.contextMenu { StreamRowMenuButtons(…); Button("Add to Multiview", systemImage: "plus.rectangle.on.rectangle", action: onAddToMultiview) }`, plus the same content in `.accessibilityActions`;
  - `Button("Add to Multiview", systemImage: "plus.rectangle.on.rectangle", action: onAddToMultiview)` with `.labelStyle(.iconOnly)`, `.buttonStyle(.bordered)` and `.accessibilityIdentifier("stream-add.\(match.kind.rawValue).\(index)")`.
  - `static func secondaryLine(for: StreamMatch) -> String` and `static func accessibilityText(for: StreamMatch) -> String`: the same formulas as `StreamRow`'s private properties, written fresh, pinned by `TVStreamRowTests`.
- `struct TVStreamsStatusView: View { let status: StreamsStatus; let game: Game }` covers `StreamsStatusView`'s cases with `TVSourcesBanner`. `.noStreams` shows "Search Channels" → `openSearch(SearchPrefill.query(for: game))`, hidden when the query is empty.
- `TVGameDetailView`: header, then `Button("Multiview", systemImage: "rectangle.split.2x2") { openTab(.multiview) }`, then `TVGameStreamsSection`. `@FocusState private var watchFocused: Bool` with `.defaultFocus($watchFocused, true)`; `@State private var chosen: MatchKind? = InitialStreamKindArgument.value` *(parent)*. The Multiview button sits **after** the streams section in focus order (trailing toolbar-like position or below), so it cannot steal the initial focus.

**Steps**
- [x] **1. Characterize the fixture first** (hosted, `TVDemoFixtureTests`). These run **before** any uncompilable test is added (7A A3 order).
  - `noMatchDemoGameIDIsStable`: `PreviewData.noMatchGame.id == <literal read from data now>`, and its `matchResults[...]?.streamCount == 0`.
  - `liveGameHasANonBestRow`: for `401910007`, `PreviewData.matchResults["401910007"]` has a kind (the first in `MatchKind.allCases` order with `list(kind).count ≥ 2`) equal to `<literal>`.
  - Mirror both literals in `TVUI.noMatchGameID` / `TVUI.multiRowKind`. The hosted test does not import `TVUI`.
  - Run: **2 passed** (characterization; if a literal is wrong, read the real value and record it).
- [x] **2. Write the remaining tests.**
  - `TVStreamRowTests` (hosted):
    - `guideRowShowsProgrammeAndTimes`;
    - `nameRowShowsGroupAndSource`, plus the source-only case when the group is blank;
    - `accessibilityTextListsAlsoInAndPinned`, the expected strings being the literal phone wording (fabricated `StreamMatch`es).
  - `TVGameStreamsTests` (hosted):
    - `nonBestRowAddCarriesThatRowsChannel`: `GamePlaybackEntry.add` on `list(multiRowKind)[1]` of the demo results; `request.queue.current.channel.id == that match's channel.id`, and `!= list(...)[0]`'s.
  - `TVGamePageUITests` (`TVUI.launch`):
    - `testWatchHasInitialFocus`: `["-SpotterOpenGame", TVUI.liveGameID]`. The focused label begins `"Watch, "` within 5 s.
    - `testKindButtonsChangeOnClickOnly`: from Watch, bounded `.down` (≤ 3) to a focused label beginning `"Broadcast · "`; `.right` → focus on `"Guide · …"`. The `"National"` header **still exists** and `"Broadcast · …"` still has `isSelected`. `.select` → `"National"` is gone within 3 s and `"Guide · …"` `isSelected`.
    - `testRowMenuOffersPinAndWrongGame`: navigate to `stream-row.<multiRowKind>.0` (bounded); `press(.select, forDuration: 1.5)`. `"Wrong Game"` and `"Add to Multiview"` menu buttons exist. `.menu` → gone, and the same row identifier has focus again.
    - `testNonBestRowAddUsesTheRowsAddAction`: select the kind `multiRowKind` (click), navigate to `stream-add.<multiRowKind>.1`, `.select`. The `Multiview` tab is selected within 3 s (the add committed and navigated). The channel identity is the hosted test's job. 7C Task 9 extends this to the tile's channel on the real Multiview screen (handoff).
    - `testNoStreamsOffersSearchChannels`: `["-SpotterOpenGame", TVUI.noMatchGameID]`. Navigate to `"Search Channels"`, `.select`. `app.tabBars.buttons["Search"].isSelected`, and `otherElements["search-placeholder"].value` equals the `SearchPrefill` query for that game (D10; the expected text is read once from the data and pinned beside the id).
    - Each attaches its focused-state screenshot.
- [x] **3. Red.**
  - `TVStreamRowTests` and `TVGameStreamsTests`: compile red (`TVStreamRow` not in scope / `GamePlaybackEntry` not in the TV target), named as such.
  - UI `-only-testing:SpotterTVUITests/TVGamePageUITests` → **5 failures**. Record each first failing assertion (expected: no `Watch, ` focus; no kind buttons; no rows; no Search Channels).
- [x] **4. Implement** per Interfaces, the 10 memberships and D10. `plutil -lint`. Grep `buttonStyle(.plain)\|refreshable\|ScaledMetric` in `SpotterTV` → empty.
- [x] **5. Green and VERIFY branches.**
  - Unit: **23 / 31** (17/25 + fixture 2 + row 3 + streams 1, assuming 3 row functions; count what exists). `test-tv.sh` required identities updated.
  - UI: 6 + 5 = **11**.
  - §4.2 (82), §4.3, `rules-check`, `test.sh` (counts unchanged from Task 6).
  - **Initial-focus branch:** if Watch isn't focused on push, first move the Multiview button below the section (if it wasn't already). Then try `.onAppear { watchFocused = true }`, then `.prefersDefaultFocus(true, in:)` with a `@Namespace` `.focusScope`. Record which one passed.
  - **Kind-row reach branch:** if `.down` from Watch skips the kind buttons, wrap Watch and the kinds in separate `.focusSection()`s and record it.
  - **contextMenu branch:** if no menu appears on the `.card` row, keep the menu (it serves VoiceOver), retarget the test to the adjacent button plus accessibility actions, and record it for the owner.
  - **Searchable probe (D11):** run it, record the result in the handoff, commit nothing from the copy.
- [x] **6. Captures** (§4.6; read each and write down what it shows, including whether the focus highlight is visible):
  - `docs/screenshots/phase-7/7b/game-page/watch-focused.png` (`-SpotterDemoContent -SpotterOpenGame 401910007`);
  - `guide-kind.png` (`… -SpotterInitialStreamKind guide`);
  - `no-streams.png` (`-SpotterOpenGame <noMatchGameID>`);
  - the exported `TVGamePageUITests` attachments in `…/game-page/ui/` (resized, labeled).
- [x] **7. Commit**, then §4.4:

  ```bash
  git add SpotterTV SpotterTVTests SpotterTVUITests Spotter.xcodeproj scripts/test-tv.sh docs/screenshots/phase-7/7b/game-page AGENTS.md docs/superpowers/plans/2026-11-24-phase-7b-slice.md
  git commit -m "feat(tv): game page with initial Watch focus, click-to-select stream kinds and stream rows"
  ```

  Decision-log line: "Phase 7 Task 7:
  - TV stream rows are `.card` play buttons with ONE composed menu (shared `StreamRowMenuButtons` + 'Add to Multiview') and an adjacent bordered add button calling the same row closure (D1; `StreamRowMenu` not shared; 82 shared `.swift`).
  - Initial focus on Watch via <mechanism>. Kinds are click-to-select `TVChoiceButtons`.
  - Rows are addressed in UI tests by `stream-row|stream-add.<kind>.<index>` (demo source IDs are random).
  - The Search placeholder exposes the handed-off query as an accessibility value until Task 12.
  - `.searchable` probe: <result>."

---

## Task 8: Single player (cover vs push VERIFY, remote Play/Pause, Menu dismissal, chrome, Try next)

**Files**
- Create `SpotterTV/Features/Player/TVPlayerView.swift`, `TVPlayerControls.swift`, `TVStreamInfoView.swift`.
- Modify `SpotterTV/App/TVRootView.swift`: the cover, plus `#if DEBUG .task { await runPlaybackDemo() }` (D12).
- Share (`…0104`): the 8 files in §4.2 (90).
- Create `SpotterTVTests/TVMenuDismissalTests.swift` and `SpotterTVUITests/TVPlayerUITests.swift`.
- Modify `scripts/test-tv.sh` (identities; the known-issue allowance only in the Play/Pause branch) and `AGENTS.md`.

**Interfaces**

*Consumes (parent, verbatim):* `PlayerPresentation.binding(coordinator:)`, `MultiviewPresentation.admission(coordinator:presenter:)`, `closeSingle(id:)`, `setPlaying(singleID:playing:)`, `tryNext(singleID:)`, `addToMultiview(_:fromSingleID:)`, `cancelAddition(id:)`, `PlaybackController.wantsToPlay/isMuted/hasNextStream/status/setVolume(_:)/currentCandidate/request/id`, `AutoHidingVisibility` (`interact()`, `isVisible`, `cancel()`), `PlaybackSurface`, `PlayerStatusOverlay(controller:)`, `PlayerControlButton(title:systemImage:value:action:)`, `StreamInfoRows.values(for:)`, `PlaybackEnv`, `PlaybackAppFixtures.request(_:)`, `settle()`. *Slice additions:* `InitialPlaybackArgument.value`, `PlaybackPreviewData.request(_:)`/`.replacementRequest`.

*Produces:*
- `TVRootView` (cover path): `.fullScreenCover(item: PlayerPresentation.binding(coordinator: coordinator)) { TVPlayerView(controller: $0).id($0.id) }` *(parent)*. DEBUG `runPlaybackDemo()`: `guard let scenario = InitialPlaybackArgument.value`; `applyPlaybackContext()`; `await coordinator.play(PlaybackPreviewData.request(scenario))`; for `.replacement`, a `Task.sleep(for: .seconds(2))` (return on cancel) followed by `play(.replacementRequest)`. **No** Multiview branch (D12).
- `struct TVPlayerView: View { let controller: PlaybackController }`, a `ZStack` with `.accessibilityIdentifier("tv-player")` (D9) of:
  - `Color.black.ignoresSafeArea()`;
  - `PlaybackSurface(controller:)` with `.allowsHitTesting(false).ignoresSafeArea()`;
  - `PlayerStatusOverlay(controller:)`;
  - `if showsControls { TVPlayerControls(…) }`, where `showsControls = chrome.isVisible || voiceOverEnabled`, rendered only when shown (D7).
- `TVPlayerView` behavior:
  - root `.focusable(!showsControls)`;
  - `.onTapGesture { chrome.interact() }` (Select while hidden);
  - `.onMoveCommand { _ in chrome.interact() }`;
  - `.onPlayPauseCommand { let id = controller.id; let play = !controller.wantsToPlay; chrome.interact(); Task { await coordinator.setPlaying(singleID: id, playing: play) } }`;
  - `.onChange(of: focusedControl) { chrome.interact() }` (D8);
  - `.onAppear { chrome.interact() }`, `.onDisappear { chrome.cancel() }`, `.preferredColorScheme(.dark)`;
  - **no** `.onExitCommand` in the cover path: Menu dismisses the cover, and the binding calls `closeSingle(id:)`;
  - the admission `.sheet` arrives in Task 10.
- `struct TVPlayerControls: View { let controller: PlaybackController; var focus: FocusState<Control?>.Binding; let onClose: () -> Void; let onAdd: () -> Void; var onInteract: () -> Void = {}; enum Control: Hashable { case close, info, add, playPause, mute, tryNext } }`:
  - `PlayerControlButton`s with the phone titles and values: "Close player"; "Pause"/"Play" (values "Playing"/"Paused"); "Mute"/"Unmute" (values "Sound on"/"Muted"); "Stream information"; "Add to Multiview";
  - "Try next stream" while `hasNextStream && status != .failed` (D6), calling `coordinator.tryNext(singleID:)`;
  - each `.focused(focus, equals: …)`, with `.defaultFocus(focus, .playPause)`;
  - "Stream information" presents `.sheet(isPresented:onDismiss: onInteract) { TVStreamInfoView(candidate:) }`.
- `struct TVStreamInfoView: View { let candidate: PlaybackCandidate }` *(parent)*: a `List` of `LabeledContent` from `StreamInfoRows.values(for:)` under the title "Stream information" (no `navigationBarTitleDisplayMode`).

**Steps**
- [x] **1. Write the tests.**
  - `TVMenuDismissalTests` (`@MainActor @Suite`, `PlaybackEnv`) *(parent, verbatim)*:
    - `menuOnThePlayerClosesOnlyThePresentedPlayer`;
    - `staleMenuDismissalNeverClosesANewerPlayer`;
    - `menuOnTheChooserOverThePlayerCancelsOnlyTheAddition` (four tiles under `televisionLimit`, then `.games`, play `"p"`, add `"q"` from the single; the admission binding set to nil → `pendingAddition == nil`, `singlePlayer != nil` and still loaded, 4 tiles, **and** the same `singlePlayer` identity as before (`===`) with `env.hub` showing no new load for it).
  - `TVPlayerUITests` (`TVUI.launch`; `-SpotterPlaybackDemo single` unless noted):
    1. `testMenuClosesThePlayer`: `"tv-player"` exists ≤ 5 s; `.menu`; `"tv-player"` gone ≤ 3 s; `tabBars.buttons["Games"]` exists.
    2. `testMenuReturnsFocusToTheOpener`: `["-SpotterOpenGame", TVUI.liveGameID]`; Watch focused; `.select` → `"tv-player"` ≤ 5 s; `.menu` → gone, and the focused label begins `"Watch, "` ≤ 5 s.
    3. `testMenuFromStreamInfoReturnsToThePlayer`: navigate to `"Stream information"`, `.select`; `"Channel"` row exists; `.menu`; the `"Channel"` row is gone; `"tv-player"` existed at every bounded poll in between, and `"Close player"` exists (chrome reset on return).
    4. `testArrowsCannotReachTabsUnderThePlayer`: with the controls shown, then after the fade, press each of `.up`/`.down`/`.left`/`.right` up to 4 times. After every press the focused element is a descendant of `"tv-player"` (or `"tv-player"` itself), and `tabBars.buttons["Games"].hasFocus` is never true.
    5. `testPlayPauseButtonOnTheRemoteToggles`: `"Pause"` exists with value `"Playing"`; `press(.playPause)`; `"Play"` with value `"Paused"` ≤ 3 s.
    6. `testSelectRevealsFadedControls`: `"Close player"` gone ≤ 8 s (fade); `"tv-player"` still exists; `.select` → `"Close player"` ≤ 3 s.
    7. `testArrowRevealsFadedControls`: after the fade, `.down` → `"Close player"` ≤ 3 s without Select.
    8. `testControlFocusMovementResetsTheFade`: controls shown; wait 3 s; `.right` (focus moves between controls, checked by `hasFocus` change); wait 2.5 s → `"Close player"` still exists (5.5 s since reveal, 2.5 s since the move).
- [x] **2. Red.**
  - `TVMenuDismissalTests`: compile red (`PlayerPresentation`/`MultiviewPresentation` not in the TV target).
  - UI `-only-testing:SpotterTVUITests/TVPlayerUITests` → **8 failures**: no `"tv-player"` (no cover and no demo seed). Record each first failing assertion.
- [x] **3. Implement** the views, the cover, the DEBUG seed and the 8 memberships. `plutil -lint`.
- [x] **4. Green and VERIFY branches.**
  - Unit **26 / 34**; UI **19** (11 + 8). §4.2 (90), §4.3, rules, `test.sh` counts as after Task 6.
  - **Cover branch (review 5):** the cover passes if tests 1–4 pass, the capture is full-screen with no tab bar, and Menu dismisses it.
    - If not, use the design's **pushed fallback**: `TVPlayerView` pushed full-screen with `.toolbarVisibility(.hidden, for: .tabBar)` via `navigationDestination(item: PlayerPresentation.binding(coordinator:))` in the presenting tab's stack. Menu pops, the binding's nil set calls `closeSingle`, and the hosted tests apply unchanged. Rerun tests 1–4.
    - Only if the push also fails: a root overlay layer. That is a **deviation**: stop and ask for approval, and require focus/AX exclusion of the tabs (`.disabled`/`.accessibilityHidden` on the `TabView`) plus visible-screen polling exclusion before any test may pass.
    - Record which presentation shipped.
  - **Play/Pause branch:** if test 5 fails because the press isn't delivered (the on-screen "Pause" control still toggles; check by selecting it), keep the test. Mark it `XCTExpectFailure("Remote Play/Pause not delivered to onPlayPauseCommand on tvOS 27.2 sim — owner disposition")`. `test-tv.sh` gains `TV_UI_KNOWN_ISSUES=("TVPlayerUITests/testPlayPauseButtonOnTheRemoteToggles()")`, which accepts the xcresult "Expected Failure" result **only** for listed identities and prints `tv-ui: KNOWN ISSUE <id> (owner)`. Any other non-pass still fails. Record it, and add it to the owner checklist (Task 17/18 carry). Deleting the test is not an option.
  - **Fade-timing flake guard:** tests 6–8 use bounded waits around the 4 s `AutoHidingVisibility` default. If one is flaky across 3 consecutive runs, widen its margin (not the product delay) and record it.
- [x] **5. Captures** (§4.6; `--wait 2` unless noted; read each):
  - `docs/screenshots/phase-7/7b/player/single.png`, `reconnecting.png`, `error.png`, `connection-limit.png` (`-SpotterDemoContent -SpotterPlaybackDemo <scenario>`);
  - `faded.png` (`--wait 6`);
  - `player-dark-over-forced-light.png` (`-SpotterPhase5Demo appearance-light -SpotterPlaybackDemo single`);
  - from a UI-test attachment after Menu under the same arguments, `after-close-forced-light.png`: the root is light again (add that attachment to test 1 when launched with the appearance flag, or a ninth attachment-only step in test 1; no extra test function).
  - Export `TVPlayerUITests` attachments to `…/player/ui/` (resized, labeled).
- [x] **6. Slice gate:** §5.
- [x] **7. Commit**, then §4.4:

  ```bash
  git add SpotterTV SpotterTVTests SpotterTVUITests Spotter.xcodeproj scripts/test-tv.sh docs/screenshots/phase-7/7b/player AGENTS.md docs/superpowers/plans/2026-11-24-phase-7b-slice.md
  git commit -m "feat(tv): full-screen player with Menu close, remote Play/Pause and Try next"
  ```

  Decision-log line:
  - "Phase 7 Task 8: the TV player is presented by <the shared `PlayerPresentation` cover | a pushed full-screen destination>. Menu always ends in `closeSingle(id:)` of the presented controller (`TVMenuDismissalTests`); the chooser binding over the player cancels only the addition (remote test in Task 10).
  - Remote Play/Pause <toggles via `.onPlayPauseCommand` | is not delivered on the sim: known issue, owner>.
  - Hidden controls are removed (not faded) and the root takes focus. Select, arrows, control-focus moves and the stream-info return reveal or reset the chrome.
  - 'Try next stream' is a TV player control except while failed (D6).
  - DEBUG `-SpotterPlaybackDemo` seeds are on TV; Multiview seeds wait for Task 9."

---

## 5. Slice 7B exit gate (before the implementation reviewer)

- [ ] Spike record present with verdict PASS. If BLOCKED, the slice stops at Task 6 and this gate is not run.
- [ ] `scripts/release-check.sh "$(mktemp -d)"` → **15 PASS** (`tv-demo-strings` proves `SpotterSurfaceSpike`, `TVSurfaceSpike` and `SpotterPlaybackDemo` are absent from Release).
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → exit 0: unit **26 / 34**, UI **19** (or 19 with the one named KNOWN ISSUE), 0 skipped, and the `tv-spike: NOT RUN` line printed.
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` → package `BASE_PKG`, hosted `BASE_HOSTED + 1`, `TEST SUCCEEDED`. Exit 149 only for the documented owner-sim state, reported as such.
- [ ] `scripts/rules-check.sh` → 17 PASS + 1 INFO, with `PlaybackAudioSession.swift` allowlisted. `swift test --package-path SpotterKit` = `BASE_PKG`.
- [ ] §4.2 (90 / `…0133` 4), §4.3 (175, no TV paths in iOS lists), §4.4 (allowlist only, no untracked files, SpotterKit diff empty). The shared-file hunks are exactly the `PlaybackAudioSession` seam.
- [ ] Zero-match filter exercised once and not reported as a pass.
- [ ] Agent TV sim left booted and dark. No owner simulator or device touched other than `test.sh`'s existing in-place iPhone mirror.
- [ ] `AGENTS.md`: Status row 7 → "In progress (7A, 7B landed <date> pending implementation review; 7C next)"; Decision log entries for Tasks 6–8; Gotchas (spike gating, the Play/Pause outcome, the searchable probe).
- [ ] **Handoff note** to the orchestrator:
  - counts;
  - deltas taken (D1–D14) and the reviewer's §0 outcomes;
  - VERIFY outcomes (initial focus, kind reach, contextMenu on `.card`, cover vs push, Play/Pause, fade timing, `.searchable` probe);
  - carried items: Task 9 seeds Multiview demos and extends the non-best add test to the tile's channel; Task 10 owns the chooser/swap remote Menu tests and an **ID-scoped TV swap binding** (never `MultiviewPresentation.swap`); Task 12 owns review 4's joined loopback Source → Search → player flow with `requiresValidation: true` and the real `PlaybackDriver`; owner hardware items are audible audio and live recovery.

---

## 6. Open questions

- **Q1 (reviewer/owner):** D1. Should the stream-row menu also carry "Add to Multiview" (spec's "pin/exclude/+"), with the adjacent button? Default: yes, one composed menu; `StreamRowMenu` not shared (82/90). Alternative: menu = pin/Wrong Game only, `StreamRowMenu` shared (83/91).
- **Q2 (reviewer):** D10. Is a temporary accessibility value on the Search placeholder acceptable as the handoff oracle until Task 12, or is "Search tab selected" enough?
- **Q3 (reviewer):** D3. Accept `-skip-testing` of the gated spike class in the default gate, with an explicit `tv-spike: NOT RUN (not green)` line? And, only if the Play/Pause branch triggers, a named `TV_UI_KNOWN_ISSUES` allowance (one identity, "Expected Failure" only)?
- **Q4 (reviewer):** D4. Are the thresholds (center 1600×900 crop, YAVG > 24 non-black, difference YAVG > 1) adequate to call the video region advancing? Using build-machine `ffmpeg` for image metrics follows the same "never committed" rule as the fixture.
- **Q5 (owner):** on a spike **BLOCKED**, is a commit of the seam, tests and record (no game page) on `phase-7b` the desired end state, or should the branch be left uncommitted for the owner?
- **Q6 (reviewer):** D13. Confirm the chooser-over-player remote test moves to Task 10, with 7B keeping only the hosted binding proof.
