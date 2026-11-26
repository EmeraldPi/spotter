# Phase 7 Slice 7E — Execution Plan (focus + accessibility audit, release proof, owner smoke, whole-branch review)

> **For the coding subagent (`claude-agent/sonnet`):** work task by task, in order, in the worktree `/Users/connor/Documents/GitHub/spotter/.worktrees/phase-7e` (branch `phase-7e`, cut from `phase-7-tvos` at `561edc3`, which contains landed 7A–7D). Steps use checkboxes.
> - Once the plan reviewer has accepted this plan and its amendments are folded into §0, **commit this plan file first** (`docs(phase7): slice 7E execution plan`).
> - After that, commit after each task (§7 lists the commits).
> - The orchestrator merges **only** into `phase-7-tvos`, and only after the implementation review (`openai/gpt-6-luna#max`). Never merge into `main`: `phase-7-tvos` → `main` waits for the owner's acceptance of the whole phase.

**Parent plan:** `docs/superpowers/plans/2026-11-24-phase-7-tvos.md`, Slice 7E (Tasks 15–18). **Where this file and the parent disagree, this file wins for 7E.** §2 lists every disagreement and its reason. Interfaces copied from the parent are marked *(parent)*.

**Spec:** `docs/superpowers/specs/2026-11-23-spotter-tvos-design.md` §9 (focus/AT baseline: VoiceOver, Full Keyboard Access, Reduce Motion, Differentiate Without Color on the agent TV; `ax-audit` where supported; hardware feel joins the owner's pass) and §10 (risk 3: 4-up on hardware non-gating; focus edges owned by 7E, owner's VoiceOver/focus pass is the gate).

**Phase review:** `2026-11-24-phase-7-tvos-REVIEW.md`. Finding **7** drives Task 15; findings **8** and **9** drive Tasks 16–17; finding **10** applies to the bookkeeping. Carry-overs from the 7A–7D slices are listed in §3.

**Planner:** `claude-agent/opus`. **Plan reviewer:** `openai/gpt-6.2-astra`.

---

## 0. Review amendments

Folded from `2026-11-24-phase-7e-slice-REVIEW.md` (ACCEPT WITH CHANGES, `6bdbef8`, `openai/gpt-6.2-astra`, 2026-11-25). These supersede §§1–7 where they conflict.

**Rulings**

