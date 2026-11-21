# Schedule retry + diagnostics — Task 3 verification (2026-11-21)

Baseline `6ba758c`. Scope: Settings → Diagnostics, 200-entry live log, verbose toggle.

## RED
Tests written first; the app sources were stashed (`git stash push -u -- Spotter`) and the hosted suites run on the agent simulator. Result: `** TEST FAILED **` — compile errors for the missing `ScheduleDiagnosticLog`, `ScheduleDiagnosticLogEntry`, `ScheduleDiagnosticRow` and `ScheduleDiagnosticsPresentation`. No test counts (nothing compiled), nothing to mirror. (A first GREEN attempt then failed on three test-side compile mistakes — an argument order, a key path inside `#expect`, a deprecated error key — fixed in tests only.)

## GREEN
- Focused hosted run (`ScheduleDiagnosticsTests`, `ScheduleDiagnosticLogTests`, `ScheduleDiagnosticsPresentationTests`): exit 0, `** TEST SUCCEEDED **`, **24 tests in 3 suites**.
- Full `SPOTTER_DERIVED_DATA=<fresh> scripts/test.sh`: exit 0 (derived data `/private/var/folders/2x/yb1tc1yd18b04g_jn_2v1ggc0000gn/T/opencode/spotter-diagnostics.Ojg3md`).
  - Package (`swift test --package-path SpotterKit`) passed; Swift Testing runs reported 38, 26, 15, 41, 20, 10, 148, 81, 152 and 74 tests.
  - Debug build `** BUILD SUCCEEDED **`; hosted `SpotterTests`: `** TEST SUCCEEDED **`, **404 tests in 52 suites**.
  - Mirror: the script's in-place `xcrun simctl install` onto owner iPhone `E4622C39-E9F0-40EE-A185-74893B668F50` succeeded (exit 0; the simulator was booted).
  - Warnings: only a pre-existing one in `SpotterTests/MultiviewLayoutGeometryTests.swift:112`; none in new/changed files.

## Release
`xcodebuild -configuration Release … -derivedDataPath /private/var/folders/2x/yb1tc1yd18b04g_jn_2v1ggc0000gn/T/opencode/spotter-diagnostics-release.VKn8TK build` → `** BUILD SUCCEEDED **`, no warnings in project files.
- `strings` on the Release `Spotter` binary: no `SpotterPhase5Demo`, `SpotterPlaybackDemo`, `SpotterMultiviewDemo`, `SpotterDemoContent`, `SpotterOpenGame`, `SpotterInitialTab`, preview-fixture names (`DiagnosticsPreviewFixtures`, `seedDiagnostics…`) or "Diagnostics – " preview titles.
- Present as intended: "Verbose request logging", "Request details unavailable.".
- Known, pre-existing: the Release bundle still contains `header-nba.json` and `header-soccer-discovery.json` (Preview Content synchronized group; see AGENTS.md gotchas). Not changed here.

## Observed (pinned in tests) copy
- Row: title `Soccer / All leagues`; details `Header`, `OK`, `Attempts per URL: 1`, `Requests: 1`, `Games: 7`, `850 ms`, date/time (en_US, UTC); `Basketball / nba`, `Scoreboard`, `HTTP 502`, `32 sec`.
- Summary log: `Soccer / All leagues · OK · Games: 3 · Attempts per URL: 2 · 3 sec`.
- Attempt log: `Soccer / All leagues · Request 2 · Attempt 2 · Timed out · 15 sec · site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&dates=20270115-20270116`; rejected label ends `Request details unavailable.`.
- Retry log: `Soccer / All leagues · Request 1 · Retrying once in 2 seconds`.
- Hostile secrets (userinfo, path token, query token, localized error description inside a `URLError`) never appear in rows, log lines, timestamps or `String(describing/reflecting:)` of the report/entries, including after stale/cancelled fetches and last-lease cancellation with verbose on.

## Captures
**None.** Xcode's `RenderPreview` refused (agent not approved for Xcode tools), and demo launch arguments would need files outside this task's list, so no empty/report/verbose, light/dark or large-text screenshots exist. The three `#Preview`s (empty; report + verbose + `.accessibility3`; report dark) are in `ScheduleDiagnosticsView.swift` under `#if DEBUG` but unrendered.

## Pending owner/manual checks
- Settings → Diagnostics navigation and back.
- Toggle behavior live (on adds attempts/retries as they arrive; off removes them at once).
- Light/dark, large text and long ESPN labels readable and wrapping; VoiceOver reads the toggle value.
- Background live-poll cancellation (leaving the screen/backgrounding drops late diagnostics).
- Preview rendering of the three Diagnostics previews.
- No live failure reproduction was run.
