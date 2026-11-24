# Slice 7A plan review — ACCEPT WITH CHANGES

`openai/gpt-6.2-astra`, 2026-11-24, `phase-7a` at `70c344c`. Amend the execution instructions before coding. Line references below are to `2026-11-24-phase-7a-slice.md` unless otherwise named.

**Architecture accepted.** Keep `SpotterKit` byte-unchanged. The additive synchronized-group exceptions, TV-only app/test groups, `TEST_HOST`/`BUNDLE_LOADER`, host-only package linkage, separate UI scheme with `TEST_TARGET_NAME = SpotterTV`, and two separate TestAction flags are appropriate. With both flags the host initializes demo stores and renders `Color.clear` before installing view tasks or logo loaders (`Spotter/App/SpotterApp.swift:15–33,51–57`). Keep hosted tests offline; remote interaction belongs in XCUITest. The only permitted phone source edits in 7A are the TV-only viewport member and the two shared fixture imports (339–346); inspect those hunks and the existing iOS target/scheme, not just filenames.

### Required corrections

1. **Make the membership checks runnable and independent (98–104,175–179,343–346,449–453).** An existing Xcode-generated `Spotter.SwiftFileList` spells the directory `Preview\ Content`; `find` and decoded pbxproj paths spell it `Preview Content`. Parse/unescape file-list entries before exact set comparison, using literal path prefixes. Compare **approved task inventory → exception list → actual compiled set**, including `SpotterTVTests`' one shared test file, then four after Task 4. Comparing the manifest only to itself via the compiler can bless a substituted file. Check no TV paths in the unfiltered iOS lists. Record 72 shared app Swift files on the default Task 5 path, **71** if `FilterChipRow` becomes a counterpart; carry the net change into later phase inventories.
2. **Correct the result recipe (43,58,82–89,164–179,209,235,323,447–448,474).** On this Xcode, `xcresulttool get test-results summary --help` has no `--format`; JSON is default. Use a fresh result-bundle path for **each** red/green invocation, even when reusing derived data. Keep native summary counts separately from argument executions; inspect `get test-results tests` for the nine distinct passing license arguments rather than assuming `passedTests` expands them. Filtered ATS red is **5 functions / 13 executions: 1 failed, 12 passed**; 14 passing is for the full host. Full green milestones are 7/15 → 9/17 → 13/21, assuming two distinct league-label test functions. Fail closed on build/test failure, missing/unreadable results, zero executions, unexpected skips **or missing required cases/suites**. Exercise the zero-match path. UI explicitly opted out or genuinely undrivable is named BLOCKED, not a passing gate; a failed focus assertion is not a runner outage.
3. **Fix Task 5's oracle and red order (429–444).** `PreviewData.games[8]` is `401861196`; its `game.shortName` is **“2026-27 UEFA Nations League”**, not a team abbreviation. A scheduled card speaks the competitors' short names (`Game+Display.swift:40–41`), e.g. **Romania**. Pin ID plus a tomorrow-only fragment of the actual card accessibility summary (or a stable card identifier); assert it's absent on Today and appears on select. A hosted test must not import `TVUI`. Run the fixture characterization **before** adding the deliberately uncompilable row tests: suite filtering changes discovery, not compilation of the hosted target. Establish actual card focus before Select/held Select and compare the restored card's identity after Menu.
4. **Apply the simulator guard to the smoke too (47–51,69,180–185,298–303).** Use the full literal `8D12AB7B-BBAA-418F-BE22-3F2A0879688C`, validate the exact product, bundle, tvOS runtime and booted state before any direct install. Task 1 can verify launch/PID without a direct screenshot; use Task 3's guarded `--tv` path for the first clean capture. Mark in-process probe/remote attachments separately from clean-install captures. If describe succeeds, save the tree and actually run `scripts/ax-audit.py` on it (parent review finding 7). Keep the existing in-place owner-iPhone mirror exclusively on the iOS script path.
5. **Make the demo handoff and bookkeeping executable (53,195,369,402,463–480).** Defer single-player seeds to **Task 8**, ordinary Multiview tile seeds to **Task 9** (its UI tests and captures already launch `four`), and chooser/swap interactions to **Task 10**. Record those dependencies for 7B/7C. Land the approved slice plan before requiring a clean worktree (the draft is currently untracked); stage the plan checkboxes alongside task commits per `AGENTS.md`. Run the clean-status check **after** each commit.

### D1–D14 / Q1

| Delta | Decision |
|---|---|
| D1 | **Accept** per owner’s per-slice worktree rule. |
| D2 | **Accept** generated plist first; correct red count as above. |
| D3 | **Accept** deferring capture; drop direct Task 1 screenshot. |
| D4 | **Accept** disposable negative tests; reset the first mutation before proving the second. |
| D5 | **Accept** including TV in both additional scans. |
| D6 | **Accept** full guard; apply to direct smoke/probe too. |
| D7 | **Accept** 1920×1080 committed copies by default; see Q2. |
| D8 | **Reject as scheduled**; accept deferral from 7A with the 8/9/10 split above. |
| D9 | **Accept** iOS membership/build after project edits and both suites when shared seams change. |
| D10 | **Accept** unchanged `FeedCardLayout` as a pure helper for footer lines, not TV card widths. |
| D11 | **Reject as written**; use the competitor/card label oracle above. |
| D12 | **Accept** a TV-specific header with the same singular/plural accessibility wording. |
| D13 | **Accept** evidence-based counts subject to correction 2. |
| D14 | **Accept** measured baseline; reject zero/missing package or hosted results even for baseline. |

**Q2:** Use the proposed downscale unless the owner overrides it. Inspect full-resolution originals first; label resized copies, including any resized exported attachments. **Q3:** Yes to deferring unpresentable demos; not all Multiview hooks can wait until Task 10. **Q4:** Use `com.emeraldpi.spotter` for the agent build per spec §3; owner confirmation for the listing is still pending. **Q5:** Accept `Game.isLive` in TV view rendering under the existing rule. Helpers with a `now`, store logic, and cutoff tests still use `isLive(at:)`.