- **Q1 (D2/D7).** Fix the selected choice now: one always-visible, decorative `checkmark` glyph in `TVChoiceButtons` (button name and selected trait unchanged; the glyph is `accessibilityHidden`). It is verified **visually** (same-button crops before/after selection at the same focus state, inspected attachments), never by requiring a hidden AX child. **D7's Search padding is NOT fixed:** it stays an owner cosmetic note with the license title/focus and stream-info title truncation. The D7 commit (#3) is removed. A cosmetic item is promoted only if the audit demonstrates a fix-class failure.
- **Q2 (D5).** Add the 18th rules check `tv-no-unscoped-swap`, scoped to TV Swift sources (literal and escaped match). Clean pass plus a negative control that fails *that* rule, injected in a **disposable copy**, never the live worktree. The four OS seams stay pinned independently.
- **Q3 (D6).** On the **final** build rerun the single-surface spike (real selector `TVSpikeUITests/testLoopbackStreamPlaysWithAudio`; the draft's `testOneLoopbackSurfacePlays` does not exist) and all three `TVLoopbackUITests` methods, each in its own `xcodebuild`, exact allowed fixture, `TEST_RUNNER_SPOTTER_LOOPBACK_HELD` plus the held socket for the cancel-during-check case. Record identity, build revision, one execution, zero skips/failures, exit and fresh bundle per method; full-resolution luma controls + motion gates for the two video cases. The earlier independent simctl runner stays earlier evidence. **No routine four-up rerun** (repeat the affected probe only if a fix touches four-up rendering/lifecycle; keep Runner B's non-pass visible).
- **Q4 (D8).** One `openai/gpt-6-luna#max` dispatch (orchestrator's, not mine) covers both scopes later: base + candidate SHAs, both diffs, the draft record. D6 runs on the candidate before final acceptance; if review fixes land, affected AT, D6 and parent gates rerun and the reviewer closes findings on the new SHA. A pending review section is fine while working, not at merge.
- **Q5 (D4).** Isolated, method-filtered, serial AT runs on the canonical agent TV are accepted. Validate the exact env selector; check all three real method identities; exclude the class from default totals. Snapshot the **actual initial state** first; register cleanup before mutating; independently restore and verify even on failure/early exit; restore the original value or absent key, not blindly `NO`. A defaults round trip alone does not show the OS or Spotter consumed the setting: require an effective switch/app observation and record the mechanism per setting. If activation, effective exercise or restoration cannot be confirmed, report which failed and stop further runs on uncertain simulator state.
- **Q6.** No preapproved system exclusions. Only an observed, reproducible issue on system-owned chrome may be excepted; record screen, runtime, hierarchy/element discriminator, audit type, reason and attachment. The handler leaves all unmatched issues reportable. A tab bar, sheet or keyboard container is not itself an exception: our tab label, editor field, sheet controls and focus path stay in scope.
- **Q7.** The nine-row owner checklist's result cells stay blank. Ask for: TV bundle ID, the player/reorder/stepper copy, disposition of all deferred cosmetics; name device VoiceOver/focus and Siri Remote feel. Hardware smoke/thermals do not block slice integration; the owner decides phase acceptance. Never install on the owner's TV.

**Task 15 amendments**

- *Audit verdict reproducible.* Zero issues from a successful audit = **Branch A**. A Games-only system finding is not proof the API can't audit any app screen: try the real audit on every planned screen, and classify each as **clean**, **app issues**, **observed system-only** (run the fallback on that screen), or **API unsupported**. Keep the raw issue observation before filtering. A transient timeout, hidden player chrome, wrong route or failed assertion is neither unsupported nor a pass. Establish visible player controls before the player audit and verify what was audited. Document every unresolved app issue, including those outside the fix boundary.
- *Fallback.* Keep the 18 screen tests (disclosure on the license path). Enumerate expected app controls/destinations per fixture; verify labels and a bounded focus/actionable path, incl. secure fields, toggles, off-screen rows. A sweep sees only what AX exposes and cannot prove a missing control exists. Search: prove entry by typing through the inline keyboard and observing field/results, never by requiring `searchField.hasFocus`.
- *AT.* Repeat affected screen exercises under **each** effective setting, incl. Differentiate Without Color on the 7D surfaces. Record screen × setting, exercised action, evidence, restoration, named owner gap. Distinguish visible audible-state cues from an AX value, and the production tile-button readout from the DEBUG-only highlight. D3: inspect app-defined motion incl. shared UI used on TV; a grep or system lift is not a Reduce Motion exercise. Pin five production appearance sites, not system appearance.
- *Eight remote scenarios with real oracles* (new method names where noted):
  1. Featured and league row ends (2 tests): identify the expected **last** fixture card and show progress to it; every move stays in the target row; one more Right leaves the last card focused.
  2. Checkmark: controlled same-button crops before/after selection at the same focus state, inspected attachments showing the glyph moved in both groups (Game-page kinds, Settings appearance); independently assert button label and selected state. Never expose the decorative symbol to VoiceOver.
  3. Swap Cancel: click the focused Cancel **row**, verify dismissal and the whole ordered assignment list unchanged. Exactly-one chooser (root **and** over-player): count one unique scoped presentation marker/title of one element type; one Menu clears the chooser and reveals the underlying surface with no second chooser.
  4. Failed-tile menu: `Limited Sports 2` + its backup queue from `PlaybackPreviewData.multiviewRequests`; wait for the failure readout; require the **specific** Retry/Next availability for that fixture plus Swap/Remove; compare a healthy tile; return focus. No vacuous "and/or". A broken seeded route is a finding, not a placeholder.
  5. Stop All: confirm, verify empty state **and** Browse Games focus. Pin: click `Always Use for …` on non-best `ABC HD`, re-find by channel identity after re-ranking, verify `pinned` and the inverse action. Wrong Game: observe it present while the menu is open, select it on a fresh session, verify the target disappears while another remains. May extend existing tests or be separate methods; the count is not frozen at eight.
- *Traceability and landings.* Parent action → exact existing/new method → assertion/attachment. Chooser-over-player focus landing is **Add to Multiview** (Pause/"Playing" is a state assertion). Observe an actual confirmed source deletion and record the focus. Keep code-only refusal-alert reasoning distinct from observed dismissal. List each landing for the owner's VoiceOver pass. Keep interaction evidence separate from speech/AT evidence. Only executed tests count; unexercised cases go in gaps.
- *Staging.* Remove the D7 edit/commit. Stage each change and its evidence deliberately (no broad `git add SpotterTVUITests scripts/test-tv.sh …` in the D2 commit).

**Task 16 amendments**

- Save **named** derived-data paths. iOS boundary: landed 7D evidence reports 176 compiled iOS files = **175 repository paths + 1 generated** (`GeneratedAssetSymbols.swift`); compare the exact repository set and account for generated paths separately. Compare TV-owned disk/compiled sets, the `…0104` shared Swift subset vs the approved inventory and `…0104` entries (116 Swift + 3 separately checked resources), and `…0133`'s four identities. Untracked-source checks include `SpotterKit`. Keep the exact five iOS paths with hunk inspection, four OS seams, 9+6 Release, **18** rules + INFO.
- Eight clean-install final captures use explicit demo/tab args; inspect actual content; repeat affected captures after visual fixes. Agent-TV `simctl ui appearance` is unsupported: record actual state and limits, never claim forced-dark restoration. A mirror-only exit 149 is reported with real passing counts and the failed mirror, never whole-script green.

**Tasks 17–18 amendments.** Checklist result cells blank, with explicit actions for each unavailable interaction (keyboard traversal, deletion/refusal landings, system appearance vs forced preference), linked to the matrix. Record shape: commands/exits/counts/NOT RUN, release and rules, five Review Focus rows, seam suites, boundaries, VERIFYs, only inspected images, findings/dispositions, per-claim producer **or named gap**; stable exported attachments or precise artifact references; historical evidence dated and distinguished from final-build runs. HDMI sound, real recovery, hardware decode/heat and OS storage purge stay unverified. No `Done` before owner acceptance; only the orchestrator marks 7E landed. Baseline counts are expectations, not substitutes for measured identities.

**Commit shape (replaces §7 items 2–3):** (2) `fix(tv): show the selected choice with a checkmark, not tint alone` (D2 + its focused tests/evidence only); no D7 commit.

---

## 1. Worktree state (read-only probes, 2026-11-25)

| Probe | Result | Consequence |
|---|---|---|
| HEAD / status | `561edc3`, clean, branch `phase-7e` | baseline. Task 0 checks `git merge-base --is-ancestor 561edc3 HEAD` |
| `test-tv.sh` registry | `TV_UNIT_REQUIRED` 58 functions / 79 executions; `TV_UI_REQUIRED` **50** tests (AGENTS.md says 49; the 50th is the Q7 fix `testInvalidAddressShowsTheErrorAndCancelStillCloses`). Gated: `TVSpikeUITests` (2), `TVLoopbackUITests` (3 methods, existence-checked) | Task 0 re-measures from a real run; these are minima |
| iOS baselines (AGENTS 7C/7D) | package **657**, hosted **468** | Task 16 compares; the parent's "660 / 467+1" predates 7A measurement and is superseded |
| `release-check.sh` | 9 iOS + 6 `tv-*` = **15 PASS** | unchanged unless a check needs fixing |
| `rules-check.sh` | 10 pattern checks + `engine-product`, `hosts`, `kit-os-branches`, `shared-os-branches`, `tv-no-idiom`, `tv-app-wiring`, `tv-manifest-exists` = **17 PASS + 1 INFO**. 7C Q5 (`tv-no-unscoped-swap`) was **not** added | D5 proposes adding it → 18 PASS + 1 INFO |
| `SHARED_OS_BRANCHES` | exactly the four parent seams | Task 16 asserts set equality |
| `git diff --stat main -- SpotterKit` | empty | Task 16 boundary |
| `git diff --name-only main -- Spotter SpotterTests` | exactly the parent's five paths | Task 16 boundary |
| Appearance overrides in `SpotterTV` | exactly five production hits: `SpotterTVApp.swift:90` (root), `TVPlayerView.swift:72` (`.dark`), `TVHeroGameCard.swift:50`, `TVGameHeaderView.swift:42`, `TVMultiviewView.swift:37` (scoped `.dark`) | Task 15 Step 6 pins them; any `#Preview` hit is excluded by inspection |
| Reduce Motion in `SpotterTV` | **zero** reads of `accessibilityReduceMotion`, and zero `.animation`/`withAnimation`/`.transition` calls. Player controls hide by **removal** (7B), not by an animated fade | the parent's grep expectation ("animated TV views read Reduce Motion") has nothing to match: D3 |
| VoiceOver in `SpotterTV` | `TVPlayerView` reads `accessibilityVoiceOverEnabled` and keeps controls shown (`chrome.isVisible \|\| voiceOverEnabled`). `TVTileHighlight` is `accessibilityHidden` outside DEBUG demo | VoiceOver has one observable app-side effect: controls don't fade (V-VO) |
| Selected-state styling | `TVChoiceButtons` (Day, Stream type, Type, Layout, Appearance) marks selection with `borderedProminent` vs `bordered` only; captures show them indistinguishable (7A/7B/7D owner notes). The selected trait is set | colour-/tint-only state: D2 |
| Swap picker Cancel | `swap-cancel` exists; tests only check existence and use Menu. **No test selects the Cancel row with the remote** | carry-over C1 |
| Chooser count | tests use `waitForExistence` on `"Multiview Is Full"`; none asserts **exactly one** such element (7C V11 was confirmed by observation, not pinned) | carry-over C2 |
| Failed-tile menu | `TVTileMenuItem.items` Retry/Try next for `.failed` is pinned only by hosted `menuItemsFollowTileState`. `-SpotterMultiviewDemo connection-limit` seeds a failing tile on TV (`TVRootView.runPlaybackDemo` → `seedMultiviewDemo`) | carry-over C3 |
| Stop All landing | `testStopAllAsksThenClears` asserts the dialog and the clearing, **not** where focus lands afterwards | Task 15 Step 4 (focus record) asserts it |
| Carousel ends | `testDownMovesBetweenRowsAndRightWithinARow` moves one step right; no test reaches a row's **end** | Task 15 remote audit |
| `performAccessibilityAudit` | typechecks for tvOS (parent review); **never run** on the agent TV | V-AU |
| `idb ui describe-all` on tvOS | exit 1, "no active integrated display" (7A Task 3) | `ax-audit.py` cannot run; recorded, not retried beyond one probe |
| Screenshots | `docs/screenshots/phase-7/{7a,7b,7c,7d,automation}`; no `final/` | Task 16 creates `final/` |

---

## 2. Deltas from the parent plan (reviewer: accept or reject each)

- **D0 Branch.** Commits go on `phase-7e`, as in 7A–7D. New verification files are dated **2026-11-25** (the day they are written): `docs/superpowers/verification/2026-11-25-phase-7-owner-smoke.md` and `…/2026-11-25-phase-7-tvos.md` (parent: `2026-11-24-…`). AGENTS.md and the record point to the actual names.
- **D1 No duplication of landed remote tests.** The parent's Task 15 Step 2b list (pin/exclude menus, Menu on chooser and player, Play/Pause, source edit cancel, Move Down, Unhide, Diagnostics toggle, license end) is **already covered** by 7B–7D UI tests that `test-tv.sh` requires. `TVRemoteAuditUITests` contains only the **gaps** (carousel ends, C1–C3, focus landings that aren't asserted yet). The record carries a traceability table: parent item → existing or new test identity. Nothing is listed without a producer.
- **D2 Selected state visible without colour (fix-class under Differentiate Without Color).** The selected option in `TVChoiceButtons` is shown only by button tint. That is colour-only state, which is exactly what Differentiate Without Color forbids, and the owner notes from 7A, 7B and 7D say sighted users can't see it either. Fix in `SpotterTV/Features/Shared/TVChoiceButtons.swift` only: the selected option's label gains a leading `Image(systemName: "checkmark")`, decorative (`.accessibilityHidden(true)`; the selected trait already carries the state). No new string, no shared-file change. It applies to every choice group at once, always (not only when the setting is on — that is simpler and fixes the sighted case). Red → green in `TVRemoteAuditUITests.testSelectedChoiceShowsACheckmark` (§Task 15). Reviewer may instead rule it an owner cosmetic item (Q1).
- **D3 Reduce Motion: nothing app-side to read.** `SpotterTV` has no explicit animation (controls are removed, focus lift/parallax is system-drawn). The parent's `grep accessibilityReduceMotion` expectation is replaced by: (a) a rules-style grep proving there is still no `.animation(`/`withAnimation`/`.transition(`/`matchedGeometryEffect` in `SpotterTV` (if one appears, it must read Reduce Motion, mirroring `PlayerView`); (b) the setting toggled on the agent TV (V-AT) and the audit tests rerun; (c) system-drawn focus motion under Reduce Motion is an owner check. Recorded as "no app-side motion" — not "Reduce Motion verified".
- **D4 One gated class for assistive settings, `TVAssistiveSettingsUITests`.** Toggling a system accessibility setting is global to the simulator and would leak into every other test. It cannot live in the default run (`test-tv.sh` fails on any skip). The class is gated by `TEST_RUNNER_SPOTTER_AT_SETTING=<voiceover|reduce-motion|differentiate-without-color>` (passed inline, never exported), excluded from the default run like the spike and loopback classes, prints `tv-assistive: NOT RUN (gated; not green) — evidence in …-phase-7-tvos.md`, and `test-tv.sh` checks its methods exist (as it does for `TVLoopbackUITests`). Each setting runs in its own `xcodebuild` invocation and **restores the setting in `tearDown` and again by the runner command afterwards** (§4.4). Without this the parent's "enable, rerun, restore" has no safe mechanism.
- **D5 `tv-no-unscoped-swap` rules check (7C Q5, deferred).** Task 16 adds `check`-style: `MultiviewPresentation.swap` appears nowhere under `SpotterTV`. Rules becomes **18 PASS + 1 INFO**. The negative test copies `TVMultiviewView.swift` to a temp backup, appends a commented-out-free use (`_ = MultiviewPresentation.swap`) in a throwaway line, expects `FAIL tv-no-unscoped-swap`, restores with `cp` (never `git checkout --`). Reviewer may reject → 17 PASS stays, and the gate grep in Task 16 Step 3 remains the only guard (Q2).
- **D6 Gated evidence is rerun on the final build.** 7E changes product code (D2, possibly D7 and fix-class findings), so the 7B/7D real-engine evidence was produced on an older binary. After the last product commit (end of Task 18 fixes), rerun once each, on a fresh agent-TV install and its own result bundle: `TVSpikeUITests/testOneLoopbackSurfacePlays` (single surface), `TVLoopbackUITests` × 3 methods; plus the luma-crop measurement for the two video cases (the recipes in the spike and loopback records, unchanged thresholds). Required to pass; recorded in the phase record. The four-up spike stays non-gating and is not rerun unless the reviewer asks (Q3).
- **D7 Two cosmetic owner notes become TV-local fixes; two stay notes.** Per the Phase 6 fix boundary, cosmetic items are recorded, not fixed — unless they are TV-local, copy-free and trivial. Proposed (Q1):
  - **Fix:** the Search Games result row text is flush to the card edge. The shared `SearchGameRow` has no inner padding; add `.padding(.horizontal, 24).padding(.vertical, 12)` **at the TV call site** in `TVSearchResultsList` (the shared file is untouched). Evidence: before/after capture of the Search tab.
  - **Note (owner):** the large navigation title ghosts behind scrolled license text, and a focused license paragraph has no visible focus ring; the "Stream informa…" sheet title truncation. tvOS offers no inline title mode, and adding a focus background to license text changes reading feel; both go to the owner smoke checklist and the record as cosmetic items.
