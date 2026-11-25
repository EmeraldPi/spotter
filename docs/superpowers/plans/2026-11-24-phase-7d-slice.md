# Phase 7 Slice 7D — Execution Plan (Sources, Search, Settings, About, Diagnostics)

> **For the coding subagent (`claude-agent/sonnet`):** work task by task, in order, in the worktree `/Users/connor/Documents/GitHub/spotter/.worktrees/phase-7d` (branch `phase-7d`, cut from `phase-7-tvos` at `3a61c58`, which contains landed 7A, 7B and 7C). Steps use checkboxes.
> - Once the plan reviewer has accepted this plan and its amendments are folded into §0, **commit this plan file first** (`docs(phase7): slice 7D execution plan`).
> - After that, commit after each task (§7 lists the commits).
> - The orchestrator merges **only** into `phase-7-tvos`, and only after the implementation review (`openai/gpt-6-luna#max`). Never merge into `main`.

**Parent plan:** `docs/superpowers/plans/2026-11-24-phase-7-tvos.md`, Slice 7D (Tasks 11–14). **Where this file and the parent disagree, this file wins for 7D.** §2 lists every disagreement and its reason. Interfaces copied from the parent are marked *(parent)*.

**Spec:** `docs/superpowers/specs/2026-11-23-spotter-tvos-design.md` §2 (Sources add/edit/validate/refresh/enable/delete; Search; Settings; Diagnostics; About with the identical license bundle) and §6 (Sources forms with TV keyboard entry only; reorder without drag for favorites and league order; Settings/About/Diagnostics same content; the Search tab owns a visible field).

**Phase review:** `2026-11-24-phase-7-tvos-REVIEW.md`. Findings **1, 4, 6 and 7** drive this slice (§3). Finding 10 applies to the bookkeeping.

**Precedent:** the §0 sections of `2026-11-24-phase-7a-slice.md`, `…-7b-slice.md` and `…-7c-slice.md`, plus their REVIEW files.

**Planner:** `claude-agent/opus`. **Plan reviewer:** `openai/gpt-6.2-astra`.

---

## 0. Review amendments

Plan review `2026-11-24-phase-7d-slice-REVIEW.md` (`openai/gpt-6.2-astra`, ACCEPT WITH CHANGES, `ab6bc1a`). Everything below supersedes §§1–7 where it conflicts.

### 0.1 Rulings Q1–Q8

