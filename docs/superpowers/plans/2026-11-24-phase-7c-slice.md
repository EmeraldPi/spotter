# Phase 7 Slice 7C — Execution Plan (Multiview 4-up, click-to-select audio, swap picker, chooser)

> **For the coding subagent (`claude-agent/sonnet`):** work task by task, in order, in the worktree `/Users/connor/Documents/GitHub/spotter/.worktrees/phase-7c` (branch `phase-7c`, cut from `phase-7-tvos` at `7349aec`, which contains landed 7A and 7B). Steps use checkboxes.
> - Once the plan reviewer has accepted this plan and its amendments are folded into §0, **commit this plan file first** (`docs(phase7): slice 7C execution plan`).
> - After that, commit after each task (§7 lists the commits).
> - The orchestrator merges **only** into `phase-7-tvos`, and only after the implementation review (`openai/gpt-6-luna#max`). Never merge into `main`.

**Parent plan:** `docs/superpowers/plans/2026-11-24-phase-7-tvos.md`, Slice 7C (Tasks 9–10). **Where this file and the parent disagree, this file wins for 7C.** §2 lists every disagreement and its reason. Interfaces copied from the parent are marked *(parent)*.

**Spec:** `docs/superpowers/specs/2026-11-23-spotter-tvos-design.md` §7: click-to-select audio; the tile menu (swap/remove/retry); Stop All and Grid/Focus as focusable buttons; the four-tile viewport. §10 risks 3 and 3′ (four-up decode; focus traps).

**Phase review:** `2026-11-24-phase-7-tvos-REVIEW.md`. Findings **3, 5 and 8** drive this slice (§3); finding 10 applies to the bookkeeping.

**Precedent:** `2026-11-24-phase-7a-slice.md` §0 and `2026-11-24-phase-7b-slice.md` §0 (A1–A5, Q1–Q6), plus their REVIEW files.

**Planner:** `claude-agent/opus`. **Plan reviewer:** `openai/gpt-6.2-astra`.

---

## 0. Review amendments

Plan review: `2026-11-24-phase-7c-slice-REVIEW.md` (`openai/gpt-6.2-astra`, ACCEPT WITH CHANGES, 2026-11-25). All six rulings were accepted. The text below supersedes any conflicting text in §§1–8.

### Rulings Q1–Q6
- **Q1 Yes.** The DEBUG-demo highlight oracle sits on the **rendered** border/score strip, not on a proxy for `highlightedTileID`. Nonfocusable, hidden from production accessibility. Verify the channel **and the expected teams/score** on B, absence on A, and inspect the screenshot for the actual strip and border.
- **Q2 Yes.** Task 9 carries the menu tests (healthy menu and removal rendered; the failed-state Retry/Try next matrix and accessibility actions are kept). Swap may only set the pending ID between commits; Task 10 must open the actual picker from the menu before integration.
- **Q3 Yes.** Cancel is a final list row in both sheets, remote-reachable, including when the picker has no alternatives (the empty-state message must not cover it). Title/header fallback only if needed.
- **Q4 Yes.** 800×450 center crop per quadrant of the 3840×2160 original, with the 7B luma format/range and controls. In each runner and each tile require `YAVG > 24` at **both** captures, absolute luma-difference `YAVG > 1`, and visually advancing fixture content. Record three measurements per tile (two brightness, one difference), overlay-free coordinates, all four current `playing` statuses and one primary plus three secondaries at each capture. No averaging across tiles, no lowering thresholds after seeing results. A broken control invalidates the measurement.
- **Q5 Yes.** A slice-gate grep for the literal `MultiviewPresentation.swap` over Swift sources (distinguish "no match" from a search error), alongside the behavioral binding tests and review of the actual TV sheet call site. No new `rules-check.sh` rule (17 PASS + 1 INFO).
- **Q6 Yes.** "Play audio" is omitted: Select already performs it, including via the default accessibility activation (reviewer ruling consistent with the recorded owner gesture decision).

### Required amendments
- **A1 Falsifiable focus test in both styles (D1/D3, V1–V8).** V1 may not be satisfied by screenshots alone, and V3 forbids weakening the assertion. The same remote contract applies to the custom style and `.card`: from an explicitly reached A, arrow to B; B has focus and its rendered highlight, A is still audible; Select swaps the two volume values without moving focus. If `.card` lifts the label, lift the actual highlight with it. If AX collapses the label, retain `hasFocus` and audio assertions and verify the rendered highlight directly in the **same remote transition** (before/after labeled captures inspected for movement of both border and readout); document the substitution; never attach a detached state-only marker. Missing visual evidence or inaccessible tiles/menu = **blocked**. No unobservable "tab bar not focused" predicate. Keep tab traversal, tile identity and **one stable tile/surface tree** when correcting geometry (V8 must not reparent tiles across two `ForEach`s on audio changes). Add the parent's **Right from the rightmost tile**, plus all-tile reach and focus after removal. Verify focusable Stop All + confirmation and click-only Layout. Check `AudioSessionNotice` in **both** view branches by inspection (a healthy Browse Games test does not exercise an activation error).
- **A2 Test the modal boundary, not the obscured AX tree (Task 10, V9–V12).** `replacement` and `swap` are presented at launch, so there is no reliable "before" AX snapshot of their background. Compare post-dismissal channel names/order to the known fixture (`Demo Sports 1…4` or `1…2`), or open from visible content after snapshotting values. Do not require `tv-player` at every poll while a sheet covers it (7B §0 A3). Snapshot first focus **before any arrow**; require the first Replace row. After each press, positively identify a sheet row, reach Cancel on both root and player paths, then Menu. Use row identifiers/scoped descendants if the focused cell is label-less. An escaped focus is fix-class: `.focusSection`/`.focusScope` are navigation aids, not proof of containment. If they fail, exclude the background while the native sheet is active and retest, or block. One root-or-player presenter, never both.
  - Both player presenters sit on stable views. Hold the chooser beyond the 4 s fade. On return to a still-present player, restore a **fresh controls window and useful focus (prefer Add)**, then verify `tv-player` and the **playing** control. Today `TVPlayerView.restoreAfterInfo` restores only after the info sheet: extend it for the chooser, and preserve the info-sheet test. The 7B hosted admission test proves identity/pending-cleared/same tiles/no engine churn; UI proves the remote path; neither substitutes for the other.
- **A3 Swap observably changes the intended channel (D8, V13).** `occupiedChannels` excludes the target, so the current channel can be the first enabled choice. Require an enabled choice whose channel differs from **both** pre-swap assignments. Assert the new channel is on the target, the other tile's channel is unchanged, and both tiles remain. Use channel names or immutable snapshots, never live `XCUIElement` references or full labels with changing status. For the menu-open path, distinguish the picker from the identically named menu item (its Cancel row). Reopen on the **same** tile after Menu (a different tile can overwrite a stale pending ID). Keep the hosted stale-A binding setter after B opens and positive B-clear checks. All dismissal paths clear only the captured ID; the TV view must not independently clear on disappear.
- **A4 Spike lifecycle and evidence (D7/D9).** Preserve the single-surface `.games` path; the four-surface branch uses `.multiview` on **every** scene update. Guard before and after every suspended admission, prevent later admissions after teardown, and ensure engines suspend/stop even if teardown coincides with a background transition (`stopAllTiles()` is foreground/context gated; do **not** synthesize an active scene for cleanup). Keep runner-side **and** app-side exact loopback validation. Decide invalid spike intent before normal startup, including an orphan `-SpotterSurfaceSpikeTiles` with no URL flag; `TVSurfaceSpikeArgument.isRequested` today checks only the URL flag, so cover the orphan in an existing parser test. Validate each runner in its own continuous launch (same PID across B captures). Report "**four engine instances on one synthetic HLS feed on the simulator**" or explicitly inconclusive, non-gating. This is not four independent real streams, hardware decode, sustained performance or audible HDMI (Task 17). Fallback **2** only if ordered.
- **A5 Gates and commit order.** D0/D2/D10/D11 accepted. Baseline 29 functions / 37 executions; Task 9 adds 6 command functions plus 2 parser functions (7 parser executions): **37 / 50**, then Task 10 **40 / 53**. UI **19 → 26 → 32**. The explicit gated spike class is two separate cases, excluded from those totals, never silently green. Compare actual identities/executions and update minima when adding tests. Run the zero-match bundle through the **failing result gate**, not just `xcodebuild`. Separate compile reds from executed behavioral failures. Check working changes/allowlist before committing and a clean tree **after** each commit; if splitting Task 9, stage explicit paths. A single green Task 9 commit is preferable to an artificial dirty split.
  - Membership **90 → 97 → 98** (seven Multiview files, then `MultiviewPickerContent`; `AudioSessionNotice` already in `…0104`). Keep the three-way inventory check, four shared hosted test files, three resources, iOS's 175 Swift files. Remove `multiview-placeholder` in Task 9; keep both non-best row Add paths proving **one real tile with that row's channel**. `search-placeholder` stays until Task 12. Parent checkboxes follow task commits; "7C landed" waits for implementation review and integration.