- **D8 Who runs the whole-branch review.** The coding subagent cannot dispatch reviewers. Task 18 is split: the coder writes the record draft (Step 3) and AGENTS.md status (Step 4) with the review section marked *pending*; the **orchestrator** dispatches `openai/gpt-6-luna#max` over `git diff main...HEAD` (from `phase-7e`) with the brief in Task 18 Step 1 **plus** the 7E slice diff (`git diff 561edc3...HEAD`). That one review serves as both the parent's Task 18 whole-branch review and 7E's implementation review (Q4). Fix-class findings go back to the coder: red → fix → green → `fix(tv): …`, then D6 reruns, then the record's review section is filled.
- **D9 Counts are measured.** Planned deltas below are minima; measured identities replace them in `test-tv.sh`, the commit messages and AGENTS.md. Functions and executions are counted separately; gated NOT RUN lines never count.

---

## 3. Findings and carry-overs discharged in 7E

| Source | Obligation | Where |
|---|---|---|
| Phase review **7** | Per-screen audit (real `performAccessibilityAudit` or the recorded label-sweep fallback); remote interaction with bounded moves and `hasFocus`; supported AT settings exercised **and restored**; unavailable settings and hardware feel assigned to the owner **by name**; a skipped suite is never a green audit | Task 15 |
| 7C handoff | VoiceOver / Reduce Motion over the Multiview tiles; whether the DEBUG highlight oracle hides anything VoiceOver needs (production: oracle hidden, the tile Button label carries `MultiviewTileReadout`) | Task 15 Steps 1, 5 |
| 7D handoff (Q7) | VoiceOver, Reduce Motion, Differentiate Without Color, Full Keyboard Access on: Sources editor, Search field, Settings Move/Unhide rows, license reading | Task 15 Step 5 (matrix rows by screen) |
| **C1** (7C) | Swap picker Cancel **row** selected with the remote cancels and changes nothing | `TVRemoteAuditUITests.testSwapPickerCancelRowCancels` |
| **C2** (7C V11) | Exactly one `"Multiview Is Full"` element, from the root and from the player | `testChooserIsPresentedExactlyOnce` |
| **C3** (7C Q2) | Failed-tile menu rendered on TV: Retry / Try next present on the failing tile, absent on a healthy one | `testFailedTileMenuOffersRetryAndTryNext` |
| Cosmetic notes (7A/7B/7D) | kind/appearance selected indistinct (D2); Games row flush edge (D7 fix); license title ghost, no license focus ring, stream-info title truncation (D7 notes) | Tasks 15, 17, 18 |
| Task 12 carry-over | Typing worked (V-KB A, Search probed separately); owner step: add own M3U on the TV keyboard (or iPhone Remote keyboard), type a channel in Search, play it | Task 17 item 1 |
| Phase review **8** / Review Focus 5 | 4-up: only "four engine instances on one synthetic HLS feed on the simulator" (Runner B first sample NOT PASS, recorded); hardware 2 → 4 real streams, heat, dropped frames are owner, non-gating; fallback is exactly 2 | Tasks 17, 18 |
| Audible audio, live recovery | "audio ok" = no activation error, never audible output; live recovery (`reconnecting`) never exercised on a real engine | Task 17 items 3–4; record "not verified" rows |
| Phase review **9** | Both full scripts, exact canonical TV destination, SwiftFileList/manifest set checks, untracked-file check, seam-size inspection | Task 16 |