- **Q1 gated class.** Only the gated classes (`TVSpikeUITests`, `TVLoopbackUITests`) are excluded from the ordinary run, with separate NOT RUN lines. At the slice gate both loopback methods are required on the **final build**, each on its own fresh agent-TV install and in its own fresh result bundle: expected identity, one execution, one pass, zero skips/failures, successful command. The external video measurement is required too. The default UI count includes neither gated method.
- **Q2 runner exception.** The runner compares the supplied string to the exact credential-free fixture **before** launching, echoing or building arguments: absent → explicit skip, mismatch → fail without printing it. No fixture URL literal in either app (the 7B spike is the only existing app exception). Branch B's app-side DEBUG parser must independently reject anything except the loopback fixture shape (exact `http` scheme, IPv4 loopback host, port, path; no userinfo/query/fragment), comparing components without embedding the whole URL; invalid input neither prefills nor submits. No owner credentials or Mac-loopback recipe in an owner check.
- **Q3 logo-free offline.** `isDemo == false`, real Sources/Keychain, cache, matching, live runtime and validation driver. The production-path loopback uses `ScheduleStore(previewGames: [])` (offline). New demo UI paths that need games use the same fixture IDs/teams/dates/scores **without either logo URL** in TV test launches; fixture channel logos must not fetch remotely. An offline schedule loader alone is not claimed to keep ESPN out of UI tests. `DEMO_PATTERN` is extended for every new launch flag (including any conditional prefill flag); Release is checked; tests cover demo precedence and flag absence as well as presence.
- **Q4 typing probes, separate.** Probe after a real editor exists: keyboard presentation, correct focus, element/app injection and model binding (Add goes disabled → enabled); retain the actual failure evidence. Probe **Search separately** (a URL-field failure does not establish Search is untypeable): also try a remote-selected on-screen character and observe query/results change. A broken field/navigation/binding is a product failure: fix the TV view (try the planned `TextField` fallback), rerun. Only an established automation limitation permits prefill, only for the unavailable interaction; real field-focus/keyboard/Cancel coverage stays. Prefill seeds the draft/query once, DEBUG + offline flag only, never auto-submits, navigates away, seeds channels or bypasses validation; fallback arguments are passed explicitly. Typing is recorded as unverified where applicable and the exact physical keyboard step (owner's source) goes to Task 17.
- **Q5 storage.** Best effort; no `SourcesStore`, storage-policy or package change. A failed ordinary first save/reopen blocks; it is not an eviction outcome. Sources shows stored order only. Move controls are favorites and league order only.
- **Q6** `TVSearchTeamRow` up front. Its independent star needs a visible focus indication and an action distinct from opening the next game: verify both focus stops, compare focused/unfocused star captures, check the changed favorite label on the same result.
- **Q7** Swift Testing for storage/projections/policy; XCUITest for remote interaction. VoiceOver, Reduce Motion, Differentiate Without Color and Full Keyboard Access, by screen/interaction, go to 7E Task 15 (exercise and restore supported settings, record unsupported cases). A label sweep is not an AT pass.
- **Q8** No advancing normal-player video → no slice pass. Keep the 7B full-resolution controls, fixed overlay-free crops, both brightness values `>24`, luma difference `>1`, visible burn-in advance, same continuous foreground launch. A broken fixture/control means repair and rerun, not an engine diagnosis; failed measurements are retained. No threshold tuning, no inconclusive-as-pass.

### 0.2 Required amendments to the steps

1. **Join persistence to playback (Tasks 11–12).** In the joined case, after production Add reports one channel, `terminate` and relaunch **without uninstall**, wait for the loaded saved row, then use the real Search tab and field. The other gated case stays a standalone save/reopen check. Real source lookup/validation must not be bypassed (review the production call path). Match the exact channel name and source of the selected row, assert the same channel title inside `tv-player` before the chrome fades, and on Menu assert focus on that row via its scoped descendant. The demo row-play test does the same identity check. `Pause.value == "Playing"` reflects `wantsToPlay`, not decoded motion. `app.processIdentifier` is not available in the tvOS XCUI headers: use foreground state at both captures (7B runner A); a PID, if reported, is sampled on the host for the exact simulator + bundle while the test runs. No private API, no post-teardown PID.
2. **Handoff oracle (Task 12 / §5).** The search engine matches all tokens against **one** team's fields; no team contains both "Jazz" and "Clippers". The **game** `401910006` matches. Require the visible field and the matching **game** result (its scoped navigation row with both teams), not a team hit. Also assert the field value `Jazz Clippers` (if not exposed, record the limitation and keep field + game assertion). The field locator also finds a `TextField` fallback. Remove `search-placeholder` in Task 12; remove `TVPendingTabView` and all references in Task 14. In About, "URL as text" applies only to external URL rows; internal disclosure/license navigation must still work.
3. **Reproducible loss experiment (Task 11).** Finish seed work, verify fresh metadata and the specific cached channel on disk. Remove only `channels.bin`, construct a **new** library/store over the same directory and secrets, wait through startup/refresh, compare **channel-load** calls and resulting channels (`matchContent()` memoizes by revision; a surviving `guide.bin` can yield a `SourceContent` with zero channels, so assert channel contents, not an empty outer array). Forced Refresh Now must restore the exact channel. Independent index-loss case: keep the old UUID and check its known `sourceSecrets(oldID)` account after re-add with a distinct ID; `InMemorySecretStore` has no enumeration, so only that known orphan account is counted. Tests are named from observation; they are simulated losses, not pressure evidence.
4. **Executable focus/label sweep (Tasks 11–14).** Run on the named screen **before** dismissing/navigating; visit League Order (exercise a move), disclosure and the focused license end, both editor kinds and the other destinations. Bounded traversal into off-screen sections, assert expected controls exist first (zero hits is vacuous). Check the semantic label of each actionable focus stop (a cell may have an empty wrapper label with a labeled actionable descendant: `TVUI.focusedRow`/`menuItem`); don't fail inert wrappers or excuse an unlabeled action because a sibling has text. Multi-action rows need individually scoped names and focus. Same scoped focus rule for edit/Cancel restoration. The editor's validation error stays visible and Cancel reachable during submission.
5. **Counts and red/green honesty.** Membership `98 → 107 → 111 → 113 → 117` (V-AP unshare → `112 → 116`); `…0133` stays 4, resources 3; compare exact inventories and compiled sets, not counts. From baseline `42/55` hosted and 32 UI: `47/60 → 48/61 → 56/69 → 57/78` and UI `37 → 40 → 44 → 47`. Record actual method identities, parameter executions and branch deltas (including parser/focus cases), registered in `test-tv.sh`. Characterization of unchanged storage is not a behavioral red. New hosted tests referencing missing symbols can stop the whole scheme compiling: stage separate compilable red probes or record the compile failure as such; never report predicted UI assertion failures as executions. Keep iOS/package baselines, Release/rules gates and the explicit zero-match negative check.

### 0.3 Orchestrator-level notes

- The §0 counts above are planned; measured counts replace them in the commit messages and AGENTS.md.

---

## 1. Worktree state (read-only probes, 2026-11-25)

| Probe | Result | Consequence |
|---|---|---|
| HEAD / status | `3a61c58`, clean, branch `phase-7d` | baseline. Task 0 checks ancestry with `git merge-base --is-ancestor 3a61c58 HEAD` |
| `…0104` (Spotter → SpotterTV) | 101 entries: **98 `.swift`** + 3 resources | 7D adds 9 → 4 → 2 → 4: **107 → 111 → 113 → 117** (§4.2) |
| Already shared and relevant | `SourceEditorRoute`, `InitialSourceEditorArgument`, `SourceDraft`, `SourceLoading`, `LiveSourceLoading`, `SourcesStore`, `SearchStore`, `SearchRoute`, `SearchNavigationState`, `OpenSearchAction`, `SettingsRoute`, `ScheduleDiagnosticLog(Entry)`, `Phase5DemoScenario`, `InitialPhase5Argument`, `Phase5PreviewData`, `PreviewData`, `OfflineScheduleLoader`, `EngineInfo` | consumed only |
| `…0133` (SpotterTests → SpotterTVTests) | 4 `.swift` (`FakePlaybackEngine`, `FakePlaybackRuntime`, `PlaybackAppFixtures`, `PrivacyManifestTests`) | stays 4. `SpotterTests/StubSourceLoading.swift` has `@testable import Spotter`; sharing it would need a fifth shared-file `#if os()` branch. 7D writes a TV-local stub instead (D7) |
| `TVRootView` | Sources and Settings tabs are `TVPendingTabView(title:)`. Search tab is `TVPendingTabView(title: "Search", oracleID: "search-placeholder", oracleValue: searchNavigation.query)` under DEBUG | Task 11 replaces Sources, Task 12 replaces Search and removes the oracle, Task 13 replaces Settings, Task 14 deletes `TVPendingTabView` (§5) |
| `search-placeholder` consumer | `TVGamePageUITests.testNoStreamsOffersSearchChannels` reads it (value `TVUI.noMatchSearchQuery` = "Jazz Clippers") | retargeted in Task 12 to the real search field plus a result (§5) |
| `SpotterTVApp` | demo branch: all preview stores. Production branch: real stores. No mode with production Sources/playback and an offline schedule | Task 11 adds the DEBUG `-SpotterOfflineSchedule` mode (D2), used by every loopback test, so ESPN is never contacted from a UI test |
| `ScheduleStore(previewGames:)` (DEBUG) | its client uses `OfflineScheduleLoader` (every request fails locally) and a throwaway cache file | the offline-schedule mode is exactly `PreviewData.scheduleStore()` in the production branch. Its `start()`/polls fail offline and keep the seeded games |
| `TVUI.launch` | always prepends `-SpotterDemoContent` | Task 11 adds `TVUI.launchProduction(_:)` (no demo flag) for loopback tests |
| `test-tv.sh` | 42 functions / 55 executions, UI 32. `-skip-testing:SpotterTVUITests/TVSpikeUITests`. **Any skip fails the run** | gated loopback tests cannot sit in a class the default run executes. 7D puts them in one gated class, `TVLoopbackUITests`, which the default run skips by class and reports as NOT RUN (D1) |
| `release-check.sh` | `demo-strings-list` fails on any `"-Spotter…"` literal in `Spotter`/`SpotterTV` not in `DEMO_PATTERN` | the two new flags must be added to `DEMO_PATTERN` (Task 11). 15 PASS stays 15 |
| `rules-check.sh` `tv-app-wiring` | 10 tokens must appear in both app files | the offline-schedule branch must keep every token. 17 PASS + 1 INFO stays |
| Phone `SourcesStore` | `refreshIfNeeded()` refreshes each enabled source non-forced. `matchContent()` skips a source whose cache read throws (`try?`) | finding 1: whether a missing cache under a fresh index timestamp is reloaded is **observed**, not assumed (Task 11 V-FL) |
| Phone `SearchTeamRow` | `NavigationLink` + a `.borderless` star in one row | not shared. `TVSearchTeamRow` is a counterpart (D4) |
| Phone `AppearanceSettingsSection` | a plain `Picker` in a `Section`, no style | shared as a system control, with a VERIFY branch (V-AP) |
| Bundled licenses | all nine have ≥ 4 runs of `\n{2,}` (Anime4K 4, zimg 5, dav1d 4) | `split(text).count > 1` holds for every resource |
| `Phase5PreviewData` | `favorites` seeds ≤ 5 favorites; `hidden` seeds one present and one absent league; `license` pushes About → AetherEngine disclosure → its license; no Diagnostics scenario | Settings UI tests use these. Diagnostics is reached from the Settings root with the remote |
| `find Spotter -name '*.swift' \| wc -l` | 175 | 7D adds no `Spotter/` file and edits none |

---

## 2. Deltas from the parent plan (reviewer: accept or reject each)

- **D0 Branch.** Commits go on `phase-7d`, as in 7A–7C.
- **D1 One gated loopback class, `TVLoopbackUITests`.** The parent put the gated plain-HTTP test in `TVSourcesUITests` and the joined flow in `TVSearchUITests`. `test-tv.sh` fails on any skip, so a gated case inside a default-run class would make every ordinary run red. Both gated cases live in `SpotterTVUITests/TVLoopbackUITests.swift`:
  - `testPlainHTTPPlaylistLoadsChannelsAndSurvivesRelaunch` (Task 11; Review Focus 4; finding 1);
  - `testLoopbackSourceToPlayerJoinsValidation` (Task 12; finding 4; Review Focus 1).

  `test-tv.sh` gains `-skip-testing:SpotterTVUITests/TVLoopbackUITests` next to the spike skip, and prints `tv-loopback: NOT RUN (gated; not green) — evidence in docs/superpowers/verification/2026-11-25-phase-7d-loopback.md`. These cases are never counted in the `tv-ui` line. Each runs in **its own** `xcodebuild` invocation after an agent-sim uninstall (§4.5), so each starts on a fresh container. Each also asserts its precondition: on first launch the Sources tab shows "No sources yet". A reused container then **fails** instead of passing silently.
- **D2 `-SpotterOfflineSchedule` (DEBUG, TV only).** This flag gives production Sources, Keychain, preferences, matching, `PlaybackRuntime.live()` and `PlaybackDriver(isEnabled: true)`. Only the schedule store is `PreviewData.scheduleStore()`, which is offline.
  - It meets finding 4 ("isolate schedule traffic with an offline fixture") without starting ESPN from any UI test.
  - It is ignored when `-SpotterDemoContent` is present (demo wins).
  - It lives in `SpotterTV/App/TVOfflineScheduleArgument.swift`, with a pure `isEnabled(in: [String]) -> Bool` seam for the hosted test.
  - Both new flag literals are added to `release-check.sh` `DEMO_PATTERN`.
- **D3 Non-gated keyboard probe first (Task 11 Step 0).** Before any loopback work, `TVSourcesUITests.testTypedPlaylistURLReachesTheField` runs in demo mode with no network:
  - open Add Source, focus "Playlist URL", `typeText("http://example.invalid/list.m3u")`, Menu out of the keyboard;
  - the field's `value` equals that text;
  - Cancel. Nothing is submitted.

  The outcome selects **Branch A** (typing works: both gated cases type, as the parent says) or **Branch B** (V-KB) once, for the whole slice. No later task rediscovers it.
- **D4 `TVSearchTeamRow` counterpart; `SearchTeamRow` is not shared.** The parent shares it behind a focus VERIFY. Review finding 6 already ruled the same way for `HiddenLeaguesSettingsView`. The phone row puts a `NavigationLink` and a `.borderless` star inside one row; tvOS `.borderless` gives no lift and no highlight. The counterpart keeps the same content, labels and accessibility label. Its star is `.buttonStyle(.bordered)`, a separate focus stop to the right of the link. Membership is therefore 4, not 5, in Task 12.
- **D5 `TVSettingsUITests` is created in Task 13, not Task 14.** Finding 7 asks for Move/Unhide exercised through the remote, plus a "focused Move Down" attachment with a producer. Task 13 therefore adds its own UI tests. Task 14 extends the same class.
- **D6 Simulated file-loss test names follow the observed behavior (finding 1, V-FL).**
  - The parent names `missingCacheWithFreshMetadataStillReloadsChannels`, which assumes a reload.
  - The review notes that a fresh index timestamp *can suppress* that reload (`SourceRefreshPolicy`).
  - Changing `SourcesStore` would change iOS behavior. That needs an owner decision (finding 6) and is **out of scope**.
  - Step 0 observes the behavior once, and the test pins what it saw (V-FL).
- **D7 A TV-local `SpotterTVTests/TVStubSourceLoading.swift`.** It conforms to `SourceLoading`, returns a fixed `ChannelLoad` and counts calls. It is not a share of `StubSourceLoading`, which would need a fifth `#if os()` seam (§1).
- **D8 Launch-argument seams are tested.** `TVLaunchArgumentTests` covers the two new flags as pure parsers: presence only, and `-SpotterOfflineSchedule` is inert under demo content. Two functions.
- **D9 Extra non-gated UI tests beyond the parent.** Each one closes a finding-7 gap ("exercise … source edit/cancel, Move/Unhide, the Diagnostics toggle, a focused license end"):
  - **Sources:** `testEditorCancelReturnsFocusToTheSameRow`, `testRowMenuOffersSourceActions`, `testDeleteAsksFirstAndCancelKeepsTheSource`;
  - **Search:** `testTeamStarTogglesFavoriteWithoutOpeningTheGame`;
  - **Settings:** `testFavoritesMoveDownReordersAndRemoveDrops`, `testHiddenLeagueUnhideRemovesTheRow`, `testHourStepperChangesOnClickOnly`, `testAppearancePickerSelectsOnClick`, `testDiagnosticsToggleFlipsOnClick`.
- **D10 Label sweep helper (finding 7).** `TVUI.assertEveryControlIsLabeled(_ app:)` checks every `buttons`, `textFields`, `secureTextFields`, `searchFields`, `switches`, `cells` and `links` element that exists and is hittable. Each must have a non-empty `label`, or, for a text field, a non-empty `placeholderValue`. The helper is called at the end of one test per new screen (Sources list, editor M3U, editor Xtream, Search results, Settings root, Favorites, Hidden, League Order, About, Diagnostics). It adds no test functions.
  - This is a label sweep, **not** an AT audit. VoiceOver, Reduce Motion, Differentiate Without Color and the Full Keyboard Access exercise on the agent TV stay in **7E Task 15** (handoff, §5).
- **D11 Cancel and Save/Add as last-section rows in the editor** *(parent)*. 7C D6 found that toolbar items in a tvOS sheet are unverified. "Cancel" stays enabled while a check is submitting. Menu is blocked (`.interactiveDismissDisabled`) only while submitting.
- **D12 Counts.** All counts are measured minima, as functions / executions (unit) or tests (UI), from Task 0. Update them from the actual inventory. iOS and package totals are unchanged, because no shared or iOS file is edited.

---

## 3. Review findings applying to 7D, and how they are discharged

| Finding | 7D obligation | Where |
|---|---|---|
| **1** (best-effort storage, owner decided) | **Real save/reopen.** A loopback M3U added through production `SourcesStore` + `KeychainSecretStore` + `LiveSourceLoading` stays listed with its channel line after terminate/relaunch on the same install (D1, gated).<br>**Simulated file loss** (hosted, disposable dir, `InMemorySecretStore`, TV-local stub loader): (a) channels cache removed under fresh index metadata, with the observed refresh path pinned and Refresh Now restoring the channels; (b) index removed with fake secrets present, giving an empty library, no crash, re-add working and the orphaned secret count recorded. Both are labeled "simulated file loss", never a pressure test.<br>A refused first save would be a broken feature, not an accepted purge: the gated test fails | Task 11 |
| **4** (no joined real flow) | Gated `testLoopbackSourceToPlayerJoinsValidation`, in one installation:<br>add the plain-HTTP playlist → open the Search tab → enter "Loopback" in the **real** search field → select exactly "Loopback Sports HD" → production `SearchPlaybackEntry` → `coordinator.play` → real `PlaybackDriver` validation (restrict → lookup → reconcile) → `AetherPlaybackEngine` → `TVPlayerView`.<br>Two captures with a luma gate on the video region prove the pattern advances. Menu returns focus to that row.<br>Schedule traffic is offline (D2). The prefilled-result tests are kept, but no longer stand in for input | Task 12 |
| **6** (scope in task defaults) | No source-priority Move UI. TV Sources lists stored order (owner decision 2026-11-24); `SourcesStore.move` is not consumed; the footer copy is unchanged. `TVReorderStep`/`TVReorderButtons` serve favorites and league order only (Task 13). `HiddenLeaguesSettingsView` gets a TV screen. No `SourcesStore` policy edit (D6) | Tasks 11, 13 |
| **7** (AT/focus acceptance) | XCUITest is only for UI. Bounded moves, `hasFocus`, stable identifiers, state after the action. Every interactive surface of 7D is exercised (D9). Label sweep per screen (D10). Producers for every promised attachment: focused Move Down, focused Unhide, focused license end, Diagnostics. AT settings are handed to 7E Task 15 by name | all |
| **10** (bookkeeping) | Compile reds are labeled as such; behavioral reds name their assertion. Functions and executions are counted separately. Zero, skipped, unavailable or gated-not-run is never PASS. A fresh result path for every invocation | all |

---

## 4. Conventions carried from 7A–7C

### 4.1 Commands

```bash
cd /Users/connor/Documents/GitHub/spotter/.worktrees/phase-7d
TV_UDID=8D12AB7B-BBAA-418F-BE22-3F2A0879688C
TV_DEST="platform=tvOS Simulator,id=$TV_UDID"
D=$(mktemp -d "${TMPDIR:-/tmp}/spotter-7d.XXXXXX")
R() { mktemp -d "${TMPDIR:-/tmp}/spotter-7d-r.XXXXXX"; }   # fresh parent per invocation; the bundle path never pre-exists
# TV unit
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTV -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$(R)/r.xcresult" -only-testing:SpotterTVTests/<Suite>
# TV UI
xcodebuild test -project Spotter.xcodeproj -scheme SpotterTVUI -destination "$TV_DEST" -derivedDataPath "$D" \
  -parallel-testing-enabled NO -resultBundlePath "$(R)/r.xcresult" -only-testing:SpotterTVUITests/<Class>
xcrun xcresulttool get test-results tests --path <bundle>   # JSON by default, no --format
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh          # iOS; exit 149 = owner iPhone sim Shutdown (Gotcha): compare counts
scripts/rules-check.sh                                      # 17 PASS + 1 INFO
scripts/release-check.sh "$(mktemp -d)"                     # 15 PASS
```

- **Simulators:** only the agent TV `8D12AB7B-…`, and the agent iPhone `0F9489BB-…` only through `test.sh`. Never `name=` or `booted`. Never `F282C27C-…`, `5CA7633F-…` or an owner device. Never install a TV build anywhere else.
- **Fail closed:** a build or test failure, an unreadable bundle, zero executions, an unexpected skip or a missing required case all FAIL. Once in the slice, run a zero-match filter (`-only-testing:SpotterTVTests/NoSuchSuite`) through the `summarize` gate. It must fail.
- **Single XCTest methods:** `-only-testing:SpotterTVUITests/TVLoopbackUITests/<method>` is allowed for XCTest (not Swift Testing; Gotcha). The executed count must be exactly 1.

### 4.2 TV shared-set check (three-way)

The check compares three sets: **approved inventory (below) → pbxproj `…0104` list → compiled `SpotterTV.SwiftFileList`.**
- Unescape `\ ` in file-list entries.
- Match with the prefixes `$PWD/Spotter/` and `$PWD/SpotterTV/` (the trailing slash matters).
- Use a scratchpad `python3 -I` helper and never commit it.
- `$PWD/SpotterTV/**.swift` in the file list must equal `find SpotterTV -name '*.swift'`. After Task 14 that set must not contain `TVPendingTabView.swift`.

| After | `.swift` in `…0104` | Added (relative to `Spotter/`) |
|---|---|---|
| 7C | 98 | — |
| Task 11 | **107** | `Features/Sources/SourceEditorModel.swift`, `M3UFields.swift`, `XtreamFields.swift`, `GuideOverrideField.swift`, `XtreamSuggestion.swift`, `LoadProgressText.swift`, `LoadProgressView.swift`, `SourceStatusLine.swift`, `SourcesEmptyState.swift` |
| Task 12 | **111** | `Features/Search/SearchTrigger.swift`, `SearchPresentation.swift`, `SearchPlaybackEntry.swift`, `SearchGameRow.swift` |
| Task 13 | **113** | `Features/Settings/SettingsEditActions.swift`, `AppearanceSettingsSection.swift` |
| Task 14 | **117** | `Features/About/AboutLookup.swift`, `AppBuildInfo.swift`, `Features/Diagnostics/ScheduleDiagnosticsPresentation.swift`, `ScheduleDiagnosticRow.swift` |

- **Not shared, ever:** `SourcesView`, `SourceRow`, `SourceEditorView`, `SourceKindPicker` (segmented; TV uses `TVChoiceButtons`), `SearchView`, `SearchResultsList`, `SearchChannelRow`, `SearchTeamRow` (D4), `SettingsView`, `FavoritesSettingsView`, `LeagueOrderSettingsView`, `HiddenLeaguesSettingsView`, `RefreshIntervalsSettingsSection`, `AboutView`, `OpenSourceDisclosureView`, `DisclosureRouteView`, `LicenseTextView`, `ScheduleDiagnosticsView`.
- `…0133` stays at 4. Resources: unchanged (3).
- **Branch (V-AP):** if `AppearanceSettingsSection` is replaced, Task 13 adds 1, not 2 (**112**), and Task 14 ends at **116**.

### 4.3 iOS set check (after every pbxproj edit)

- The iOS `Spotter.SwiftFileList` must equal `find "$PWD/Spotter" -name '*.swift'` (175).
- No `$PWD/SpotterTV`, `SpotterTVTests` or `SpotterTVUITests` path may appear in any iOS file list.

### 4.4 Boundary check (after every commit; mandatory at the slice gate)

```bash
git status --porcelain                        # empty
git diff --name-only phase-7-tvos...HEAD      # ⊆ allowlist
git diff --stat phase-7-tvos -- SpotterKit Spotter SpotterTests   # empty (7D edits no shared or iOS file)
grep -rn "127\.0\.0\.1" SpotterTV Spotter     # only the existing spike line in SpotterTV/Preview Content/TVSurfaceSpikeArgument.swift
grep -rn "sourcesStore.move\|\.onMove" SpotterTV   # empty (finding 6: no source-priority UI)
```

**Allowlist:**
- `Spotter.xcodeproj/project.pbxproj` (the membership list only);
- `SpotterTV/**`, `SpotterTVTests/**`, `SpotterTVUITests/**`;
- `scripts/test-tv.sh` (required identities and the loopback skip/line);
- `scripts/release-check.sh` (`DEMO_PATTERN` only);
- `docs/screenshots/phase-7/7d/**`, `docs/superpowers/**`, `AGENTS.md`.

### 4.5 Loopback runs (agent-only, never committed)

```bash
S=$(mktemp -d "${TMPDIR:-/tmp}/spotter-7d-loop.XXXXXX")
# Task 6 fixture recipe (spike record): ffmpeg testsrc2 1920x1080@30 + 440 Hz sine → libx264/aac → HLS, 2 s segments, 6 listed, in $S
printf '#EXTM3U\n#EXTINF:-1 tvg-id="loop" group-title="Loopback",Loopback Sports HD\nhttp://127.0.0.1:8765/live.m3u8\n' > "$S/spotter-p7.m3u"
( cd "$S" && python3 -m http.server 8765 --bind 127.0.0.1 ) &     # background; stopped afterwards
curl -fsS http://127.0.0.1:8765/spotter-p7.m3u && curl -fsS http://127.0.0.1:8765/live.m3u8 | head -3   # retry once after 8 s if ffmpeg is still starting
# before EACH gated case:
xcrun simctl list devices | grep 8D12AB7B-BBAA-418F-BE22-3F2A0879688C          # the agent TV, Booted
xcrun simctl uninstall 8D12AB7B-BBAA-418F-BE22-3F2A0879688C com.emeraldpi.spotter   # agent sim only
TEST_RUNNER_SPOTTER_LOOPBACK_M3U=http://127.0.0.1:8765/spotter-p7.m3u xcodebuild test -scheme SpotterTVUI … \
  -only-testing:SpotterTVUITests/TVLoopbackUITests/<method>
# afterwards: kill ffmpeg + http.server (pgrep empty), then uninstall the agent TV app again (its container holds a loopback source)
```

- The gated tests skip with `XCTSkipIf` when `SPOTTER_LOOPBACK_M3U` is empty. They `XCTFail` before launching when the value is not exactly the fixture string. This is the 7B spike pattern: the only loopback literal in a committed file is the runner-side check in `TVLoopbackUITests` (Q2).
- The **app** has no loopback literal. It receives the URL only by remote-driven typing (Branch A) or the Branch B prefill flag.
- `-SpotterOfflineSchedule` is always passed. ESPN is never contacted.
- `127.0.0.1` never appears in an owner-hardware step (Task 17 owner steps use the owner's own source).

### 4.6 Captures

- **Path:** only `SPOTTER_APP=<Debug SpotterTV.app> scripts/agent-capture.sh <out.png> --tv [--wait s] -- <args>`.
- **Before trusting a capture:** inspect the full-res original in `$TMPDIR/spotter-tv-fullres`.
- **UI-test attachments:** export with `xcresulttool export attachments`, then `sips -Z 1920` (label them resized).
- **Write-up:** for every image, record what it shows, where focus is, and whether the focus change is visible.
- **Afterwards:** leave the agent TV booted and dark.

---

## 5. Oracles and handoffs

| Item | 7D action |
|---|---|
| `search-placeholder` (DEBUG; value = handed-over query) | **Removed in Task 12.** The Search tab becomes `TVSearchView`.<br>`testNoStreamsOffersSearchChannels` is rewritten: after Select on "Search Channels", within 5 s `app.searchFields.firstMatch` exists and its `value` equals `TVUI.noMatchSearchQuery` ("Jazz Clippers"), and a team-result element whose label begins with "Utah Jazz" or "LA Clippers" exists (demo `.search` content).<br>`TVPendingTabView` loses its `oracleID`/`oracleValue` parameters in the same commit (no call site uses them). Same function, so the count is unchanged.<br>**Branch:** if the search field's `value` is not exposed on tvOS 27.2, assert the team result only, record it, and carry the field-value proof to the gated joined flow (which types into the field) |
| `TVPendingTabView` | Sources tab replaced in Task 11, Search in Task 12, Settings in Task 13. Settings' About/Diagnostics/disclosure/license destinations use it until Task 14, which **deletes the file**. `grep -rn TVPendingTabView SpotterTV SpotterTVTests SpotterTVUITests` prints nothing |
| `TVShellUITests.testTabBarListsFiveTabs` / `testRemoteMovesFocusAcrossTabs` | unchanged. Each task reruns them: replacing a tab with real content must not steal focus from the tab bar (7C D1) |
| New identifiers (non-visible) | `source-row.<index>` (stored order); `source-editor-add`, `source-editor-cancel`; `search-channel.<index>`, `search-team-star.<index>`; `favorite-row.<index>`, `league-row.<index>`, `hidden-row.<index>`; `license-last-paragraph` *(parent)* |
| AT settings | **Handed to 7E Task 15 by name:** VoiceOver, Reduce Motion, Differentiate Without Color and Full Keyboard Access on the Sources editor, Search field, Settings Move/Unhide rows and license reading. 7D supplies label sweeps (D10) only |
| Typing evidence (Branch B only) | Owner step in Task 17: "add your own M3U on the TV keyboard; type a channel name in Search; play it". The agent split evidence is recorded in the loopback record |

---

## Task 0: Baseline (no commit)

- [ ] `git merge-base --is-ancestor 3a61c58 HEAD` succeeds and `git status` is clean (apart from the committed plan).
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` gives unit **42 / 55**, UI **32**, the `tv-spike: NOT RUN` line, and exit 0.
- [ ] `scripts/test.sh` gives package **657** and hosted **468**. Record the actual values as `BASE_PKG` and `BASE_HOSTED`. An exit of 149 with `TEST SUCCEEDED` is the documented owner-sim state: record it as such, not as green.
- [ ] `rules-check` gives 17 PASS + 1 INFO, and `release-check` gives 15 PASS.
- [ ] §4.2 gives 98, and §4.3 gives 175.
- [ ] Any other failure: **stop and report**.

---

## Task 11: Sources (add, edit, validate, refresh, enable, delete; no move UI)

**Files**
- Create `SpotterTV/App/TVEmptyLibraryArgument.swift` and `TVOfflineScheduleArgument.swift`. Both DEBUG-only bodies; Release `isEnabled == false`. Each has `static func isEnabled(in: [String]) -> Bool` and `static var isEnabled: Bool`.
- Create `SpotterTV/Features/Sources/TVSourcesView.swift`, `TVSourceRow.swift`, `TVSourceEditorView.swift`.
- Modify:
  - `SpotterTV/App/TVRootView.swift` (Sources tab);
  - `SpotterTV/App/SpotterTVApp.swift`: the demo branch uses `PreviewData.sourcesStore()` (empty) when `TVEmptyLibraryArgument.isEnabled`; the production branch uses `PreviewData.scheduleStore()` under `#if DEBUG` when `TVOfflineScheduleArgument.isEnabled`. Every `tv-app-wiring` token is kept.
- Share (`…0104`): the 9 files in §4.2 (→ 107).
- Create:
  - `SpotterTVTests/TVSimulatedFileLossTests.swift`, `TVStubSourceLoading.swift` (D7), `TVLaunchArgumentTests.swift`;
  - `SpotterTVUITests/TVSourcesUITests.swift`, `TVLoopbackUITests.swift` (D1).
- Modify:
  - `SpotterTVUITests/TVUI.swift`: `launchProduction(_:)`; `assertEveryControlIsLabeled(_:)` (D10); `addLoopbackPlaylist(_ app:, url:) -> Bool` (Branch A types, Branch B selects the prefilled Add);
  - `scripts/test-tv.sh` (required identities, the loopback class skip and its NOT RUN line);
  - `scripts/release-check.sh` (`DEMO_PATTERN` += `SpotterEmptyLibrary|SpotterOfflineSchedule`, plus `SpotterLoopbackPrefill` only in Branch B);
  - `AGENTS.md`.
- Create `docs/superpowers/verification/2026-11-25-phase-7d-loopback.md` (both gated runs, fixture recipe, measurements, PIDs). Images go in `docs/screenshots/phase-7/7d/sources/`.

**Interfaces**
- *Consumes (parent):* `SourcesStore` (`sources`, `statuses`, `refreshing`, `refreshProgress`, `previousChannelCount(for:)`, `libraryProblem`, `hasSources`, `hasLoaded`, `refresh(_:force:)`, `refreshIfNeeded()`, `setEnabled(_:id:)`, `delete(_:)`, `add(_:)`, `waitForRefresh(_:)`, `matchContent()`), `SourceEditorModel(route:store:initialKind:)` and its members, `SourceEditorRoute`, `InitialSourceEditorArgument.route/kind`, the shared field views, `LoadProgressView`, `SourceStatusLine`, `SourcesEmptyState`, `XtreamSuggestion`, `TVChoiceButtons`, `SourceLibrary(secrets:sourcesFile:cacheRoot:)`, `InMemorySecretStore`.
- **Not consumed:** `SourcesStore.move`, `.onMove`, `EditButton`, `swipeActions` (finding 6).
- *Produces (parent, with D11):*
  - `TVSourcesView`: a `NavigationStack { List }` containing:
    - the first row `Button("Add Source", systemImage: "plus")`;
    - the `libraryProblem` section;
    - one `TVSourceRow` per source in **stored order**;
    - the phone footer verbatim.

    Each row has a `.contextMenu` with Refresh Now (enabled sources only), Turn Off/On, Edit and Delete. The view also carries the phone's delete `confirmationDialog` (same copy) and `.sheet(item: $editor)`. The editor starts at `InitialSourceEditorArgument.route`, as on the phone. With no sources it shows `SourcesEmptyState`.
  - `TVSourceRow`: `SourceRow`'s parameters and content as a default-style `Button(action: onEdit)` with `SourceRow`'s accessibility label/hint/actions. `.accessibilityIdentifier("source-row.<index>")`.
  - `TVSourceEditorView(route:store:)` (+ DEBUG `init(model:)`): a `Form` containing:
    - when adding, `TVChoiceButtons(title: "Type", …)` labelled "M3U Playlist" / "Xtream Codes";
    - the shared fields, `XtreamSuggestion` and the name field;
    - the phone footers and Advanced section;
    - `LoadProgressView` while submitting;
    - a **last** section with `Button(isEditing ? "Save" : "Add")` (disabled `!canSubmit || isSubmitting`; `source-editor-add`) and `Button("Cancel")` (`source-editor-cancel`; always enabled).

    Only the field sections are `.disabled(isSubmitting)`. It also applies `.interactiveDismissDisabled(isSubmitting)`, `.task { await model.load() }` and `.onDisappear { model.cancel() }`.

- [ ] **Step 0: Probes (no commit; record the outcomes in the loopback record).**
  - **V-KB (D3).** Write `testTypedPlaylistURLReachesTheField` first and run it after Step 3's editor exists.
    - **Branch A:** it passes. The gated cases type.
    - **Branch B:** `typeText` is unsupported or the value doesn't bind, both on the element and on `app` after focusing.
      - Delete the test (a skip would fail `test-tv.sh`), record it, and add the D3 owner step to Task 17 (§5).
      - Add DEBUG `SpotterTV/App/TVLoopbackPrefillArgument.swift` (`-SpotterLoopbackPrefill <url>`). The app holds no loopback literal: it honours the flag only alongside `-SpotterOfflineSchedule` and without `-SpotterDemoContent`. The runner-side exact-fixture check (§4.5) is the guard. The value goes through the **same `SourceEditorModel` validation** as typed input.
      - The prefill seeds the add editor's `m3uURL` draft and opens Search with "Loopback" once.
      - The remote still drives Add, the row selection and the player. UI count −1 in all totals below.
  - **V-FL (finding 1).** In a scratch hosted test (deleted afterwards), seed a store with a stubbed one-channel source and refresh it. Delete `channels.bin` only (the cache path from `SourceLibrary`'s `cacheRoot`), call `refreshIfNeeded()`, and record whether the stub was called again. Then decide the pinned name:
    - **reloaded:** `missingChannelCacheUnderFreshMetadataReloads`;
    - **not reloaded:** `missingChannelCacheUnderFreshMetadataWaitsForRefreshNow`, which asserts the stub was **not** called, `matchContent()` is empty, and the status still reads its old count. The gap is recorded as an owner decision (best-effort accepted "a manual Refresh Now may be needed"; any `SourcesStore` change is out of scope, finding 6).
- [ ] **Step 1: Write the failing tests.**
  - `TVSimulatedFileLossTests` (hosted, `@MainActor`, temp directory, `InMemorySecretStore`, `TVStubSourceLoading`, no network, labeled *simulated file loss* in a doc comment):
    1. the V-FL function, named per Step 0;
    2. `missingChannelCacheIsRestoredByRefreshNow`: after the cache deletion, `refresh(id, force: true)` gives one stub call more and `matchContent()` holds the channel again;
    3. `missingIndexWithSecretsPresentReadsEmptyAndReAddWorks`: seed an Xtream source (a fake password in the secret store), then delete `sources.json` only and build a new store on the same directory. `start()` gives `sources.isEmpty`, no `libraryProblem` crash path and `hasLoaded`. `add(draft)` succeeds and gives `sources.count == 1`. Record the orphaned secret count (observed value asserted, documented).

    (3 functions; the parent's two plus the Refresh Now recovery path.)
  - `TVLaunchArgumentTests` (D8): `emptyLibraryFlagIsPresenceOnly` and `offlineScheduleFlagIsPresenceOnly`.
  - `TVSourcesUITests` (demo mode unless stated):
    - `testEmptyLibraryOffersAddSource` *(parent)*: `["-SpotterEmptyLibrary", "-SpotterInitialTab", "sources"]`. "No sources yet" exists, an "Add Source" button takes focus with bounded Down presses, and Select opens the editor (`source-editor-cancel` exists). Label sweep.
    - `testTypedPlaylistURLReachesTheField` (D3, Branch A only).
    - `testEditorCancelReturnsFocusToTheSameRow`: several demo sources. Focus `source-row.1` and snapshot it, then Select. The editor opens, and a Down-bounded walk reaches `source-editor-cancel` (also proving the M3U fields are reachable and labelled; label sweep). Select Cancel: the editor is gone, and the focused snapshot's identifier is `source-row.1`. Then open Add and click "Xtream Codes": the Server, Username and Password fields exist; label sweep.
    - `testRowMenuOffersSourceActions`: long-press Select on `source-row.0` (enabled) shows menu items "Refresh Now", "Turn Off", "Edit", "Delete" (`TVUI.menuItem`). Menu dismisses it, and focus is back on `source-row.0`.
    - `testDeleteAsksFirstAndCancelKeepsTheSource`: menu → Delete → the dialog titled "Delete <name>?" appears. Its Cancel (focused first, 7C gotcha) keeps the same number of `source-row.*`.
  - `TVLoopbackUITests.testPlainHTTPPlaylistLoadsChannelsAndSurvivesRelaunch` (gated, D1, Review Focus 4):
    1. `launchProduction(["-SpotterOfflineSchedule", "-SpotterInitialTab", "sources"])`; precondition: "No sources yet".
    2. `addLoopbackPlaylist`: Add Source → "Playlist URL" → type (A) or prefilled (B) → Menu → focus `source-editor-add` → Select.
    3. Within 30 s, `source-row.0`'s label contains "M3U" and "1 channel" (the `SourceStatusLine` copy).
    4. Attach a screenshot.
    5. `app.terminate()`, then `launchProduction` with the same arguments and **no uninstall**. Within 10 s `source-row.0` exists with "1 channel": best-effort save/reopen through the production paths.
    6. Attach a screenshot.
- [ ] **Step 2: Run them to verify they fail.**
  - Unit: `-only-testing:SpotterTVTests/TVSimulatedFileLossTests -only-testing:SpotterTVTests/TVLaunchArgumentTests` → **compile failure** (`TVStubSourceLoading`/`TVEmptyLibraryArgument` not found).
  - UI: after adding `TVUI` helpers only, `-only-testing:SpotterTVUITests/TVSourcesUITests` → 5 executed, failed on `"No sources yet"` / `source-row.1` missing (placeholder tab). Record names and assertions.
- [ ] **Step 3: Implement** per Interfaces and the membership additions. Run §4.2 (107) and §4.3 (175).
- [ ] **Step 4: Run.**
  - Unit 5 passed (→ **47 / 60**).
  - `TVSourcesUITests` 5 passed (→ UI **37**; Branch B: 4 → **36**).
  - `TVShellUITests` green.
  - Gated: §4.5 → exactly 1 executed, 1 passed. If it fails, keep the result bundle, investigate with `systematic-debugging`, and never mark it NOT RUN to hide a failure. Fixture/harness faults are distinguished from product faults in the record.
  - `scripts/test-tv.sh` exit 0, printing both NOT RUN lines.
  - `release-check` 15 PASS (proves `DEMO_PATTERN` covers the new flags), `rules-check` 17 + 1.
- [ ] **Step 5: Captures** (`--tv`; `docs/screenshots/phase-7/7d/sources/`): `sources-several.png` (`-SpotterDemoContent -SpotterInitialTab sources`), `sources-empty.png` (`… -SpotterEmptyLibrary`), `editor-add.png` (`-SpotterOpenSourceEditor add`), `editor-xtream.png` (`… xtream`), plus the two exported loopback attachments (resized). Inspect each and write it up.
- [ ] **Step 6: Commit** (§7). AGENTS.md Decision-log line, with the actual values: "Phase 7 Task 11: TV Sources lists stored order with no move UI. The editor's Add/Cancel are last-section rows, and Cancel stays enabled while checking. A plain-HTTP M3U `<typed on the TV keyboard | prefilled (typeText unsupported → owner step)>` loads through production `SourcesStore` under `-SpotterOfflineSchedule` and is still listed after relaunch (gated `TVLoopbackUITests`, NOT RUN in `test-tv.sh`). Simulated file loss: cache-only `<reloads | waits for Refresh Now>`, index-only reads empty, re-add works, `<n>` orphaned secret(s)." Add a Gotchas line about the gated class and `-SpotterOfflineSchedule`.

---

## Task 12: Search

**Files**
- Create `SpotterTV/Features/Search/TVSearchView.swift`, `TVSearchResultsList.swift`, `TVSearchChannelRow.swift`, `TVSearchTeamRow.swift` (D4).
- Modify:
  - `SpotterTV/App/TVRootView.swift`: the Search tab is `TVSearchView(navigation:isSelected: selection == .search)`, with a DEBUG branch identical to `RootTabView.searchView` (`loadDemoContent` under `DemoContentArgument.isEnabled`; production otherwise, including `-SpotterOfflineSchedule`). The `search-placeholder` oracle is removed;
  - `SpotterTV/App/TVPendingTabView.swift` (drop the oracle parameters);
  - `SpotterTVUITests/TVGamePageUITests.swift` (§5);
  - `SpotterTVUITests/TVLoopbackUITests.swift` (+ joined flow);
  - `scripts/test-tv.sh`.
- Share (`…0104`): the 4 files in §4.2 (→ 111).
- Create `SpotterTVTests/TVSearchResultsListTests.swift` and `SpotterTVUITests/TVSearchUITests.swift`.

**Interfaces**
- *Consumes (parent):* `SearchStore` (`update(query:games:gamesRevision:contentRevision:enabledSourceIDs:loadContent:)`, `cancel()`, `results`, `isSearching`, `problem`), `SearchTrigger`/`shouldSearch`, `SearchPresentation.resolve(…)`, `SearchEngine.normalizedQuery(_:)`, `SearchResults`, `ChannelSearchResult`, `TeamSearchResult`, `SearchPlaybackEntry.request(for:)`, `SearchGameRow(game:)`, `SearchRoute`, `SearchNavigationState`, `Phase5PreviewData.content(for:)`, `InitialPhase5Argument.value`, `.liveScoreLease(hasLive:)`, `TVSourcesBanner(text:)`, `TVGameDetailView(gameID:)`, `PreferencesStore.toggleFavorite(_:)`.
- *Produces:*
  - `TVSearchView` *(parent)*: `SearchView`'s glue, copied in behavior: DEBUG `loadDemoContent`, trigger, `.task(id:)`, the restricted visible results, the notices and the empty descriptions (verbatim). It is a `NavigationStack(path:)` with `.searchable(text: $navigation.query, prompt: Text("Search teams, games, channels"))`. A `ProgressView("Searching…")` row replaces the toolbar spinner. `.navigationDestination(for: SearchRoute.self) { TVGameDetailView(gameID: $0.gameID) }`. The lease is held inside the stack, as on the phone.
  - `TVSearchResultsList` *(parent)*: `SearchResultsList`'s parameters, sections, footers and copy, with `TVSourcesBanner`, `TVSearchTeamRow`, `SearchGameRow` and `TVSearchChannelRow`. It has `@MainActor static func restricting(_:to:) -> SearchResults`, the same rule as the phone, duplicated because `SearchResultsList.swift` is iOS-only, and pinned below.
  - `TVSearchChannelRow(result:onPlay:)` *(parent)*: `SearchChannelRow`'s content, label and hint as a default-style list `Button`; `search-channel.<index>`.
  - `TVSearchTeamRow(result:index:)` (D4): `SearchTeamRow`'s content and accessibility label. A `NavigationLink(value: SearchRoute)` when there is a next game, plus a separate `.buttonStyle(.bordered)` star `Button` with the phone's "Favorite/Unfavorite <name>" label (`search-team-star.<index>`).

- [ ] **Step 1: Write the failing tests.**
  - `TVSearchResultsListTests.restrictingDropsDisabledSourcesNeverGrowsAndKeepsFlags` *(parent)*: 50 channels split across sources A/B, with all three `hasMore…` flags true:
    - `[A, B]` returns a value equal to the input;
    - `[A]` returns ≤ 50 channels, all from A, with teams, games and flags unchanged;
    - `[]` returns no channels.

    `@MainActor` struct (Gotcha: hosted main-actor statics).
  - `TVSearchUITests`:
    - `testPrefilledQueryShowsResults` *(parent)*: `["-SpotterPhase5Demo", "search", "-SpotterInitialTab", "search"]`. Within 5 s an element whose label contains "Cavaliers" exists. Label sweep.
    - `testChannelRowPlaysThatChannel` *(parent)*: same launch. Bounded focus to `search-channel.0`, snapshot its label, Select. Within 5 s `tv-player` exists. Menu: focus returns to an element whose label equals the snapshot. (Demo engine: a UI path, not validation proof, finding 4.)
    - `testTeamStarTogglesFavoriteWithoutOpeningTheGame` (D9): focus `search-team-star.0`, attach a focused capture, Select. Its label flips between "Favorite …" and "Unfavorite …", and no game page appears (`tv-game-watch`/Watch absent).
  - `TVLoopbackUITests.testLoopbackSourceToPlayerJoinsValidation` (gated; finding 4):
    1. On a fresh container, `launchProduction(["-SpotterOfflineSchedule", "-SpotterInitialTab", "sources"])`. Precondition: "No sources yet". Then `addLoopbackPlaylist`, and wait for "1 channel" on `source-row.0`.
    2. Move focus up to the tab bar, then Right to the Search tab. **Branch A:** select the search field and `typeText("Loopback")`, then Menu out of the keyboard; `searchFields.firstMatch.value == "Loopback"`. **Branch B:** the prefilled query; record it.
    3. Within 10 s exactly one `search-channel.*` exists, and its label begins with "Loopback Sports HD". Focus it, snapshot it, Select.
    4. Within 15 s `tv-player` exists. The play/pause control's value is "Playing". No `PlayerFailureView` text ("Couldn't play this stream" family; use `PlaybackProblem` copy) is present.
    5. Wait 6 s (past the 4 s controls fade, no remote input). Take two `XCUIScreen.main.screenshot()` attachments 1.5 s apart (`joined-1`, `joined-2`). Record the app PID (`app.processIdentifier`) at both; it must be the same.
    6. Menu. Within 5 s `tv-player` is gone, and the focused element's label equals the step-3 snapshot.

    Off-test measurement (record): the 7B single-surface pipeline on the two exported originals, with its controls first (identical frame → DIFF 0; black → 0; fixture pair > 1). Center crop 1600×900 of 3840×2160 (x=1120, y=630; the player's status overlay and controls lie outside it; verify on the capture). Luma plane, `blend=difference`, `signalstats`. **Pass = `YAVG > 24` in both crops and DIFF `YAVG > 1`, plus visible burn-in advance**, thresholds fixed before the run. A measurement failure is a **failed** joined flow, not an inconclusive one: this gate proves "real video through the normal app" (finding 4). It is non-gating only in the sense of `test-tv.sh` (gated class); the slice gate requires it (§6).
- [ ] **Step 2: Run them to verify they fail.**
  - Unit `-only-testing:SpotterTVTests/TVSearchResultsListTests` → **compile failure** (`TVSearchResultsList` not found).
  - UI `-only-testing:SpotterTVUITests/TVSearchUITests` → 3 executed, failed on "Cavaliers" / `search-channel.0` / `search-team-star.0` missing (placeholder).
  - The rewritten `testNoStreamsOffersSearchChannels` fails on `searchFields.firstMatch` (placeholder).
- [ ] **Step 3: Implement** per Interfaces. Run §4.2 (111) and §4.3.
- [ ] **Step 4: Run, and VERIFY.**
  - Unit 1 passed (→ **48 / 61**). `TVSearchUITests` 3 passed and the rewritten `testNoStreamsOffersSearchChannels` passes (→ UI **40**; B: **39**).
  - The joined flow: exactly 1 executed, 1 passed, measurement PASS, recorded with the PIDs.
  - **V-SE (`.searchable`):** if the field gives no usable input or the query doesn't bind on tvOS 27.2, replace it with `TextField("Search teams, games, channels", text: $navigation.query)` as the first row of the stack (*parent* branch). Record it and rerun all four UI tests plus the joined flow.
  - **V-ST:** the focused star attachment must show a visible focus change compared with the unfocused crop. If not, stop and report: `.bordered` is the TV convention, so this is not a silent restyle.
  - Boundary: `grep -rn search-placeholder SpotterTV SpotterTVUITests` is empty.
- [ ] **Step 5: Captures** (`--tv`; `docs/screenshots/phase-7/7d/search/`): `search-results.png` (`search`), `search-empty.png` (`search-empty`), `search-prefill.png` (`prefill`), plus `joined-1`/`joined-2` (resized) and the focused-star attachment. Inspect each and write it up.
- [ ] **Step 6: Commit** (§7). AGENTS.md Decision-log line, with the actual values: "Phase 7 Task 12: TV Search `<uses .searchable | falls back to a TextField row>`. `TVSearchResultsList.restricting` duplicates the phone rule (pinned), and `TVSearchTeamRow`'s star is a separate bordered stop. The gated joined flow (loopback M3U → `<typed | prefilled>` Search → 'Loopback Sports HD' → validated real player) passed the luma gate (`<numbers>`); Menu returns to the row. `search-placeholder` removed."

---

## Task 13: Settings (Move Up/Down, hidden leagues, appearance, hour steppers; no source reorder)

**Files**
- Create `SpotterTV/Features/Settings/TVSettingsView.swift`, `TVFavoritesSettingsView.swift`, `TVLeagueOrderSettingsView.swift`, `TVHiddenLeaguesSettingsView.swift`, `TVRefreshIntervalsSection.swift`, `TVHourStepper.swift`, and `SpotterTV/Features/Shared/TVReorderStep.swift`, `TVReorderButtons.swift`.
- Modify `SpotterTV/App/TVRootView.swift`: the Settings tab is `TVSettingsView(initialPath: Phase5PreviewData.settingsPath(for: InitialPhase5Argument.value))` under DEBUG, else `TVSettingsView()`. Also modify `scripts/test-tv.sh`.
- Share (`…0104`): `Features/Settings/SettingsEditActions.swift`, `AppearanceSettingsSection.swift` (→ 113).
- Create `SpotterTVTests/TVHourStepperTests.swift`, `TVReorderPersistenceTests.swift`, `TVReorderStepTests.swift` and `SpotterTVUITests/TVSettingsUITests.swift` (D5).

**Interfaces** *(parent, unchanged except as noted)*
- *Consumes:* `SettingsRoute`, `SettingsEditActions.moveFavorites/removeFavorites/moveLeagues/unhideLeague`, `SettingsCatalog.orderedLeagues(games:preferences:)` (and its hidden-league projection), `PreferencesStore` (`setChannelRefreshHours`, `setGuideRefreshHours`, `saveProblem`, `preferences`, `waitForSaves()`), `SourceRefreshIntervals.channelsHoursRange/guideHoursRange`, `AppearanceSettingsSection()`, `JSONFileStore<Preferences>(fileURL:)`, `PreferencesStore(store:)`.
- *Produces:*
  - `enum TVHourStepper { static func stepped(_:by:in:) -> Int }` (clamped).
  - `enum TVReorderStep { enum Direction { up, down }; struct Move { source: IndexSet; destination: Int }; static func move(_:_:count:) -> Move? }`. `up` gives `Move([i], i - 1)` for `0 < i < count`; `down` gives `Move([i], i + 2)` for `0 <= i < count - 1`; otherwise nil.
  - `TVReorderButtons(index:count:name:onMove:onRemove:)`: Move Up/Down disabled at the edges, an optional Remove, and the new labels "Move \(name) up", "Move \(name) down", "Remove \(name)".
  - `TVRefreshIntervalsSection`: two `LabeledContent` rows with the phone's titles, hours text, header and footer. Each row has "−"/"+" buttons disabled at the bounds, with the new labels "Decrease/Increase channel refresh interval" and "Decrease/Increase guide refresh interval".
  - `TVFavoritesSettingsView` (`favorite-row.<i>`), `TVLeagueOrderSettingsView` (`league-row.<i>`, no Remove; the phone's footer and empty copy), and `TVHiddenLeaguesSettingsView` (`hidden-row.<i>`; the phone's rows, labels and empty state; Unhide is `.buttonStyle(.bordered)` with "Unhide \(name)").
  - `TVSettingsView`: `SettingsView`'s one typed stack and sections, with `TVRefreshIntervalsSection` in place of the phone section. Destinations favorites/hidden/order go to the TV screens; about/diagnostics/disclosure/license go to `TVPendingTabView(title:)` until Task 14. DEBUG `init(initialPath:)`.
  - **No source reorder anywhere** (boundary grep §4.4).

- [ ] **Step 1: Write the failing tests.**
  - *(parent)* `TVHourStepperTests.staysInsideEachRange`; `TVReorderPersistenceTests`: `favoritesMoveDownThenUpRoundTrips`, `removeFavoriteKeepsTheOthersInOrder`, `edgeMoveNeverFreezesTheAutomaticLeagueOrder`, `leagueMoveKeepsAbsentSavedIDs`, `stepperRoutesThroughTheSetterAndKeepsTheSibling`; `TVReorderStepTests`: `edgesAndOutOfRangeAreNil`, `movesMatchSwiftUIMoveSemantics`. 8 functions, with the parent's exact assertions.
  - `TVSettingsUITests` (D5/D9):
    - `testFavoritesMoveDownReordersAndRemoveDrops`: `["-SpotterPhase5Demo", "favorites", "-SpotterInitialTab", "settings"]`.
      1. Snapshot the labels of `favorite-row.0` and `favorite-row.1`.
      2. Focus "Move <row0 name> down" and attach `favorites-move-down-focused` (the finding-7 producer). Select.
      3. Within 3 s, `favorite-row.0` begins with the old row-1 name and `favorite-row.1` with the old row-0 name.
      4. Select "Remove <name>" on row 0. The row count drops by 1.
      5. Label sweep.
    - `testHiddenLeagueUnhideRemovesTheRow`: `hidden`. Two `hidden-row.*`. Focus "Unhide <first>", attach `hidden-unhide-focused`, Select. One row remains.
    - `testHourStepperChangesOnClickOnly`: `settings`. Focus "Increase channel refresh interval": the channel row's value is unchanged while focused (24 h). Select: it reads 25 h. Copy via `Duration.formatted(.units(allowed: [.hours], width: .wide))`; assert the visible string, e.g. "25 hours".
    - `testAppearancePickerSelectsOnClick`: `settings`. Open the Appearance picker, select "Dark". The Settings root shows "Dark" as its value (V-AP).
- [ ] **Step 2: Run them to verify they fail.**
  - Unit `-only-testing:SpotterTVTests/TVHourStepperTests -only-testing:SpotterTVTests/TVReorderPersistenceTests -only-testing:SpotterTVTests/TVReorderStepTests` → **compile failure**.
  - UI `TVSettingsUITests` → 4 executed, failed on the `favorite-row.0` / `hidden-row.0` / stepper / picker lookups (placeholder).
- [ ] **Step 3: Implement.** Run §4.2 (113) and §4.3.
- [ ] **Step 4: Run, and VERIFY.**
  - Unit 8 passed (→ **56 / 69**). UI 4 passed (→ **44**; B: **43**). `scripts/test-tv.sh` exit 0.
  - **V-AP:** if the shared Picker shows no usable chooser on tvOS 27.2, or selection doesn't persist, replace it with `SpotterTV/Features/Settings/TVAppearanceSection.swift` (`TVChoiceButtons(title: "Appearance", …)`, the same option titles) and unshare (§4.2 branch). Record it.
  - **V-MV:** the `favorites-move-down-focused` and `hidden-unhide-focused` attachments show a visible focus change. If not, stop and report.
- [ ] **Step 5: Captures** (`--tv`; `docs/screenshots/phase-7/7d/settings/`), all with `-SpotterDemoContent -SpotterInitialTab settings -SpotterPhase5Demo <x>`: `settings.png`, `favorites.png`, `hidden.png`, `order.png`, `appearance-dark.png`, plus the two focused attachments (resized). Inspect each and write it up.
- [ ] **Step 6: Commit** (§7). AGENTS.md: a Decision-log line covering Move/Remove labels, stepper labels, V-AP outcome, and "no source reorder on TV".

---

## Task 14: About, licenses and Diagnostics; remove the placeholder

**Files** *(parent)*
- Create `SpotterTV/Features/About/TVAboutView.swift`, `TVOpenSourceDisclosureView.swift`, `TVDisclosureRouteView.swift`, `TVLicenseTextView.swift`, `TVLicenseParagraphs.swift`, and `SpotterTV/Features/Diagnostics/TVScheduleDiagnosticsView.swift`.
- Modify `SpotterTV/Features/Settings/TVSettingsView.swift` (real destinations), `SpotterTVUITests/TVSettingsUITests.swift` (+3) and `scripts/test-tv.sh`.
- **Delete** `SpotterTV/App/TVPendingTabView.swift`.
- Share (`…0104`): the 4 files in §4.2 (→ 117).
- Create `SpotterTVTests/TVLicenseParagraphsTests.swift`.

**Interfaces** *(parent)*
- *Consumes:* `AboutCatalog` (`spotterLicenseNotice`, `espnNotice`, `contentNotice`, `disclosures`, `skills`, `sourceURL`), `AboutLookup.disclosure(id:)`, `sourceRepositoryIsPublished`, `missingDisclosureText`, `licenseFailureText`, `AppBuildInfo.versionText(info:)`, `EngineInfo.aetherEngineVersion`, `LicenseBundle.text(for:)`, `LicenseResource`, `OpenSourceDisclosure`, `ScheduleStore` (`lastFetchReport`, `diagnosticLogEntries`, `verboseRequestLogging`, `setVerboseRequestLogging(_:)`), `ScheduleDiagnosticsPresentation`, `ScheduleDiagnosticRow`.
- *Produces:*
  - `TVLicenseParagraphs.split(_:)`: each chunk ends after a maximal run of ≥ 2 `\n`, and an empty trailing remainder is dropped, so `split(t).joined() == t`.
  - `TVLicenseTextView(resource:)`: the phone's loading and failure states. Loaded text is a `ScrollView { LazyVStack(alignment: .leading) }` of `.focusable()` `Text(verbatim:)` chunks in `.footnote.monospaced()`. The last chunk is `license-last-paragraph`.
  - `TVAboutView`: `AboutView`'s sections and copy, with every row `.focusable()` (or a `NavigationLink`). URLs appear as `Text(verbatim: url.absoluteString)`, never `Link` (tvOS has no browser), including the published source URL row.
  - `TVOpenSourceDisclosureView(disclosure:)` and `TVDisclosureRouteView(id:)` follow the same URL rule.
  - `TVScheduleDiagnosticsView`: the phone's sections, rows and copy, with focusable rows, no text selection, and the verbose `Toggle` (accessibility value "On"/"Off").

- [ ] **Step 1: Write the failing tests.**
  - `TVLicenseParagraphsTests.splitRoundTripsEveryBundledLicense(_:)` *(parent)*, `arguments: LicenseResource.allCases` (9): the join is byte-identical, `count > 1`, no chunk is empty, and every chunk but the last ends with `"\n\n"`.
  - `TVSettingsUITests`:
    - `testLicenseScrollsToTheEndWithTheRemote` *(parent)*: `license`. Press `.down` up to 200 times until `license-last-paragraph` `hasFocus` (stronger than `isHittable`). Attach `license-end-focused`.
    - `testAboutListsTheEngineVersion` *(parent)*: `about`. A static text containing "7.70.0" exists, no `app.links` element exists (the URL-as-text rule), and the label sweep passes.
    - `testDiagnosticsToggleFlipsOnClick` (D9): `settings`. Bounded focus to the "Diagnostics" row, Select. The toggle exists with value "Off". Select it: "On". Attach `diagnostics` (demo mode fills the log with "Network failure" rows, as on the phone; Gotcha). Label sweep.
- [ ] **Step 2: Run them to verify they fail.**
  - Unit `TVLicenseParagraphsTests` → **compile failure**.
  - UI `TVSettingsUITests` → 7 executed: the 4 Task 13 tests pass, and the 3 new ones fail on the placeholder destinations ("Coming in this phase."). Record which.
- [ ] **Step 3: Implement**, and delete the placeholder. Run §4.2 (117; `TVPendingTabView.swift` is absent from the file list) and §4.3.
- [ ] **Step 4: Run.**
  - Unit 1 function / 9 executions (→ **57 / 78**). UI +3 (→ **47**; B: **46**).
  - `grep -rn TVPendingTabView SpotterTV SpotterTVTests SpotterTVUITests` prints nothing.
- [ ] **Step 5: Captures** (`--tv`; `docs/screenshots/phase-7/7d/about/`): `about.png`, `license.png` (`license`), plus `license-end-focused` and `diagnostics` (resized attachments). Inspect each and write it up.
- [ ] **Step 6: Slice gate** (§6), then **commit** (§7). AGENTS.md Decision-log line *(parent)*, plus: "every TV tab is ported; the remaining AT exercise is 7E Task 15".

---

## 6. Slice gate (end of Task 14, before the last commit is final)

- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → exit 0, with the following required identities present and passing:
  - unit **57 / 78**;
  - UI **47** (B: 46);
  - `tv-spike: NOT RUN` and `tv-loopback: NOT RUN` printed.
- [ ] Both gated loopback cases have been run on the **final** Task 14 build, each through §4.5 on a fresh container: 1/1 passed each, and the joined luma gate PASS. Results go in `2026-11-25-phase-7d-loopback.md` with PIDs, fixture checks and controls. Both are run on the final build because later tasks touch `TVRootView`.
- [ ] `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` → package `BASE_PKG`, hosted `BASE_HOSTED`, unchanged (exit 149 documented if the owner sim is Shutdown).
- [ ] `scripts/rules-check.sh` → 17 PASS + 1 INFO. `scripts/release-check.sh "$(mktemp -d)"` → 15 PASS (`tv-demo-strings` and `demo-strings-list` cover the new flags).
- [ ] §4.2 (117 or the branch value), §4.3 (175), §4.4 boundary, and the zero-match filter fails closed.
- [ ] Parent plan checkboxes for Tasks 11–14 are ticked in the task commits. The AGENTS.md Status row says "7D landed" only **after** the implementation review and integration (orchestrator).

---

## 7. Commits

1. `docs(phase7): slice 7D execution plan` (this file, after review amendments are folded into §0)
2. `feat(tv): Sources with TV keyboard entry, stored-order rows, simulated file-loss tests and a gated plain-HTTP loopback` (Task 11; AGENTS.md; loopback record; captures)
3. `feat(tv): Search tab with the shared store, TV result rows and a gated Sources→Search→validated player flow` (Task 12)
4. `feat(tv): Settings with Move Up/Down favorites and league order, bordered Unhide and hour steppers` (Task 13)
5. `feat(tv): About, remote-scrollable licenses and Diagnostics; every tab ported` (Task 14; deletes `TVPendingTabView`)

Stage explicit paths. Check `git status --porcelain` before (allowlist) and after (empty) each commit.

---

## 8. Open questions for the plan reviewer

- **Q1 (D1).** Is one gated class `TVLoopbackUITests`, skipped by class in `test-tv.sh` with a `tv-loopback: NOT RUN` line and required on the final build at the slice gate, an acceptable reading of "gated, skip-not-green" (7B/7C precedent with `TVSpikeUITests`)?
- **Q2 (§4.5).** Parent global: "loopback URLs … never appear as code literals". 7B's accepted spike keeps the exact fixture literal in `TVSpikeUITests` and the DEBUG parser. 7D keeps it **only** in the runner-side check of `TVLoopbackUITests`, never in app code. Accept, or require that the runner validate against a value derived from the environment alone (which drops the exact-match guard)?
- **Q3 (D2).** Is the DEBUG `-SpotterOfflineSchedule` mode (production everything except the schedule store) the right isolation for finding 4? The alternative is a raw launch that contacts ESPN from UI tests.
- **Q4 (D3 Branch B).** If `typeText` fails on the tvOS keyboard, is a DEBUG prefill flag feeding the same `SourceEditorModel` validation, together with an explicit owner typing step, an acceptable split of input versus pipeline evidence? Or must Branch B stop the slice?
- **Q5 (D6/V-FL).** If a missing channel cache under fresh index metadata is **not** reloaded by `refreshIfNeeded`, the test pins that and Refresh Now recovery, and the gap goes to the owner. Confirm that no `SourcesStore` change is in scope for 7D.
- **Q6 (D4).** Accept `TVSearchTeamRow` as a counterpart up front, rather than the parent's share-then-VERIFY, on the `HiddenLeaguesSettingsView` precedent?
- **Q7 (D10).** Is the label sweep (buttons, text/secure/search fields, switches, cells, links; one test per screen), with AT settings handed to 7E Task 15 by name, sufficient for finding 7 in this slice?
- **Q8 (joined gate).** The joined flow's luma gate is treated as **FAIL**, not inconclusive, when it doesn't pass, because it is the only real-video-through-the-normal-app proof (finding 4). The 7C four-up was inconclusive-allowed. Confirm.
