# Phase 7D implementation review addendum

**Reviewed diff:** `3a61c58..1d22e1f` on `phase-7d`<br>
**Date:** 2026-11-25
**Verdict:** **Request changes — one Q7 UI-test coverage gap.** This is not a reproduced product defect; the view and model code appear to implement the behavior, but the plan's remote-interaction acceptance evidence is missing.

## Finding

### P2 — Q7: editor error presentation and Cancel during an in-flight check are not covered by XCUITest

**Fix class:** UI test only.

**Plan requirement:** `2026-11-24-phase-7d-slice.md` §0.2, item 4 (line 40): “The editor's validation error stays visible and Cancel reachable during submission.”

**Implementation locations:**

- `SpotterTV/Features/Sources/TVSourceEditorView.swift:47–50` renders `model.problem.message`.
- `SpotterTV/Features/Sources/TVSourceEditorView.swift:54, 65–85` disables the editable sections while submitting, shows the progress section, and leaves the separate Cancel section enabled.
- `Spotter/Features/Sources/SourceEditorModel.swift:91–114, 126–131` implements submit/error and cancel behavior.

**Missing UI cases / required assertions:**

1. **Validation error remains visible:** In an empty-library UI launch, enter a nonblank invalid M3U address such as `not a url`, focus and select `source-editor-add`, then assert the editor remains open and the visible error is exactly `Enter a full address, like http://example.com:8080.`. Assert Cancel can be focused and selected, the editor closes, and no source row was added.
2. **Cancel during submission:** Use a deterministic held source-check response (a test fixture or held loopback response; do not rely on a timing race). After selecting Add, wait for the progress state, then assert `source-editor-cancel` remains focusable and enabled. Select it while the check is still held; assert the editor closes and no source is saved.

These are separate states: `SourceEditorModel.submit()` clears an old problem at the start and sets a new problem after the awaited check fails, so the test should verify error visibility after failure and Cancel reachability during a separate pending check rather than expecting both states simultaneously.

**What the current tests establish:** `SpotterTVUITests/TVSourcesUITests.swift:34–46, 51–69, 72–102` covers the idle form, keyboard binding, both editor kinds, and idle Cancel/focus restoration. It contains no assertion for a failed submission's error text and does not navigate to Cancel while a check is in progress. The shared-model tests `SpotterTests/SourceEditorModelTests.swift:104–148, 202–219` cover invalid-address propagation, submit state, and model cancellation, but do not exercise tvOS focus or the rendered editor.

## Verification and scope

- **Fresh ordinary TV rerun:** `tv-ui: passed=49 failed=0 skipped=0`. The recorded full final gate reports `tv-unit: passed=79 failed=0 skipped=0` (58 functions / 79 executions).
- **Gated classes in the ordinary run:** `tv-spike: NOT RUN` and `tv-loopback: NOT RUN`, as intended; neither is counted in the 49 UI tests. Separately, on the final build, each required loopback method ran in its own fresh invocation/result bundle and passed **1/1, 0 skips/failures, exit 0**. The joined-video gate passed: crop YAVG 127.148 and 127.380, difference YAVG 6.398, and the burn-in clock/frame advanced.
- **Rules and Release:** `scripts/rules-check.sh` reported **17 PASS + 1 INFO**; `scripts/release-check.sh` reported **15 PASS**.
- **Membership:** the approved inventory, project exception list, and compiled TV file list agree at **116 shared Swift files + 3 resources**; the `…0133` test membership remains **4**. The compiled iOS set is 175 on-disk files plus generated `GeneratedAssetSymbols.swift` (176 total), with no TV source path.
- **Boundary:** the diff against `phase-7-tvos` is within the allowlist; `SpotterKit/`, `Spotter/`, and `SpotterTests/` are untouched. The only `127.0.0.1` literal under the app trees is the pre-existing Slice 7B spike exception; no Sources priority-move UI was added.
- **iOS/package baseline:** package **657** and hosted **468** tests passed. `scripts/test.sh` exits **149** only at its in-place owner-simulator mirror because that simulator is Shutdown; the recorded test results themselves passed.
- **Worktree scope:** this addendum is the only requested change. No product code is changed and no merge is performed.