---

## 4. Conventions carried from 7A–7D

### 4.1 Commands

```bash
cd /Users/connor/Documents/GitHub/spotter/.worktrees/phase-7e
TVDEST='platform=tvOS Simulator,id=8D12AB7B-BBAA-418F-BE22-3F2A0879688C'
D=$(mktemp -d "${TMPDIR:-/tmp}/spotter-7e.XXXXXX")
# one UI class, fresh result bundle every time:
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTVUI -destination "$TVDEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$D/r.$(date +%s).xcresult" -only-testing:SpotterTVUITests/<Class>
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh
scripts/release-check.sh "$(mktemp -d)"
scripts/rules-check.sh
```

Read counts from `xcrun xcresulttool get test-results tests --path <bundle>` (functions and executions separately). A filter that matches nothing is a failure, not a pass.

### 4.2 Simulators

TV: agent Apple TV `8D12AB7B-…` only, by UDID; never the other tvOS sims, never the owner's Apple TV. iOS: `scripts/test.sh` is the only iOS path (its in-place owner-iPhone mirror is unchanged; exit 149 with the owner sim shut down is the documented gotcha — report it as such and compare counts). Never uninstall or erase an owner simulator. End every session with the agent TV booted, its accessibility settings restored to off (§4.4), and the app uninstalled only from the agent TV.

### 4.3 UI-test rules

Bounded `TVUI.press`/`TVUI.focus(groups:)` moves; assert `hasFocus` (or the resulting state) after each navigation; scoped identifiers (`TVUI.focusedRow`, `TVUI.menuItem`); `TVUI.snapshot` values, never stale `XCUIElement`s. Attach a screenshot at every asserted landing (`TVUI.attach`). Each new test registers in `TV_UI_REQUIRED` in the same commit.

### 4.4 Assistive setting toggles (D4)

V-AT (Task 15 Step 5) picks **one** mechanism, in this order, and records which worked:
1. **XCUITest drives the TV Settings app:** `XCUIApplication(bundleIdentifier: "com.apple.TVSettings")`, remote navigation to Accessibility → the setting, Select, assert the switch value changed, then launch Spotter. `tearDown` navigates back and turns it off, asserting the value.
2. **`simctl` defaults** (only if 1 fails): `xcrun simctl spawn 8D12AB7B-… defaults write com.apple.Accessibility <Key> -bool YES` with the key confirmed by `defaults read com.apple.Accessibility` before/after the setting is flipped in mechanism 1's screenshot; relaunch the app. Restore with `-bool NO` and read back.

If neither changes the setting, record **"setting unavailable to automation on tvOS 27.2 sim"** for it and hand it to the owner by name; do not report it exercised. After every gated run the orchestrator-visible command block reads the settings back (mechanism 1 screenshot or `defaults read`) and shows them off.