---

## 1. Worktree state (read-only probes, 2026-11-25)

| Probe | Result | Consequence |
|---|---|---|
| HEAD / status | `7349aec`, clean, branch `phase-7c` | baseline. Task 0 checks ancestry with `git merge-base --is-ancestor 7349aec HEAD`, not HEAD equality |
| `…0104` (Spotter → SpotterTV) | 93 entries: **90 `.swift`** + 3 resources | 7B inventory confirmed. 7C goes 90 → **97** (Task 9) → **98** (Task 10) (§4.2) |
| Already shared and relevant | `MultiviewPresentation`, `MultiviewPickerRoute`, `AudioSessionNotice`, `PlayerPresentation`, `MultiviewDemoScenario`, `InitialMultiviewArgument`, `PlaybackPreviewData` (incl. `multiviewRequests`) | the parent's Task 9 list re-adds `AudioSessionNotice`; it's already shared (D2) |
| `…0133` (SpotterTests → SpotterTVTests) | 4 `.swift` | 7C adds **none** |
| `MultiviewChromePolicy` | lives in **SpotterKit** `Playback` (`showsAudibleBorder`, `forcesDarkChrome`, `showsChrome`, `showsTabBar`) | consumed only; no membership needed. `git diff phase-7-tvos -- SpotterKit` must stay empty |
| `PlaybackCoordinator` tile commands | `selectAudio`, `retry`, `tryNext`, `removeTile`, `stopAllTiles`, `requestSwap` are all gated by `canCommandTiles` (foreground ∧ `selectedTab == .multiview` ∧ `singlePlayer == nil`). `selectAudio` is a no-op on the audible tile | hosted tests must call `env.context(.multiview, limit: MultiviewViewport.televisionLimit)` before each command |
| `MultiviewPresentation.swap` | nil setter calls `clearSwapRequest()` **unconditionally** | TV must not use it (review 5; 7B Q6). Task 10 adds the ID-scoped `TVSwapDismissal` |
| Phone `MultiviewStreamPicker` | Cancel = `dismiss()`; it dismisses itself when its tile disappears; choosing calls `dismiss()` then `replace(tileID:with:)` | TV mirrors this, but the dismissal goes through the TV-scoped binding |
| `FakePlaybackEngine` | records `loadCount`, `stopCount` and `lastRole`, and has a settable `volume`; `PlaybackController` writes `driver.volume` (SpotterKit `PlaybackController.swift:182,320`) | review 3: engine volumes 0/1 can be asserted directly. `hub.log` records only loads and stops |
| `PlaybackCoordinator.seedMultiviewDemo` / `presentMultiviewDemoInteraction` | shared DEBUG extension. Seeds through the session API, then re-applies the coordinator's real limit. `.swap` needs `canCommandTiles` (Multiview tab selected); `.replacement` calls `addToMultiview` | the TV root only needs to call them (Task 9: seed; Task 10: interaction) |
| `SpotterTVApp` demo | `playbackDemoActive` already includes `InitialMultiviewArgument.value != nil`, so `PlaybackPreviewData.source` is enabled | the Multiview demo tiles are not refused as source-unavailable |
| `TVRootView` | the Multiview tab is `TVPendingTabView(oracleID: "multiview-placeholder", oracleValue: <tile channel names>)` under DEBUG. `runPlaybackDemo` returns at once under `-SpotterMultiviewDemo` | Task 9 replaces the tab and removes this oracle (§5) |
| 7B oracle consumer | `TVGamePageUITests.assertMultiviewHoldsChannel` reads `multiview-placeholder` | retargeted to the real tile in Task 9 (§5). The function count is unchanged |
| `test-tv.sh` | 29 unit functions / 37 executions, 19 UI tests, `-skip-testing:SpotterTVUITests/TVSpikeUITests`, no `TV_UI_KNOWN_ISSUES` | the new required identities are added per task; new spike cases inherit the class skip |
| `release-check.sh` `DEMO_PATTERN` | already contains `SpotterSurfaceSpikeTiles` and `SpotterMultiviewDemo` | no release-check edit; `tv-demo-strings` stays PASS |
| `find Spotter -name '*.swift' \| wc -l` | 175 | 7C adds no `Spotter/` file and edits none |

---

## 2. Deltas from the parent plan (reviewer: accept or reject each)

- **D0 Branch.** Commits go on `phase-7c`, as in 7A and 7B.
- **D1 No forced focus claim on the Multiview tab.** Focus starts on the selected tab in the tab bar (Gotcha, Task 3). An `.onAppear { focusedTileID = first }` claim on a tab's content can pull focus out of the tab bar while the user is only moving across tabs, which would break `TVShellUITests.testRemoteMovesFocusAcrossTabs`.
  - The parent's "initial focus established on the first visible tile" therefore becomes `.defaultFocus($focusedTileID, visible.first?.id)` on the tile section. The control bar is the other focus section.
  - The UI tests **navigate explicitly** from the tab bar to `multiview-tile.0` with bounded Down presses and record the path (review 3: "establish or explicitly navigate to the starting focus").
  - Fallback ladder in VERIFY V2.
- **D2 Membership.** The parent's Task 9 share list includes `Features/Player/AudioSessionNotice.swift`, which 7B already shared. Task 9 therefore adds **7** files (90 → 97). Task 10 adds `MultiviewPickerContent.swift` (→ 98).
- **D3 Visible-highlight oracle (review 3).** The tile button's accessibility collapses its children (`.ignore`, to keep the phone's label and value), so XCUITest cannot see the teams/score strip inside it.
  - `TVMultiviewTile` is a `ZStack` of the button and, only `if isHighlighted`, a sibling `TVTileHighlight` with `.allowsHitTesting(false)` holding the 6 pt white border plus `MultiviewTileChrome`.
  - `TVTileHighlight` carries `.accessibilityIdentifier("multiview-highlight.<index>")` and the label `MultiviewTileReadout.detail(…)` with the channel name in front.
  - It is exposed to accessibility **only under DEBUG `-SpotterDemoContent`**. Otherwise it is `.accessibilityHidden(true)`, because VoiceOver already reads the full readout on the button. This follows the 7B pattern of DEBUG-only oracles.
  - Because the element exists only while the overlay is rendered, it is a rendering proof, not a copy of `highlightedTileID`. Captures corroborate it.
  - **Q1.**
- **D4 Tile menu UI tests move into Task 9.** Task 9 builds `TVTileMenuItem` and the context menu. Their remote tests (`testTileMenuOffersSwapAndRemove` and the new `testRemovingTheFocusedTileKeepsFocusOnATile`) therefore land with them.
  - Between the Task 9 and Task 10 commits, "Swap Stream" only sets `pendingSwapTileID`, with no presenter. That is a branch-internal state only (7C merges as a whole) and is recorded.
  - Task 10 adds `testTileMenuSwapOpensThePicker`, the real path that closes it. **Q2.**
- **D5 No "Play audio" menu item.** The phone offers "Play audio" for a non-audible tile. On TV, clicking the tile *is* that action (owner decision, click-to-select), so the item would duplicate the button's primary action. The default accessibility action is the click; Swap, Remove, Retry and Try next stream are mirrored as accessibility actions from `TVTileMenuItem.items(…)`. *(Parent items list unchanged.)*
- **D6 Sheet chrome on tvOS (Task 10).** Each sheet's "Cancel" is a **List row button** (last row), not a `.cancellationAction` toolbar item. Whether a sheet's toolbar renders on tvOS 27.2 is unverified, and the focus-trap test needs Cancel to be reachable by construction.
  - Titles stay `.navigationTitle(…)` in a `NavigationStack` with no `navigationBarTitleDisplayMode`.
  - VERIFY V12: if the title is missing from the AX tree, it becomes a leading `.isHeader` `Text` with the same string.