### 4.5 Captures

`SPOTTER_APP=<Debug SpotterTV.app> scripts/agent-capture.sh <out.png> --tv [--wait s] -- <args>` only (clean install per capture, 1920-wide downscale). Read every image you cite. Exported UI attachments: `xcrun xcresulttool export attachments --path <bundle> --output-path <dir>`.

---

## Task 0: Baseline (no commit)

- [ ] `git merge-base --is-ancestor 561edc3 HEAD` exits 0; `git status --short` is empty except this plan.
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → exit 0. Record `BASE_TV_UNIT` (functions/executions; expected 58/79) and `BASE_TV_UI` (expected 50), and the two NOT RUN lines.
- [ ] `scripts/release-check.sh "$(mktemp -d)"` → 15 PASS. `scripts/rules-check.sh` → 17 PASS + 1 INFO.
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` → record `BASE_PKG` (657) and `BASE_HOSTED` (468).
- [ ] Any deviation from these numbers: stop and report before Task 15.

---

## Task 15: Focus and accessibility audit

**Files:**
- Create: `SpotterTVUITests/TVAccessibilityAuditUITests.swift`, `SpotterTVUITests/TVRemoteAuditUITests.swift`, `SpotterTVUITests/TVAssistiveSettingsUITests.swift` (gated, D4)
- Modify: `SpotterTV/Features/Shared/TVChoiceButtons.swift` (D2), `SpotterTV/Features/Search/TVSearchResultsList.swift` (D7 padding), plus only what a fix-class finding requires
- Modify: `scripts/test-tv.sh` (register tests; exclude and existence-check `TVAssistiveSettingsUITests`; `tv-assistive: NOT RUN` line)
- Modify: `AGENTS.md` (Decision log, Gotchas), parent plan checkboxes
- Create: `docs/screenshots/phase-7/7e/` (audit attachments, focus landings, AT runs, D2/D7 before/after)

**Interfaces:**
- Consumes *(parent)*: every TV screen and the DEBUG flags; `XCUIApplication.performAccessibilityAudit(for:_:)`; `TVUI.*` helpers, including `assertEveryControlIsLabeled`.
- Produces: one audit test per screen; the gap remote tests; the focus-landing record; the AT matrix; the appearance-override pin; fixes for fix-class findings.

- [ ] **Step 1: Audit tests** (`TVAccessibilityAuditUITests`, one test per screen, 18). Each launches the flags used by the screen's 7A–7D tests, waits for a known element, reaches the screen with bounded moves asserting `hasFocus` on the intended element, attaches a screenshot, then runs the audit body (Step 2's branch):
  `testAuditGames`, `testAuditGamePage` (`-SpotterOpenGame 401910007`), `testAuditPlayer` (`-SpotterPlaybackDemo single`, audit within 2 s, before the fade), `testAuditMultiviewFour`, `testAuditMultiviewEmpty`, `testAuditChooser` (`replacement`), `testAuditSwapPicker` (`swap`), `testAuditSources`, `testAuditEditorM3U` (`-SpotterOpenSourceEditor add`), `testAuditEditorXtream` (`… xtream`), `testAuditSearch` (`-SpotterNoLogos -SpotterPhase5Demo search -SpotterInitialTab search`), `testAuditSettings`, `testAuditFavorites`, `testAuditLeagueOrder`, `testAuditHidden`, `testAuditAbout`, `testAuditLicense` (+ disclosure on the way, audited in the same test before pushing the license), `testAuditDiagnostics`.
- [ ] **Step 2: VERIFY V-AU, then red → green.**
  - Run `testAuditGames` first alone. **Branch A:** `performAccessibilityAudit()` runs and reports app issues → every test calls it; system-UI-only issues (tab bar, keyboard, system sheets) are excluded with a **specific** issue handler (element identifier/type + audit type, each exclusion commented with why), never a blanket `return true`. **Branch B:** unavailable on tvOS 27.2, throws "unsupported", or reports only system UI → every body uses `TVUI.assertEveryControlIsLabeled` plus a focus-reachability walk (every text field, switch and navigation row asserted reachable by bounded moves). Record which branch ran, with the log excerpt.
  - Run the class. Fix-class findings (Phase 6 boundary: unlabeled control, gesture-only action VoiceOver can't perform, text clipped at the default size, control unreachable by focus) get a fix in this task, a hosted test where a pure seam exists, and a rerun until green. Contrast or other findings are recorded with the screen and element, not fixed (owner list).
- [ ] **Step 3: Remote-interaction gaps** (`TVRemoteAuditUITests`, D1). Write first; red is recorded per test (the first failing assertion, or "passes on first run — characterization" for unchanged behaviour, which is not a behavioural red):
  - `testFeaturedRowRightEndStaysOnTheLastCard`: press Right until the focused identifier stops changing (bound 12); assert it is a `hero.`/`card.` element of the same row (same `minY` ±4) and one more Right keeps it there (no wrap, no jump to another row).
  - `testLeagueRowRightEndStaysInTheRow`: same, on the first league row after Down.
  - `testSelectedChoiceShowsACheckmark` (D2): Game page kinds and Settings appearance: the selected option's button contains an image whose identifier/label is `checkmark`; the unselected ones don't; after clicking another option the checkmark moves. **Red before** the `TVChoiceButtons` change (no image), green after. Attach focused/unfocused captures of both groups.
  - `testSwapPickerCancelRowCancels` (C1): `-SpotterMultiviewDemo swap`; navigate with bounded Downs to `swap-cancel` (assert `hasFocus` via `focusedRow`), Select; the picker is gone ≤ 3 s; tile channel names equal the fixture (`Demo Sports 1…`) — nothing replaced.
  - `testChooserIsPresentedExactlyOnce` (C2): from the root (`replacement`): `app.descendants(matching: .any).matching(identifier/label "Multiview Is Full").count == 1` after 2 s settle; and over the player (the `TVPlayerUITests` chooser path): the same count `== 1`.
  - `testFailedTileMenuOffersRetryAndTryNext` (C3): `-SpotterInitialTab multiview -SpotterMultiviewDemo connection-limit`; VERIFY the seeded failing tile reaches `.failed` (its label/readout shows the connection-limit message); long-press it: `TVUI.menuItem` "Retry" and/or "Try next stream" exist per `TVTileMenuItem.items` for that state, plus Swap Stream and Remove; Menu dismisses and focus returns to the same tile. On a healthy tile the same menu has neither. If the demo can't produce a failed tile on TV, record it and keep the hosted test as the only proof (owner check, named).
  - `testStopAllLandsOnBrowseGames`: after confirming Stop All, within 3 s the focused element is "Browse Games".
  - `testPinFromTheRowMenuPinsTheRow`: on the game page, long-press a non-best row → "Pin…" item → Select; the row's accessibility value/label now carries the pinned text (`TVStreamRowTests` copy) — a state change, not just a menu offered.
- [ ] **Step 4: Focus-landing record.** For each landing, name the test that asserts it (existing or Step 3), or record it from the code and hand it to the owner VoiceOver pass:
  - closing the player → the opener (`testMenuReturnsFocusToTheOpener`; Search channel row: `testChannelRowPlaysThatChannel`);
  - Menu on the chooser → over the player: player control with `Pause` (`testMenuOnTheChooserReturnsToThePlayer`); from the root: the tiles (assert in `testAuditChooser` after Menu);
  - Stop All → "Browse Games" (`testStopAllLandsOnBrowseGames`);
  - deleting a source → record the landing observed in `testDeleteAsksFirstAndCancelKeepsTheSource`'s confirm leg if present, else observe once and record;
  - removing a tile → a tile (`testRemovingTheFocusedTileKeepsFocusOnATile`);
  - editor Cancel → same row (`testEditorCancelReturnsFocusToTheSameRow`);
  - the refusal alert ("Stream unavailable") → no TV launch path triggers it; record from code (`SourceRefusalPresentation`) as an owner check.
- [ ] **Step 5: Assistive settings (V-AT, D4).** In `TVAssistiveSettingsUITests`, one test per setting, each: flip on (§4.4), launch Spotter, run the listed bodies, assert the setting-specific outcome, flip off and read back.
  - `testVoiceOver`: player (`single`) controls still present after 6 s (the `voiceOverEnabled` keep-shown path, the one app-side effect); then the bodies of `testAuditMultiviewFour`, `testAuditEditorM3U`, `testAuditSearch`, `testAuditFavorites`, `testAuditHidden`, `testAuditLicense`. **VERIFY:** XCUITest may not drive the UI with VoiceOver on; if remote presses stop moving focus, record "VoiceOver on: automation unavailable" and assign every row to the owner. VoiceOver feel and speech are always owner checks.
  - `testReduceMotion`: the same bodies run green (no app-side motion, D3). System focus motion = owner.
  - `testDifferentiateWithoutColor`: the D2 checkmark still shows; Multiview audible tile is identified by text/symbol (the readout's "Audio selected"/"Muted"), not colour alone; record any colour-only state found.
  - **Full Keyboard Access:** record that tvOS has no Full Keyboard Access setting; a hardware keyboard's arrows drive the same focus engine the remote tests cover. Owner check: a Bluetooth keyboard on the device (Task 17 item 5).
  - Run each test in its own `xcodebuild` with the inline `TEST_RUNNER_SPOTTER_AT_SETTING=<name>`; after each, show the setting is off. Write the **AT matrix**: rows = setting × screen (incl. the 7D-named Sources editor, Search field, Move/Unhide rows, license reading, and the 7C tiles + highlight oracle), columns = automated outcome (bundle path) / owner check (Task 17 item). Gaps are listed as gaps.
  - Also add the D3 guard to the record: `grep -rnE '\.animation\(|withAnimation|\.transition\(|matchedGeometryEffect' SpotterTV --include=*.swift` → empty.
- [ ] **Step 6: Appearance-override audit** *(parent)*. `grep -rn 'preferredColorScheme\|environment(\\.colorScheme' SpotterTV --include=*.swift` → exactly the five production hits in §1 (inspect any extra hit: inside `#Preview` = fine; else a finding). The tile-forced dark of `TVMultiviewView` and the root preference are listed with their lines in the record.
- [ ] **Step 7: Gate for the task.** `scripts/test-tv.sh` exits 0 with unit ≥ 58/79 (+ any seam test a fix added) and UI = 50 + 18 audit + 8 remote = **≥ 76**; `tv-spike`, `tv-loopback` and `tv-assistive` NOT RUN lines printed; the gated assistive runs are recorded separately. `scripts/rules-check.sh` 17 PASS. Release check not needed until Task 16.
- [ ] **Step 8: Commit** (`fix(tv):` first if a fix-class finding changed code beyond D2/D7, each in its own commit):

```bash
git add SpotterTV/Features/Shared/TVChoiceButtons.swift SpotterTVUITests scripts/test-tv.sh docs/screenshots/phase-7/7e AGENTS.md docs/superpowers/plans
git commit -m "fix(tv): show the selected choice with a checkmark, not tint alone"
git add SpotterTV/Features/Search/TVSearchResultsList.swift docs/screenshots/phase-7/7e
git commit -m "fix(tv): inset Search game rows inside their cards"
git add SpotterTVUITests scripts/test-tv.sh docs/screenshots/phase-7/7e AGENTS.md docs/superpowers/plans
git commit -m "test(tv): accessibility audit per screen, remote gaps, focus landings and assistive settings"
```

Decision-log line (measured values): "2026-11-25 — Phase 7 Task 15: audit branch <A performAccessibilityAudit | B label sweep + focus walk> on tvOS 27.2 (<exclusions>). Remote gaps covered (carousel ends, swap Cancel row, exactly one chooser, failed-tile menu, Stop All → Browse Games, pin state). `TVChoiceButtons` marks the selected option with a decorative checkmark (Differentiate Without Color; the selected trait is unchanged). AT: <per setting: mechanism, outcome, restored>. No app-side motion in SpotterTV (D3). Five production appearance overrides. UI <n>, unit <f>/<e>."

---

## Task 16: Release recipe, rules and non-regression proof

**Files:**
- Modify: `scripts/rules-check.sh` (D5), and only scripts/code a failing check requires
- Create: `docs/screenshots/phase-7/final/`