- **D7 Four-up measurement (review 8).** The 7B single-surface pipeline (7B Q4) is applied **per quadrant**:
  - each 1920×1080 quadrant of the 3840×2160 TVOut original is center-cropped to 800×450 (the same fraction as 1600×900 of the full frame, clear of each tile's top-leading status overlay);
  - each quadrant needs `YAVG > 24` (non-black) and a luma-difference `YAVG > 1` between the two captures (advancing);
  - the same controls are re-run first.

  Wording is fixed: "four engine instances on one synthetic HLS feed on the simulator". The run is non-gating: an inconclusive run is recorded as inconclusive and never blocks.
- **D8 New UI tests beyond the parent.** Each one closes a named review gap:
  - `testEmptyStateOffersBrowseGames`: the empty state is reachable and the shared `AudioSessionNotice` path stays in the tree (review 3, last sentence);
  - `testLayoutChangesOnClickOnly`: Grid/Focus is click-to-select like every `TVChoiceButtons` group;
  - `testSwapPickerChoiceReplacesOnlyThatTile`: the picker's choose path;
  - `testTileMenuSwapOpensThePicker` (D4).
  - The parent's `testArrowingPastTheRowEdgeStaysOnTiles` becomes `testArrowingReachesEveryTileAndStaysOnTilesAtTheEdge`: it also visits all four tiles, in Grid and in Focus layout (V8).
- **D9 Spike tile-count parsing.** `-SpotterSurfaceSpikeTiles` accepts exactly `"4"`. When the flag is absent the count is 1. Any other value, including a missing one, makes `parse` return nil, which keeps the spike inert, like an invalid URL (7B A1). The exact-fixture URL rule is unchanged.
- **D10 Guard against the phone swap binding.** The slice gate greps `MultiviewPresentation.swap` in `SpotterTV/` and expects no match. This is a gate check, not a `rules-check.sh` change, so rules-check stays at 17 PASS + 1 INFO. **Q5.**
- **D11 Counts.** All counts below are measured minima, as functions / executions (unit) or tests (UI), counted from Task 0. Update them from the actual inventory and count every parameter execution. iOS and package totals are unchanged (no shared-code or SpotterKit edits).

---

## 3. Review findings applying to 7C, and how they are discharged

| Finding | 7C obligation | Where |
|---|---|---|
| **3** (highlight vs. click) | `.focused($focusedTileID, equals: tile.id)` sits on the **actual tile Button**, bound by stable tile ID, with the surface non-interactive.<br>**Focus test:** from tile A, arrow to tile B and assert `B.hasFocus` and B's visible highlight (D3), A still `"Audio selected"`, B `"Muted"`.<br>**Click test:** Select B, then B is `"Audio selected"`.<br>**Hosted test:** same engine identities, fake volumes old 0 / new 1, the same `primaryTileID`, no new load or stop in `hub.log`. Row edge plus all-tile reach. Focus stays sane after removing the highlighted tile (hosted **and** remote).<br>The starting focus is reached explicitly (D1). `AudioSessionNotice` is kept above the tiles and in the empty state | Task 9 |
| **5** (Menu/modal contract) | Chooser: focus trap (arrows never reach a tile or a player control), Cancel reachable, Menu cancels **only** the addition (same four tiles; over the player, the **same** playing controller).<br>Swap: dismissal is scoped to the presented tile, with a stale-A-after-B hosted test. TV never uses `MultiviewPresentation.swap` (D10).<br>The remote chooser-over-player test is carried from 7B (D13/Q6) | Task 10 |
| **8** (four-up proof) | Four advancing, non-black **tile regions** (D7) and exactly one `primary`, captured in one launch.<br>Exact wording "four engine instances on one synthetic HLS feed on the simulator". Non-gating; an inconclusive run is recorded as such.<br>Decision log: the one-constant fallback is **2** (`MultiviewSession.setVisibleLimit` accepts only 2 and 4), and four-specific chooser/demo/tests would need adjusting if it is ever ordered. No SpotterKit fork | Task 9 Step 6 |
| **10** (bookkeeping) | Compile reds are labeled as such; behavioral reds name their assertion. Functions and executions are counted separately. Zero, skipped or unavailable is never PASS. A fresh result path for every invocation | every task |

---

## 4. Conventions carried from 7A/7B

### 4.1 Commands

```bash
cd /Users/connor/Documents/GitHub/spotter/.worktrees/phase-7c
TV_UDID=8D12AB7B-BBAA-418F-BE22-3F2A0879688C
TV_DEST="platform=tvOS Simulator,id=$TV_UDID"
D=$(mktemp -d "${TMPDIR:-/tmp}/spotter-7c.XXXXXX")
R() { mktemp -d "${TMPDIR:-/tmp}/spotter-7c-r.XXXXXX"; }   # fresh parent per invocation; bundle path never pre-exists
# TV unit
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTV -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$(R)/r.xcresult" -only-testing:SpotterTVTests/<Suite>
# TV UI
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTVUI -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$(R)/r.xcresult" -only-testing:SpotterTVUITests/<Class>
xcrun xcresulttool get test-results summary --path <bundle>   # JSON by default, no --format
xcrun xcresulttool get test-results tests --path <bundle>
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh          # iOS; exit 149 = owner iPhone sim Shutdown (Gotcha): compare counts
scripts/rules-check.sh                                      # 17 PASS + 1 INFO
scripts/release-check.sh "$(mktemp -d)"                     # 15 PASS
```

- **Simulators:**
  - Use only the agent TV `8D12AB7B-…`, and the agent iPhone `0F9489BB-…` only through `test.sh`.
  - Never use `name=` or `booted`, and never target `F282C27C-…`, `5CA7633F-…` or any owner device.
  - Never install a TV build anywhere else. The iOS in-place mirror in `test.sh` is unchanged.
- **Fail closed:**
  - These are all FAIL: a build or test failure, a missing or unreadable bundle, zero executions, an unexpected skip, or a missing required case.
  - Exercise a zero-match filter once in the slice (`-only-testing:SpotterTVTests/NoSuchSuite`); it must not be reported as a pass.

### 4.2 TV shared-set check (three-way)

The check compares three sets: **approved inventory (below) → pbxproj `…0104` list → compiled `SpotterTV.SwiftFileList`.**
- Unescape `\ ` in file-list entries.
- Match with the prefixes `$PWD/Spotter/` and `$PWD/SpotterTV/` (the trailing slash matters).
- Use a scratchpad `python3 -I` helper and never commit it.
- `$PWD/SpotterTV/**.swift` in the file list must equal `find SpotterTV -name '*.swift'`.

| After | `.swift` in `…0104` | Added (relative to `Spotter/`) |
|---|---|---|
| 7B | 90 | — |
| Task 9 | **97** | `Features/Multiview/MultiviewGridLayout.swift`, `MultiviewFocusLayout.swift`, `MultiviewFocusKey.swift`, `MultiviewScoreOverlay.swift`, `MultiviewTileReadout.swift`, `MultiviewTileChrome.swift`, `MultiviewEmptyState.swift` |
| Task 10 | **98** | `Features/Multiview/MultiviewPickerContent.swift` |

- **Not shared, ever:** `MultiviewView`, `MultiviewCanvas`, `MultiviewTileView`, `MultiviewTileStatusView` (its buttons; TV moves Retry/Next to the menu), `MultiviewLayoutPicker`, `MultiviewReplacementChooser`, `MultiviewStreamPicker`, `MultiviewGameStreamPicker`, `MultiviewStreamRow`, `MultiviewOtherStreamsMenu` (tvOS never hides tiles), `MultiviewTopScrim`, `MultiviewStripeInset`, `MultiviewPreview`.
- `…0133` stays at 4. Resources: unchanged (3).

### 4.3 iOS set check (after every pbxproj edit)

- The iOS `Spotter.SwiftFileList` must equal `find "$PWD/Spotter" -name '*.swift'` (175).
- No `$PWD/SpotterTV`, `SpotterTVTests` or `SpotterTVUITests` path may appear in any iOS file list.

### 4.4 Boundary check (after every commit; mandatory at the slice gate)

```bash
git status --porcelain                        # empty
git diff --name-only phase-7-tvos...HEAD      # ⊆ allowlist
git diff --stat phase-7-tvos -- SpotterKit Spotter SpotterTests   # empty (7C edits no shared or iOS file)
grep -rn "MultiviewPresentation.swap" SpotterTV   # empty (D10)
```

**Allowlist:**
- `Spotter.xcodeproj/project.pbxproj` (the membership list only);
- `SpotterTV/**`, `SpotterTVTests/**`, `SpotterTVUITests/**`;
- `scripts/test-tv.sh` (required identities only);
- `docs/screenshots/phase-7/7c/**`, `docs/superpowers/**`, `AGENTS.md`.

### 4.5 Direct-install guard

The 7B §4.5 guard applies verbatim to the four-up runner B (`simctl`). Captures taken through that path are labeled **in-process runner evidence**.

### 4.6 Captures

- **Path:** use only `SPOTTER_APP=<Debug SpotterTV.app> scripts/agent-capture.sh <out.png> --tv [--wait s] -- <args>`.
- **Before trusting a capture:** inspect the full-res original in `$TMPDIR/spotter-tv-fullres`.
- **UI-test attachments:** export them with `xcresulttool export attachments`, then `sips -Z 1920` (label them resized).
- **Write-up:** for every image, write down what it shows, including where focus is and whether the highlight is visible.
- **Afterwards:** leave the agent TV booted and dark.

---

## 5. Oracles carried forward and their removal

| Oracle (7B) | 7C action |
|---|---|
| `multiview-placeholder` (DEBUG; the value is the held tiles' channel names) | **Removed in Task 9.** The Multiview tab becomes `TVMultiviewView()`. `TVGamePageUITests.assertMultiviewHoldsChannel` is rewritten to wait ≤ 5 s for `multiview-tile.0` and assert that its label **begins with** `"\(TVUI.nonBestChannel), "`. The label comes from `MultiviewTileReadout.accessibilityLabel`, whose first field is the channel name. It also asserts that exactly one `multiview-tile.*` element exists. Both legs (adjacent Add, menu Add) are unchanged otherwise. Same function, so the count is unchanged. This discharges 7B's handoff "Task 9 extends this to the tile's channel on the real Multiview screen". |
| `search-placeholder` | Unchanged; removed by Task 12 (7B Q2). `TVPendingTabView` keeps its oracle parameters for that one call site. |
| `tv-player` | Unchanged; reused by the chooser-over-player test (Task 10). |
| New in 7C | `multiview-tile.<i>` (the tile button's identifier, `i` = its position in `visibleTileIDs`; non-visible) and `multiview-highlight.<i>` (D3, exposed only under DEBUG demo). |

---

## Task 0: Baseline (no commit)

- [ ] `git merge-base --is-ancestor 7349aec HEAD` succeeds and `git status` is clean (plus the committed plan).
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` gives unit **29 / 37**, UI **19**, the `tv-spike: NOT RUN` line, and exit 0.
- [ ] `scripts/test.sh` gives package **657** and hosted **468** (7B values; record the actual ones as `BASE_PKG` and `BASE_HOSTED`). An exit of 149 with `TEST SUCCEEDED` is the documented owner-sim state: record it as such, not as green.
- [ ] `rules-check` gives 17 PASS + 1 INFO, and `release-check` gives 15 PASS.
- [ ] §4.2 gives 90, and §4.3 gives 175.
- [ ] Any other failure: **stop and report**. 7C does not start on a red baseline.

---

## Task 9: Multiview grid with click-to-select audio

**Files**
- Create `SpotterTV/Features/Multiview/`:
  - `TVMultiviewView.swift`
  - `TVMultiviewControlBar.swift`
  - `TVMultiviewTile.swift`
  - `TVTileHighlight.swift`
  - `TVTileButtonStyle.swift`
  - `TVTileStatusOverlay.swift`
  - `TVMultiviewCommands.swift`
  - `TVTileMenuItem.swift`

  `TVMultiviewControlBar` holds Stop All and Layout, one type per file. `TVTileHighlight` is D3.
- Modify:
  - `SpotterTV/App/TVRootView.swift`: the Multiview tab becomes `TVMultiviewView()`, the `multiview-placeholder` oracle goes, and the `runPlaybackDemo` Multiview branch gets the **seed only**: `applyPlaybackContext(); coordinator.seedMultiviewDemo(s); return`;
  - `SpotterTV/Preview Content/TVSurfaceSpikeArgument.swift` and `TVSurfaceSpikeView.swift` (Step 6, D9).
- Share (`…0104`): the 7 files in §4.2, giving 97.
- Create `SpotterTVTests/TVMultiviewCommandsTests.swift` and `SpotterTVUITests/TVMultiviewUITests.swift`.
- Modify:
  - `SpotterTVTests/TVSurfaceSpikeArgumentTests.swift` (+2 functions);
  - `SpotterTVUITests/TVSpikeUITests.swift` (+`testFourLoopbackTilesPlay`, gated);
  - `SpotterTVUITests/TVGamePageUITests.swift` (§5 retarget);
  - `SpotterTVUITests/TVUI.swift`: `tile(_ app:, _ index:) -> XCUIElement` and `focusTile(_ app:, index:) -> XCUIElement?`, both bounded.
- Modify `scripts/test-tv.sh` (required identities) and `AGENTS.md`.
- Append a "Four-up (Task 9, non-gating)" section to `docs/superpowers/verification/2026-11-24-phase-7-surface-spike.md`. Images go in `docs/screenshots/phase-7/7c/`.

**Interfaces**

*Consumes (parent):*
- **Session state:** `coordinator.multiview` (`tiles`, `visibleTileIDs`, `audibleTileID`, `primaryTileID`, `layout`, `isAudioMuted`, `hasNextStream(tileID:)`, `tile(id:)`).
- **Tile commands:** `selectAudio(tileID:)`, `removeTile(tileID:)`, `requestSwap(tileID:)`, `retry(tileID:)`, `tryNext(tileID:)`, `stopAllTiles()`.
- **Chrome policy:** `MultiviewChromePolicy.showsAudibleBorder(tileCount:isAudible:)`, `.forcesDarkChrome(hasTiles:)`.
- **Shared views and helpers:** `MultiviewScoreOverlay.text(game:)`, `MultiviewTileReadout.accessibilityLabel(…)` / `.detail(…)`, `MultiviewTileChrome(…)`, `MultiviewEmptyState()`, `AudioSessionNotice()`, `MultiviewGridLayout`, `MultiviewFocusLayout`, `MultiviewFocusKey`.
- **Status and copy:** `PlaybackStatus`, `PlaybackProblem.message`, `PlaybackController.canStartCurrentCandidate`.
- **TV:** `TVChoiceButtons`.
- **Demo seed:** `seedMultiviewDemo(_:)`.

*Produces:*

```swift
@MainActor @Observable final class TVMultiviewCommands {               // (parent)
    private(set) var highlightedTileID: UUID?
    /// Focus moved: highlight only. Never calls the coordinator (owner decision: click-to-select audio).
    func focusChanged(to tileID: UUID?)
    /// Click: moves audio by volume only (stable primary). The audible tile is a no-op (coordinator guard).
    func click(tileID: UUID, coordinator: PlaybackCoordinator) async
    func perform(_ item: TVTileMenuItem, tileID: UUID, coordinator: PlaybackCoordinator) async
    /// Drops a highlight whose tile left the session (remove, Stop All, swap). Called from the view on tile-set change.
    func reconcile(tileIDs: [UUID])
}
enum TVTileMenuItem: Equatable, Sendable {                              // (parent)
    case retry, tryNextStream, swapStream, remove
    var title: String            // "Retry", "Try next stream", "Swap Stream", "Remove"
    var systemImage: String      // "arrow.clockwise", "forward.end", "arrow.left.arrow.right", "xmark"
    var isDestructive: Bool      // remove only
    static func items(status: PlaybackStatus, canStartCurrentCandidate: Bool, hasNextStream: Bool) -> [TVTileMenuItem]
}
```

`TVTileMenuItem.items`:
- for `.failed`: `.retry` if `canStartCurrentCandidate`, then `.tryNextStream` if `hasNextStream`, then `.swapStream, .remove`;
- otherwise `[.swapStream, .remove]`.

`perform` maps to `retry`, `tryNext`, `requestSwap` and `removeTile`. *(parent)*

**`TVMultiviewView`**
- **State:** `@State commands`, `@FocusState focusedTileID: UUID?`.
- **Highlight wiring:**
  - `.onChange(of: focusedTileID) { commands.focusChanged(to: $1) }`;
  - `.onChange(of: session.tiles.map(\.id)) { commands.reconcile(tileIDs: $1) }`.
- **No tiles:**
  - `.safeAreaInset(edge: .top) { AudioSessionNotice() }` over `MultiviewEmptyState()`;
  - the empty state inherits the appearance.
- **With tiles:**
  - the same `AudioSessionNotice` inset;
  - a `VStack` of `TVMultiviewControlBar` (a **full-width** `.focusSection()`, per the 7B gotcha: corner controls need a full-width section);
  - then `let layout = session.layout == .grid ? AnyLayout(MultiviewGridLayout()) : AnyLayout(MultiviewFocusLayout())`, holding `layout { ForEach(visible) { TVMultiviewTile(…) .layoutValue(key: MultiviewFocusKey.self, value: $0.id == audibleTileID) } }`;
  - one stable `ForEach(tile.id)`, matching the phone gotcha;
  - `.focusSection()`, `.defaultFocus($focusedTileID, visible.first?.id)` (D1).
- **Dark chrome** when `forcesDarkChrome(hasTiles: true)`:
  - the scoped `.environment(\.colorScheme, .dark)` covers the bar and tiles, over `Color.black.ignoresSafeArea()`;
  - the view also sets `.toolbarColorScheme(… ? .dark : nil, for: .tabBar)` (VERIFY V7).

**`TVMultiviewControlBar`** (`HStack`, full width):
- `Button("Stop All", role: .destructive)` opens the shared copy's `confirmationDialog`: "Stop all streams?", the "Stop All" button (destructive) and the message "This clears every stream from Multiview.";
- `Spacer`;
- `TVChoiceButtons(title: "Layout", options: [.grid, .focus], label: { $0 == .grid ? "Grid" : "Focus" }, selection: $session.layout)`.

**`TVMultiviewTile`** `{ let tile; let index: Int; let isAudible; let isHighlighted; let tileCount; let commands; var focused: FocusState<UUID?>.Binding }` is a `ZStack` of two parts.

The first part is a `Button { Task { await commands.click(tileID: tile.id, coordinator:) } }` whose label is:
- `Color.black`;
- `PlaybackSurface(controller:)` with `.allowsHitTesting(false)`;
- `TVTileStatusOverlay`;
- the audible border per `showsAudibleBorder`;
- `.clipShape(.rect(cornerRadius: 12))`.

On that button:
- `.buttonStyle(TVTileButtonStyle())`;
- `.focused(focused, equals: tile.id)`: **on the button itself** (review 3);
- `.contextMenu { ForEach(TVTileMenuItem.items(…)) { Button(role:…) { Task { await commands.perform(…) } } } }`;
- `.accessibilityElement(children: .ignore)`;
- `.accessibilityLabel(<MultiviewTileView's formula, written fresh>)`;
- `.accessibilityValue(isAudible ? "Audio selected" : "Muted")`;
- `.accessibilityAddTraits(isAudible ? .isSelected : [])`;
- `.accessibilityActions { same items }`;
- `.accessibilityIdentifier("multiview-tile.\(index)")`.

The second part, `if isHighlighted`, is `TVTileHighlight` (D3).

**`TVTileHighlight`** `{ let index; let channelName; let scoreText; let sourceName; let isAudible; let isMuted }`:
- a 6 pt white `strokeBorder` plus a bottom-aligned `MultiviewTileChrome`;
- `.allowsHitTesting(false)`;
- the D3 accessibility rule.

**`TVTileButtonStyle: ButtonStyle`** *(parent)* renders `configuration.label`, scaled 0.98 while pressed, with no system focus effect.

**`TVTileStatusOverlay`** `{ let controller }` shows `MultiviewTileStatusView`'s messages (loading / rebuffering / reconnecting text / the failure message / "This stream has ended.") with **no buttons**, written fresh.

**Steps**

- [ ] **1. Write the hosted tests.**
  - **Setup.** `TVMultiviewCommandsTests` is `@MainActor @Suite`. It uses `PlaybackEnv`, `ready()`, then `context(.multiview, limit: MultiviewViewport.televisionLimit)`, and adds `"m1"` and `"m2"` with a `settle()` and a context re-apply after each. Let `first` and `second` be the tile IDs and `e1`/`e2` the engines (`hub.engines[0…1]`, mapped by `loadedChannel`).
  - **`focusChangeOnlyHighlights`:** `focusChanged(to: second)`. Expect:
    - `highlightedTileID == second` and `audibleTileID == first`;
    - `hub.log` and `hub.engines.count` unchanged;
    - `e1.volume == 1` and `e2.volume == 0`.
  - **`clickMovesAudioByVolumeOnly`:** `await click(second)`, then `settle()`. Expect:
    - `audibleTileID == second` and `primaryTileID == first` (captured before; unchanged);
    - `hub.engines.count` unchanged, and no new `hub.log` entry containing `load` or `stop`;
    - each tile's `controller` is identical (`===`) to before;
    - `e1.volume == 0`, `e2.volume == 1`, `hub.liveCount == 2`.
  - **`clickOnTheAudibleTileIsANoOp`:** `click(first)` leaves `hub.log`, the volumes and `audibleTileID` unchanged.
  - **`removingTheHighlightedTileLeavesASaneState`:** `focusChanged(to: second)`, `perform(.remove, second)`, `settle()`, then `reconcile(tileIDs:)` with the current IDs. Expect:
    - `tiles.count == 1` and `highlightedTileID == nil`;
    - `audibleTileID == first`, whose controller is still loaded;
    - `hub.liveCount == 1`.
  - **`menuItemsFollowTileState`:** the three parent cases, plus `.failed` with `canStart: false, hasNext: true` giving `[.tryNextStream, .swapStream, .remove]`.
  - **`performRoutesRemoveAndSwap`:** `perform(.swapStream, first)` gives `pendingSwapTileID == first`; `perform(.remove, second)` gives `tiles.count == 1`.
  - **`TVSurfaceSpikeArgumentTests` (D9):**
    - `parsesFourTiles`: the URL plus `-SpotterSurfaceSpikeTiles 4` gives `tiles == 4`; the flag absent gives `tiles == 1`; the flag with no value gives nil;
    - `rejectsOtherTileCounts(_:)` with arguments `["0", "1", "2", "3", "5", "four"]` gives nil each time (6 executions).
- [ ] **2. Write the UI tests.**
  - **Launch.** `TVMultiviewUITests` (XCUITest; bounded waits and moves) launches with `TVUI.launch(["-SpotterInitialTab", "multiview", "-SpotterMultiviewDemo", "four"])` unless noted. It waits ≤ 10 s for 4 `multiview-tile.*` elements, then calls `TVUI.focusTile(app, index: 0)`: bounded `.down` ≤ 3 from the tab bar, recording the trail, until the focused identifier is `multiview-tile.0` (D1).
  - **`testArrowingHighlightsAndSelectMovesAudio`** (Review Focus 2; review 3):
    1. Tile 0 has focus, value `"Audio selected"`, and `multiview-highlight.0` exists.
    2. `press(.right)`: `tile(1).hasFocus`. `multiview-highlight.1` exists and its label begins with tile 1's channel name; `multiview-highlight.0` is gone. Tile 0 is `"Audio selected"` and tile 1 `"Muted"`. Attach a screenshot.
    3. `press(.select)`: within 3 s tile 1 is `"Audio selected"` and tile 0 `"Muted"`. Tile 1 still has focus, and the four tiles' labels are unchanged (no reload or swap). Attach a screenshot.

    The primary role and engine identity are the hosted test's job, not visible here.
  - **`testArrowingReachesEveryTileAndStaysOnTilesAtTheEdge`:**
    - In Grid: from tile 0, `.right` reaches 1, `.down` reaches 3, `.left` reaches 2. One more `.left` and one more `.down` each leave focus on a `multiview-tile.*` element; record wrap or stop.
    - Switch to Focus layout: navigate up to `"Focus"` and select it. Then, from the tile section, visit every `multiview-tile.0…3` within a bounded budget (≤ 12 presses), with `.right`/`.down`/`.left`/`.up` groups (V8).
  - **`testStopAllAsksThenClears`:**
    1. From tile 0, bounded `.up` until the focused label is `"Stop All"`. Assert no `multiview-highlight.*` exists (highlight cleared when focus left the tiles), then `.select`.
    2. `"Stop all streams?"` exists. Focus the dialog's `"Stop All"` button: the focused element labelled `"Stop All"` while the dialog title exists. Select it.
    3. Within 3 s `"No streams in Multiview"` exists and no `multiview-tile.*` remains.
  - **`testLayoutChangesOnClickOnly`:**
    1. Record `tile(0).frame` and `tile(1).frame`.
    2. Navigate to `"Focus"` (focus only). Both frames are unchanged and `"Grid"` still `isSelected`.
    3. `.select`: within 3 s the audible tile's frame area is larger than every other tile's, and `"Focus"` is `isSelected`.
  - **`testTileMenuOffersSwapAndRemove`** (D4): on tile 0, `press(.select, forDuration: 1.5)`. Menu items titled `"Swap Stream"` and `"Remove"` exist: query cells and `Other` elements by label, as in 7B A2, not only buttons. `"Retry"` does not exist. `.menu` closes the menu, and focus is back on `multiview-tile.0`.
  - **`testRemovingTheFocusedTileKeepsFocusOnATile`:**
    1. Focus tile 1 and long-press. Focus the `"Remove"` item (bounded) and select it.
    2. Within 3 s exactly 3 `multiview-tile.*` elements exist.
    3. The focused element's identifier begins with `multiview-tile.`, and its highlight element exists.
    4. Exactly one tile has value `"Audio selected"`.
  - **`testEmptyStateOffersBrowseGames`** (launched with `-SpotterInitialTab multiview` only):
    1. `"No streams in Multiview"` exists. Bounded `.down` from the tab bar focuses `"Browse Games"`.
    2. `.select`: `tabBars.buttons["Games"]` is the selected tab by content, since tab buttons never report `isSelected` (7B Task 7 gotcha). The oracle is that any `card.*` or `hero.*` identifier exists.
  - **`TVSpikeUITests.testFourLoopbackTilesPlay`:** Step 6.
- [ ] **3. Red.**
  - `-only-testing:SpotterTVTests/TVMultiviewCommandsTests` and `…/TVSurfaceSpikeArgumentTests` give a **compile red**: `TVMultiviewCommands` / `TVTileMenuItem` not in scope, and no `tiles` member on `Value`.
  - `-only-testing:SpotterTVUITests/TVMultiviewUITests` gives **7 failures**. Record each first failing assertion. Expected: no `multiview-tile.*` (placeholder tab); the empty test fails on the missing `"No streams in Multiview"`.
  - `-only-testing:SpotterTVUITests/TVGamePageUITests` (after the §5 retarget, before the implementation) gives exactly `testNonBestRowAddUsesTheRowsAddAction` failing on the missing `multiview-tile.0`. The other 4 pass.
- [ ] **4. Implement** per Interfaces, the 7 memberships and the `TVRootView` changes.
  - `plutil -lint` the pbxproj.
  - Grepping `buttonStyle(.plain)\|GeometryReader\|AnyView\|ScaledMetric` in `SpotterTV/Features/Multiview` must be empty.
  - Add the new required identities to `test-tv.sh`.
- [ ] **5. Green, plus the VERIFY branches.** Record each outcome in the handoff.
  - **Unit:** `TVMultiviewCommandsTests` 6/6; spike-argument +2 functions / +7 executions. Totals **37 / 50** (29/37 + 8/13).
  - **UI:** `TVMultiviewUITests` **7**, `TVGamePageUITests` 5/5 (retargeted). Total **26** (19 + 7). `tv-spike: NOT RUN` is still printed.
  - **Other gates:**
    - §4.2 gives 97, §4.3 gives 175, §4.4 is clean;
    - `rules-check` gives 17 + 1;
    - `test.sh` counts are equal to `BASE_*`;
    - `TVShellUITests` is still green (D1).
  - **VERIFY branches:**
    - **V1 Button style.** If `tile(0).hasFocus` never becomes true (the custom style is unfocusable), or the context menu never appears on it:
      - switch to `.buttonStyle(.card)`, and move `TVTileHighlight`'s border and chrome **into** the label (the card's lift would otherwise detach the sibling overlay);
      - keep `multiview-highlight.<i>` visible to XCUITest by applying it as an `.overlay` on the Button (outside the label, so outside the `.ignore` scope), which then lifts with the card. If the AX tree still can't expose it, use the capture as the sole visual proof and record that weaker evidence for the reviewer;
      - record the lift and any overlap between neighboring tiles.
    - **V2 Initial focus.** If Down from the tab bar lands on the control bar, one more `.down` must reach `multiview-tile.0`. If it lands on another tile:
      - add `.prefersDefaultFocus(true, in: ns)` on tile 0 inside a `.focusScope(ns)` around the tile section;
      - only if that fails, an `onAppear` claim gated to `focusedTileID == nil && <tab bar not focused>`, which is not observable in SwiftUI, so prefer the scope.
      - Re-run `TVShellUITests` after any change.
    - **V3 Focus binding.** If `tile(1).hasFocus` is true but `multiview-highlight.1` never appears, `.focused` is attached to the wrong view (label/surface instead of the Button). Fix it; never weaken the assertion.
    - **V4 Highlight on leaving.** When focus moves to the bar, `focusChanged(to: nil)` must clear the highlight (asserted in `testStopAllAsksThenClears`).
    - **V5 Sections.** Up from the top tile row reaches the bar, and Down from the bar returns to a tile. If not, check that the bar is full-width and that the tile `layout` container (not each tile) carries `.focusSection()`.
    - **V6 Context menu on the tile.** If long-press shows no menu with either style, the accessibility actions stay. Report the remote-reachable tile menu requirement as **blocked** to the reviewer; don't retarget a test so it passes (7B A2).
    - **V7 Tab-bar color scheme.** Inspect `multiview-four-forced-light.png`. If `.toolbarColorScheme(…, for: .tabBar)` has no effect on tvOS, record it (the system tab bar hides over content); the tiles and bar must still be dark.
    - **V8 Focus layout reach.** If a small strip tile is unreachable in Focus layout, wrap the strip in its own `.focusSection()` inside the tile section. If `MultiviewFocusLayout` places tiles where geometric focus can't reach, record it and give the strip an explicit `HStack` section.
    - **Flake guard:** repeat 3 times; widen only test waits, never product timing.
- [ ] **6. Four real engines on the agent sim** (Review Focus 5, finding 8; **non-gating**).
  - **Harness changes:**
    - `TVSurfaceSpikeArgument.Value` gains `tiles: Int` (D9).
    - With `tiles == 4`, `TVSurfaceSpikeView` keeps one coordinator, retained in the same way.
    - Its `.task` runs, in order: `start()`, `restrictSources`, `applyContext(selectedTab: .multiview, …, visibleLimit: televisionLimit)`.
    - It then calls `await addToMultiview(…)` four times, one per request, on channels `spike-0…3` with names `"Spike 0…3"` and the same fixture URL, re-applying the context after each.
    - The 7B cancellation/teardown guard runs before and after each await. Teardown is `stopAllTiles()` under the Multiview context.
    - It renders `MultiviewGridLayout { ForEach(visible) { PlaybackSurface + top-leading Text "spike-status-<i>" } }`, `.ignoresSafeArea()`.
    - The status format is unchanged: `"<status> · <role> · audio <ok|failed> · seen: …"`.
  - **Fixture:** the 7B Task 6 Step 5 fixture, with the same commands and checks.
  - **Runner A** (`TEST_RUNNER_SPOTTER_SPIKE_URL=… xcodebuild test … -only-testing:SpotterTVUITests/TVSpikeUITests`; expected **2 passed, 0 skipped**, since the existing single-surface case reruns too):
    - launch `["-SpotterSurfaceSpike", url, "-SpotterSurfaceSpikeTiles", "4"]`;
    - within 30 s, each `spike-status-<i>`'s **first field** equals `playing`, never a `contains` (7B A1);
    - exactly one second field equals `primary`;
    - no `audio failed`;
    - take attachments `four-a-1` and `four-a-2`, 2 s apart, and re-check the same status conditions at both.
  - **Runner B:** `simctl`, §4.5 guard, PID liveness between two `simctl io … screenshot`s, both read off the images.
  - **Measurement (D7):**
    - originals only;
    - the controls first (identical frame scores 0, black fails, advancing fixture passes);
    - per quadrant, `YAVG` and the difference `YAVG`, recorded for both runners, plus the visible pattern displacement per tile.
  - **Record:**
    - append to the spike record the commands, statuses, the 4×2 metrics per runner, PIDs, the caveats (audio ok ≠ audible; one synthetic feed, not four provider streams, a connection cap, hardware decode, thermals or HDMI audio) and the exact verdict: "four engine instances on one synthetic HLS feed on the simulator: <played with advancing non-black video in all four tile regions and one primary | inconclusive: <reason>>";
    - images go to `docs/screenshots/phase-7/7c/spike-four/` (resized, labeled).
  - **Inconclusive** never blocks and is never relabeled as a pass. Harness faults are repaired and rerun, as in 7B A1. Stop both background jobs on every exit.
- [ ] **7. Captures** (§4.6, `--tv --wait 3`, each with `-SpotterDemoContent -SpotterInitialTab multiview`, into `docs/screenshots/phase-7/7c/`):
  - `multiview-four.png` (`four`);
  - `multiview-focus.png` (`focus`);
  - `multiview-connection-limit.png` (`connection-limit`; the 509 message is readable on tile 1);
  - `multiview-empty.png` (no Multiview demo);
  - `multiview-four-forced-light.png` (`-SpotterPhase5Demo appearance-light -SpotterMultiviewDemo four`; tiles and bar stay dark);
  - the exported `TVMultiviewUITests` attachments in `…/7c/ui/`. The highlight on the focused tile must be visible in the `testArrowing…` attachment.

  Note that a clean-install capture has focus on the tab bar, so no tile is highlighted. Say so in the record, and rely on the UI attachments for the highlight.
- [ ] **8. Commit(s).** Run §4.4 after each.
  ```bash
  git add SpotterTV SpotterTVTests SpotterTVUITests Spotter.xcodeproj scripts/test-tv.sh docs/screenshots/phase-7/7c AGENTS.md docs/superpowers/plans
  git commit -m "feat(tv): four-tile Multiview where focus highlights and click moves audio"
  git add "SpotterTV/Preview Content" SpotterTVTests/TVSurfaceSpikeArgumentTests.swift SpotterTVUITests/TVSpikeUITests.swift scripts/test-tv.sh \
    docs/superpowers/verification/2026-11-24-phase-7-surface-spike.md docs/screenshots/phase-7/7c/spike-four AGENTS.md
  git commit -m "test(tv): four engine instances on one loopback feed on the agent TV (non-gating)"
  ```
  - **Commit split:** if the spike-argument tests are needed for the first commit's `test-tv.sh` identities, land Step 6's parser part with the first commit and only the evidence with the second. Every commit must build and be test-green.
  - **Decision log**, written from observations:
    - "Phase 7 Task 9: TV Multiview audio is click-to-select through `TVMultiviewCommands`. Focus only sets `highlightedTileID`; click calls `selectAudio` (volume-only, stable primary, no reload; fake volumes 0/1 asserted).
    - Tiles are Buttons with `<TVTileButtonStyle | .card>`, `.focused` bound by tile ID, and initial focus via `<defaultFocus | focusScope>`, with no forced claim (D1). The teams/score strip and the white border render only on the highlighted tile (`multiview-highlight.<i>`, a DEBUG-demo AX oracle).
    - Retry / Try next stream / Swap Stream / Remove live in the tile context menu and its accessibility actions; there is no Play audio item (D5).
    - The `multiview-placeholder` oracle is removed (the game-page Add test reads `multiview-tile.0`).
    - Four-up: <verdict>. The one-constant fallback is `televisionLimit = 2` (`setVisibleLimit` accepts only 2 and 4)."
  - **Gotchas:** V1/V2/V5/V8 outcomes.

---

## Task 10: Swap picker and the Multiview-full chooser

**Files**
- Create `SpotterTV/Features/Multiview/`: `TVReplacementChooser.swift`, `TVStreamPicker.swift`, `TVGameStreamChoices.swift`, `TVStreamChoiceRow.swift`, `TVSwapDismissal.swift`.
- Modify:
  - `SpotterTV/App/TVRootView.swift`:
    - `.sheet(item: MultiviewPresentation.admission(coordinator:, presenter: .root)) { TVReplacementChooser(addition: $0).id($0.id) }` *(parent)*;
    - the `runPlaybackDemo` Multiview branch gains `await coordinator.presentMultiviewDemoInteraction(s)` after the seed (matching iOS `RootTabView`).
  - `SpotterTV/Features/Player/TVPlayerView.swift`: the same sheet with `presenter: .player`, attached to a **different** view than the stream-info sheet (V10).
  - `SpotterTV/Features/Multiview/TVMultiviewView.swift`: `.sheet(item: TVSwapDismissal.binding(coordinator:)) { TVStreamPicker(tileID: $0.tileID) }`. This is **not** `MultiviewPresentation.swap`.
- Share (`…0104`): `Features/Multiview/MultiviewPickerContent.swift` (→ 98).
- Create `SpotterTVTests/TVSwapDismissalTests.swift`.
- Modify `SpotterTVUITests/TVMultiviewUITests.swift`, `SpotterTVUITests/TVPlayerUITests.swift`, `scripts/test-tv.sh` and `AGENTS.md`.

**Interfaces**

*Consumes (parent):* `MultiviewAddition`, `confirmReplacement(additionID:tileID:)`, `confirmAddition(additionID:)`, `cancelAddition(id:)`, `replace(tileID:with:)`, `clearSwapRequest()`, `pendingSwapTileID`, `MultiviewPickerRoute`, `MultiviewPickerContent.occupiedChannels(_:excluding:)`, `.currentGame(…)`, `.otherGames(…)`, `.content(matches:fallback:)`, `.fallbackRequest(_:selecting:)`, `PlaybackRequest.selected(game:match:matches:)`, `queue.loadableRemainingCandidates`, `ChannelLogoView`, `ScheduleStore`, `MatchStore`.

*Produces:*

```swift
enum TVSwapDismissal {
    /// True iff the dismissed picker is the one still pending (review 5: a stale A never clears a newer B).
    static func shouldClear(pending: UUID?, dismissedTileID: UUID) -> Bool
    /// Like `MultiviewPresentation.admission`: captures the presented tile ID when evaluated; nil set clears only
    /// if `shouldClear(pending: coordinator.pendingSwapTileID, dismissedTileID: captured)`.
    @MainActor static func binding(coordinator: PlaybackCoordinator) -> Binding<MultiviewPickerRoute?>
}
```

**`TVReplacementChooser`** `{ let addition: MultiviewAddition }` *(parent)* is a `NavigationStack { List { … } }` with:
- "Incoming: <name>" (headline);
- one of "Multiview is full (N streams). Choose one to replace." / "There is room again, so this stream can simply be added.";
- the section "Replace" with one `Label(name, systemImage: "arrow.left.arrow.right")` button per **visible** tile, or "Add" with `Button("Add to Multiview", systemImage: "plus")`;
- a final row `Button("Cancel") { cancelAddition(id:) }` (D6);
- `.navigationTitle(isFull ? "Multiview Is Full" : "Add to Multiview")`;
- no hidden-stream line;
- the content as one `.focusSection()`, with default focus on the first Replace/Add button (`.defaultFocus`; V9 ladder).

The confirm calls are as on the phone.

**`TVStreamPicker`** `{ let tileID: UUID }` mirrors `MultiviewStreamPicker`'s logic *(parent)*:
- title "Swap Stream", a final `Button("Cancel") { dismiss() }` row, and the "No Other Streams" `ContentUnavailableView` with the parent's copy;
- `.onChange(of: tile == nil) { if $1 { dismiss() } }`;
- choose = `dismiss()`, then `replace(tileID:with:)`.

Every dismissal goes through `TVSwapDismissal.binding`.

**`TVGameStreamChoices`** and **`TVStreamChoiceRow`** *(parent)* are the TV versions of `MultiviewGameStreamPicker` and `MultiviewStreamRow`, using default list buttons (focus-visible). The unavailable copy is "Already in Multiview" (row disabled); the logo comes from `ChannelLogoView`. Each row has `.accessibilityIdentifier("swap-choice.<gameIndex>.<rowIndex>")` (non-visible).

**Steps**

- [ ] **1. Write the tests.**
  - **`TVSwapDismissalTests`** (`@MainActor @Suite`, `PlaybackEnv` with 2 tiles under the Multiview context):
    - `shouldClearOnlyForThePresentedTile`: `(pending: B, dismissed: A)` is false; `(B, B)` is true; `(nil, A)` is false.
    - `staleSwapDismissalNeverClearsNewerPicker`:
      1. `requestSwap(A)`, then `let stale = binding(coordinator:)` (captures A).
      2. `requestSwap(B)`, then `stale.wrappedValue = nil`.
      3. Expect `pendingSwapTileID == B`.
    - `presentedSwapDismissalClearsItAndTouchesNoEngine`:
      1. `requestSwap(B)`, then `binding.wrappedValue?.tileID == B`.
      2. Set it to nil: `pendingSwapTileID == nil`.
      3. Tiles, `audibleTileID` and `hub.log` are unchanged.
  - **UI** (`-SpotterInitialTab multiview` unless noted):
    - **`TVMultiviewUITests.testReplacementChooserHoldsFocusUntilMenu`** (Review Focus 3) *(parent)*:
      - launch `replacement`; `"Incoming: Demo Sports 5"` exists;
      - for each of `[.down, .down, .down, .down, .right, .right, .left, .up, .up]`, press it and then assert:
        - the focused label begins with `"Demo Sports"` or equals `"Cancel"`;
        - its identifier does not begin with `multiview-tile.`;
        - its value is neither `"Audio selected"` nor `"Muted"`;
      - `"Cancel"` was focused at least once (it is reachable);
      - `press(.menu)`: the incoming text is gone ≤ 3 s, and exactly 4 `multiview-tile.*` remain, with labels unchanged from before the chooser.
    - **`testChooserCancelButtonCancels`** *(parent)*: bounded navigation to `"Cancel"`, then select. `"Multiview Is Full"` is gone and 4 tiles remain with unchanged labels.
    - **`testSwapPickerOpensAndMenuCancels`** *(parent)*: launch `swap`; `"Swap Stream"` exists; `press(.menu)`; it is gone ≤ 3 s, and 2 tiles remain with labels unchanged.
    - **`testSwapPickerChoiceReplacesOnlyThatTile`** (D8):
      1. Launch `swap` and record both tile labels.
      2. Bounded navigation to the first enabled `swap-choice.*` row, recording its channel name, then select.
      3. The picker is gone, `tile(0)`'s label begins with that channel name, and `tile(1)`'s label is unchanged.
    - **`testTileMenuSwapOpensThePicker`** (D4): launch `four`, focus tile 2, long-press, select `"Swap Stream"`; `"Swap Stream"` (title) exists. `press(.menu)`: the picker is gone and focus is on a `multiview-tile.*`.
    - **`TVPlayerUITests.testMenuOnTheChooserReturnsToThePlayer`** (carried from 7B D13/Q6) *(parent)*:
      1. Launch `["-SpotterMultiviewDemo", "four", "-SpotterOpenGame", TVUI.liveGameID]`.
      2. Select Watch; `"tv-player"` exists. Focus `"Add to Multiview"` and select it; `"Multiview Is Full"` exists.
      3. Press each of `[.down, .down, .right, .left, .up]` and assert the focused label begins with `"Demo Sports"` or equals `"Cancel"`. It is never `"Close player"`, `"Pause"` or `"Play"`, nor any other player control.
      4. `press(.menu)`: `"Multiview Is Full"` is gone ≤ 3 s, `"tv-player"` existed at every bounded poll, and `"Pause"` exists with value `"Playing"` (the same playing controller; its identity is the 7B hosted test's job).
- [ ] **2. Red.**
  - `-only-testing:SpotterTVTests/TVSwapDismissalTests` gives a compile red: `TVSwapDismissal` not in scope.
  - The UI runs `…/TVMultiviewUITests` and `…/TVPlayerUITests` give **6 named failures**: no `"Incoming: …"` (no sheet attached), no `"Swap Stream"` title, and so on. The 7 Task 9 tests and 8 player tests still pass. Record each first failing assertion.
- [ ] **3. Implement** per Interfaces and the membership (98).
  - Run `plutil -lint`.
  - Add the identities to `test-tv.sh`.
  - Grepping `MultiviewPresentation.swap` in `SpotterTV` must be empty.
- [ ] **4. Green, plus the VERIFY branches.**
  - **Unit:** `TVSwapDismissalTests` 3/3; totals **40 / 53**.
  - **UI:** `TVMultiviewUITests` 7 + 5 = 12, `TVPlayerUITests` 9; totals **32**.
  - **Other gates:** §4.2 gives 98; §4.3 and §4.4 are clean.
  - **VERIFY branches:**
    - **V9 Focus trap (fix-class).** If any press focuses a tile or a player control, give the chooser content `.focusSection()` plus `.focusScope(ns)` with `.prefersDefaultFocus` on the first button, and rerun. A reachable control behind a modal is a correctness bug: never relax the assertion.
    - **V10 Two sheets on the player.** The admission sheet sits on the player's root `ZStack` and the stream-info sheet on its inner content (or vice versa). Both must present; the 7B test `testMenuFromStreamInfoReturnsToThePlayer` must stay green.
    - **V11 One chooser presenter.** With a player up, the root's `.root` presenter returns nil (shared logic). Confirm there is never a doubled sheet: one `"Multiview Is Full"` element.
    - **V12 Titles.** If `"Multiview Is Full"` or `"Swap Stream"` is missing from the AX tree, replace the navigation title with a header `Text` (D6), with the same strings.
    - **V13 Menu on the swap sheet.** Menu must reach `TVSwapDismissal.binding`'s setter (the hosted test plus a UI `pendingSwapTileID`-free outcome: the picker is gone and a second tile-menu Swap opens it again; add that as a final leg of `testTileMenuSwapOpensThePicker`).
- [ ] **5. Captures** (§4.6): `chooser.png` (`replacement`), `swap-picker.png` (`swap`), and the exported `TVMultiviewUITests` and `TVPlayerUITests` attachments of this task (tile menu, chooser over the player) in `…/7c/ui/`. Read each image.
- [ ] **6. Slice gate:** §6.
- [ ] **7. Commit**, then §4.4:
  ```bash
  git add SpotterTV SpotterTVTests SpotterTVUITests Spotter.xcodeproj scripts/test-tv.sh docs/screenshots/phase-7/7c AGENTS.md docs/superpowers/plans
  git commit -m "feat(tv): swap picker and a focus-holding Multiview-full chooser with ID-scoped dismissal"
  ```
  - **Decision log:**
    - "Phase 7 Task 10: the TV swap picker uses `TVSwapDismissal.binding`, which captures the presented tile ID; a stale A dismissal never clears a newer B. `MultiviewPresentation.swap` is unused on TV (gate grep), and the shared file is unchanged.
    - The chooser presents from the root (`.root`) or from the player (`.player`), with default focus on the first Replace. Arrows never leave the sheet (`<focusSection | +focusScope>`), Cancel is a list row, and Menu cancels only the addition: over the player, the same controller keeps playing.
    - Demo interactions (`replacement`, `swap`) run on TV."
  - **Gotchas:** V9–V13 outcomes.

---

## 6. Slice 7C exit gate (before the implementation reviewer)

- [ ] `scripts/release-check.sh "$(mktemp -d)"` gives **15 PASS** (`tv-demo-strings`: `SpotterMultiviewDemo` and `SpotterSurfaceSpikeTiles` absent from Release).
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` exits 0 with unit **40 / 53**, UI **32**, 0 skipped, and the `tv-spike: NOT RUN` line. These are minima: the identities are exact from the actual inventory.
- [ ] `scripts/test.sh`: package `BASE_PKG`, hosted `BASE_HOSTED` (unchanged), `TEST SUCCEEDED`. An exit of 149 only for the documented owner-sim state, reported as such. `swift test --package-path SpotterKit` = `BASE_PKG`.
- [ ] `scripts/rules-check.sh` gives 17 PASS + 1 INFO.
- [ ] §4.2 (98; `…0133` 4; resources 3), §4.3 (175, no TV paths), §4.4 (allowlist, no untracked files, `SpotterKit`/`Spotter`/`SpotterTests` diff empty, no `MultiviewPresentation.swap` in `SpotterTV`).
- [ ] The zero-match filter was exercised once and not reported as a pass.
- [ ] Four-up record present with an honest verdict (pass or inconclusive; non-gating).
- [ ] The agent TV is left booted and dark. No owner simulator or device was touched, other than `test.sh`'s existing in-place iPhone mirror.
- [ ] Parent plan Task 9/10 checkboxes are updated as the tasks land.
- [ ] `AGENTS.md`:
  - the Status row is *not* marked "7C landed" until implementation review and integration;
  - Decision-log entries for Tasks 9 and 10;
  - Gotchas.
- [ ] **Handoff to the orchestrator:**
  - the counts;
  - which deltas were taken (D1–D11) and the §0 outcomes;
  - the VERIFY outcomes V1–V13;
  - the four-up verdict;
  - carried items:
    - Task 12 owns the `search-placeholder` removal and the joined loopback Source → Search → player flow (7B A5);
    - Task 15 owns the VoiceOver / Reduce Motion pass over the tiles, including whether the DEBUG-only highlight oracle hides anything VoiceOver needs;
    - Task 17 owns the owner hardware 2 → 4 real-stream run and audible audio;
    - the fallback to 2 tiles is a one-constant change, not ordered.

---

## 7. Commit shape

1. `docs(phase7): slice 7C execution plan` (after the plan review; §0 filled).
2. `feat(tv): four-tile Multiview where focus highlights and click moves audio` (Task 9 Steps 1–5 and 7, the §5 retarget, the captures, AGENTS).
3. `test(tv): four engine instances on one loopback feed on the agent TV (non-gating)` (Task 9 Step 6 evidence; the parser part may ride in commit 2, see Step 8).
4. `feat(tv): swap picker and a focus-holding Multiview-full chooser with ID-scoped dismissal` (Task 10).
5. Review-fix commits, if any (`fix(tv): …`), each green and boundary-clean.

---

## 8. Open questions

- **Q1 (reviewer):** D3. Is a sibling highlight element, exposed to accessibility only under DEBUG `-SpotterDemoContent`, an acceptable *rendering* oracle for "the highlight shows on the focused tile"? Alternative: always expose it. That duplicates the readout for VoiceOver. A second alternative is to rely on screenshot inspection alone, which is weaker.
- **Q2 (reviewer):** D4. Should the tile-menu remote tests move into Task 9, with the Swap Stream item briefly unpresented between commits 2 and 4 (branch-internal only)? Or should the parent order stand, with the menu UI tests all in Task 10?
- **Q3 (reviewer):** D6. Should Cancel be a list row in both sheets instead of a toolbar `.cancellationAction`, pending V12 on titles?
- **Q4 (reviewer):** D7. Is the per-quadrant 800×450 center crop with the 7B thresholds and controls adequate for "four advancing tile regions"?
- **Q5 (reviewer/owner):** D10. Is a gate grep enough to forbid `MultiviewPresentation.swap` in `SpotterTV`, or should `rules-check.sh` gain a `tv-no-unscoped-swap` check? That would make it 18 PASS, and the script would join the allowlist.
- **Q6 (owner, copy):** no new user-visible strings are introduced. Every TV string reuses the phone's copy, with "Try next stream" (7B) reused in the tile menu. Please confirm the menu omits "Play audio" (D5).