- [ ] **Step 1: Rules (D5) red → green.** Add `tv-no-unscoped-swap`. Negative test on a temp-backup copy as in D5 → `FAIL tv-no-unscoped-swap`; restore with `cp`; rerun → **18 PASS + 1 INFO**. Assert `SHARED_OS_BRANCHES` still equals the four parent seams (the existing check plus a printed set comparison in the record).
- [ ] **Step 2: Full runs.**
  - `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` → exit 0 (or 149 documented, counts compared): package = `BASE_PKG` (657), hosted = `BASE_HOSTED` (468). `swift test --package-path SpotterKit` = 657.
  - `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → exit 0, Task 15 counts, three NOT RUN lines.
- [ ] **Step 3: Release.** `scripts/release-check.sh "$(mktemp -d)"` → 15 PASS (9 iOS + `tv-fixtures`, `tv-manifests`, `tv-demo-strings`, `tv-ffmpeg-set`, `tv-licenses`, `tv-plist`). Confirm `DEMO_PATTERN` still covers every `-Spotter…` flag literal in `SpotterTV` (the `demo-strings-list` check does; record its output). The new gated env name `SPOTTER_AT_SETTING` lives only in `SpotterTVUITests` (not in the app; grep `SpotterTV` → empty).
- [ ] **Step 4: Boundaries** *(parent, amended)*:
  - `git diff --stat main -- SpotterKit` → empty.
  - `git diff --name-only main -- Spotter SpotterTests | sort` → exactly `Spotter/App/Playback/MultiviewViewport.swift`, `Spotter/App/Playback/PlaybackAudioSession.swift`, `SpotterTests/FakePlaybackRuntime.swift`, `SpotterTests/PlaybackAppFixtures.swift`, `SpotterTests/PlaybackAudioSessionPolicyTests.swift`. Inspect each hunk (`git diff main -- <path>`) and record that it is seam-sized (constant / policy value / import line).
  - iOS file list: `find Spotter -name '*.swift' | wc -l` = 175 and the iOS `Spotter.SwiftFileList` (Debug build from `test.sh`'s derived data) contains exactly those 175 and no `SpotterTV/` path.
  - TV membership: the `…0104` manifest (parsed and unescaped, as in 7A) equals the compiled `Spotter/` set in `SpotterTV.SwiftFileList` (116 `.swift`) plus 3 resources; `…0133` = 4.
  - `git status --short -- Spotter SpotterTV SpotterTests SpotterTVTests SpotterTVUITests` → no untracked files.
  - `grep -rn 'MultiviewPresentation.swap' SpotterTV` → empty (also the D5 check).
  - Gated classes reported NOT RUN with their method counts (spike 2, loopback 3, assistive 3); never counted as passed.
- [ ] **Step 5: Final captures** (§4.5) into `docs/screenshots/phase-7/final/`: `games.png`, `game-page.png` (`-SpotterOpenGame 401910007`), `player.png` (`-SpotterPlaybackDemo single`, `--wait 2`), `multiview-four.png`, `sources.png`, `search.png` (`-SpotterNoLogos -SpotterPhase5Demo search -SpotterInitialTab search`), `settings.png`, `about.png`. Read each; one line per image in the record. Restore the agent TV (dark, AT settings off).
- [ ] **Step 6: Commit**

```bash
git add scripts/rules-check.sh docs/screenshots/phase-7/final AGENTS.md
git commit -m "test(tv): full TV and iOS runs, release recipe, rules and boundary checks green"
```

(Gotcha line for the new rules check and its count, same commit.)

---

## Task 17: Owner Apple TV smoke checklist (non-gating)

**Files:** Create `docs/superpowers/verification/2026-11-25-phase-7-owner-smoke.md` (D0).

- [ ] **Step 1: Write the checklist** *(parent, amended)*. Header: build steps (open `Spotter.xcodeproj`, scheme `SpotterTV`, choose your Apple TV, Run; the agent never installs on it), the model/tvOS the owner should note, and "loopback fixtures, `-SpotterSurfaceSpike*`, `-SpotterOfflineSchedule` and `TEST_RUNNER_SPOTTER_*` never run here". Columns: # · do · expect · result (owner, empty) · notes. Rows:
  1. **Fresh install + typing.** Add your own M3U or Xtream source with the TV keyboard (and once with the iPhone Remote keyboard). Type a channel name in Search; play it; Menu returns to the result. Force-quit, relaunch: the source is still listed (best-effort storage).
  2. **Restart** (Settings → System → Restart), relaunch: sources, favorites, hidden leagues, league order and appearance survive (best-effort; a lost file is recorded, not a failure of this checklist).
  3. **Single player, real stream:** video and **audible** audio over HDMI (the sim only proved "no activation error"); Play/Pause toggles; Menu closes; no screen saver during 15 min (idle timer); if the provider drops, note whether the player shows Reconnecting and recovers (live recovery was never exercised on a real engine).
  4. **Multiview 2 → 4 real streams, ≥ 10 min:** smoothness, dropped frames, heat, audible tile follows the click; arrowing only highlights. If four strain the box write "fallback: 2 tiles" (the only other limit `setVisibleLimit` honours; a one-constant follow-up). First real-decode evidence on Apple TV hardware, distinct from the iPhone 4-stream result and from the sim's "four engine instances on one synthetic HLS feed".
  5. **Siri Remote feel + assistive:** swipes, clicks, long-press menus, carousel ends; VoiceOver on the device across the Task 15 focus-landing list and the AT matrix's owner rows (by name); Reduce Motion (system focus motion), Differentiate Without Color (checkmarks, audible tile); a Bluetooth keyboard's arrows (no Full Keyboard Access setting on tvOS).
  6. **Copy review:** "Try next stream" as a player control; Move Up / Move Down / Remove and "Decrease/Increase channel|guide refresh interval" labels; the checkmark on selected choices.
  7. **Cosmetic (D7 notes):** license title ghosting behind text; no visible focus on a license paragraph; "Stream informa…" title truncation; Games search row inset (after the D7 fix). Keep, fix later, or fix now.
  8. **Bundle ID** `com.emeraldpi.spotter` for the TV app: confirm or give another.
  9. Anything odd (HDR, Atmos, Top Shelf are out of scope; just note it).
- [ ] **Step 2:** The coder leaves a one-line note for the orchestrator to point the owner to the file; work continues without waiting (non-gating). Results fold in later with `docs(phase7): owner smoke results`.
- [ ] **Step 3: Commit** `docs(phase7): owner Apple TV smoke checklist (non-gating)`.

---

## Task 18: Whole-branch review, evidence record and status

**Files:** Create `docs/superpowers/verification/2026-11-25-phase-7-tvos.md`; Modify `AGENTS.md` (Status row 7, Commands TV block check, Decision log), parent plan checkboxes.

- [ ] **Step 1 (orchestrator, D8): whole-branch review.** `openai/gpt-6-luna#max` over `git diff main...HEAD` from `phase-7e`, plus the 7E slice diff `git diff 561edc3...HEAD`. Brief *(parent)*: the 7 hard rules; Keychain and redaction unchanged; no `.plain`-dependent shared view; the sharing rule and the four allowlisted seams; the engine stopped on every TV release path (`closeSingle`, `stopAllTiles`, the spike's exit, background); focus traps and Menu paths; Swift Testing hygiene and XCUITest gating (spike, loopback, assistive); DEBUG flags absent from Release; plus 7E: audit exclusions are specific, AT settings are restored, no claim in the record lacks a producer. Findings come back with file:line, severity, fix-class verdict.
- [ ] **Step 2 (coder): fixes.** Each fix-class finding: red → fix → green → `fix(tv): …`. Then rerun `scripts/test.sh`, `scripts/test-tv.sh`, `scripts/release-check.sh`, `scripts/rules-check.sh` → green; then the **D6 gated reruns** on the final build (fresh install each): spike single surface 1/1 + luma gate; loopback 3/3 (+ luma gate on the joined flow); and the three assistive runs if Task 15 code changed after them.
- [ ] **Step 3 (coder): the record** (Phase 6 pattern; written before Step 1 with the review section *pending*, completed after Step 2):
  - commands table (command, derived data, exit, functions/executions or tests, skip/NOT RUN lines);
  - release (15) and rules (18 or 17) tables;
  - spike and loopback records (links) + the D6 rerun results;
  - images table — only images actually inspected (7A–7E + `final/`);
  - Review Focus matrix: the 5 lines → tests and results (RF5: sim 4-up wording exactly as in the spike record; hardware = owner item 4);
  - TV-only seam suites and counts;
  - boundaries (SpotterKit empty; the exact five iOS-side paths with hunk notes; 175 iOS files; 116 + 3 TV membership);
  - VERIFY outcomes 7A–7E (tab bar, appearance, focus sections, context menus, `.borderless` → counterparts, tile button style, cover not root layer, Play/Pause, `.searchable`, `typeText`, V-AP picker-follows-focus, V-AU, V-AT, idb unavailable);
  - the AT matrix and focus-landing record from Task 15;
  - evidence-split table: every UI-gated claim → automated (command + attachment path) or owner check (Task 17 item). A claim with neither is listed as a **gap**;
  - "not verified" rows: audible audio, HDMI, live recovery on a real engine, hardware decode/heat, storage purge, device VoiceOver/Siri Remote feel;
  - open questions: bundle ID confirmation; icon/Top Shelf deferred; storage best-effort (decided); XCUITest-for-UI exception (granted).
  - **Pending owner checks:** the Task 17 checklist. The phase is **not Done** until the owner accepts.
- [ ] **Step 4: AGENTS.md.** Status row 7: "Plan `…/2026-11-24-phase-7-tvos.md` — 7A–7E landed, owner acceptance pending (record `docs/superpowers/verification/2026-11-25-phase-7-tvos.md`; owner smoke `…/2026-11-25-phase-7-owner-smoke.md`)". Layout already lists `SpotterTV/`, `SpotterTVTests/`; add `SpotterTVUITests/` (XCUITest, UI automation only) if missing. Commands: the TV block mentions the gated classes (spike, loopback, assistive) and the 15/18 counts. Decision-log line for the review outcome.
- [ ] **Step 5: Commit** `docs(phase7): tvOS verification record and status`.

---

## 5. Counts (planned minima; measured values win)

| | Baseline (Task 0) | After Task 15 | After Task 18 |
|---|---|---|---|
| TV unit (functions / executions) | 58 / 79 | 58 / 79 (+ seam tests from fixes) | + review-fix tests |
| TV UI (default run) | 50 | ≥ 76 (+18 audit, +8 remote) | + review-fix tests |
| Gated NOT RUN | spike 2, loopback 3 | + assistive 3 | D6 reruns recorded, still NOT RUN in `test-tv.sh` |
| iOS package / hosted | 657 / 468 | unchanged | unchanged |
| Release | 15 PASS | 15 | 15 |
| Rules | 17 PASS + 1 INFO | 17 | 18 (D5) |
| `…0104` / `…0133` | 116 `.swift` + 3 / 4 | unchanged | unchanged |

---

## 6. Slice 7E exit gate (before the implementation review)

- [ ] `test-tv.sh` exit 0 at the measured counts; three NOT RUN lines; gated assistive runs recorded with settings restored.
- [ ] `test.sh` package/hosted = baselines; `release-check.sh` 15 PASS; `rules-check.sh` 18 (or 17) PASS + 1 INFO.
- [ ] Task 16 boundaries all clean.
- [ ] Owner smoke checklist committed; record drafted with the review section pending.
- [ ] Agent TV left booted, dark, AT settings off; no owner simulator or device touched other than `test.sh`'s existing in-place iPhone mirror.
- [ ] AGENTS.md Status not marked "7E landed" until the review is ACCEPT and the merge into `phase-7-tvos` is done (orchestrator).

---

## 7. Commit shape

1. `docs(phase7): slice 7E execution plan` (after review; §0 filled).
2. `fix(tv): show the selected choice with a checkmark, not tint alone` (D2).
3. `fix(tv): inset Search game rows inside their cards` (D7, if accepted).
4. `fix(tv): …` per Task 15 fix-class finding (if any).
5. `test(tv): accessibility audit per screen, remote gaps, focus landings and assistive settings` (Task 15).
6. `test(tv): full TV and iOS runs, release recipe, rules and boundary checks green` (Task 16, incl. D5).
7. `docs(phase7): owner Apple TV smoke checklist (non-gating)` (Task 17).
8. `docs(phase7): tvOS verification record and status` (Task 18 draft).
9. Review-fix commits `fix(tv): …`, then `docs(phase7): record review outcome and final-build gated reruns`.

---

## 8. Open questions

- **Q1 (reviewer/owner):** D2 and D7. Accept the decorative checkmark on selected `TVChoiceButtons` options as a fix-class Differentiate-Without-Color fix (always on), and the TV-call-site inset for Search game rows? Or record both as owner cosmetic items only?
- **Q2 (reviewer):** D5. Add `tv-no-unscoped-swap` (rules 18 PASS), or keep the Task 16 gate grep only (17)?
- **Q3 (reviewer):** D6. Rerun the single-surface spike and all three loopback methods on the final build as required evidence? Should the non-gating four-up spike be rerun too?
- **Q4 (orchestrator/reviewer):** D8. May the one luna-max review over `main...HEAD` serve as both the parent Task 18 whole-branch review and the 7E implementation review, or must they be two dispatches?
- **Q5 (reviewer):** D4. Is the gated `TVAssistiveSettingsUITests` (Settings-app driving first, `simctl defaults` second, restore asserted) an acceptable way to "exercise and restore" AT settings, given that toggles are simulator-global?
- **Q6 (reviewer):** Step 2 Branch A. Which system-UI audit exclusions are acceptable (tab bar, system keyboard, system sheet chrome)? The plan requires each exclusion to name element + audit type.
- **Q7 (owner, via Task 17):** bundle ID `com.emeraldpi.spotter` confirmation; copy review of the new strings; disposition of the D7 cosmetic notes.
