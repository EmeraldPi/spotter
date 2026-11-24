# APPROVE WITH CHANGES

**Phase 7 tvOS — adversarial plan review.** Reviewer: `openai/gpt-6.2-astra` (owner-assigned). Baseline: `phase-7-tvos` at `3d2b0da`; [draft](2026-11-24-phase-7-tvos.md) SHA-256 `d2d4458708677cb12717c10890c20dc4ffdde2c06812eaca6fcb07c6603d8dea`. References below are to that draft and the [approved design](../specs/2026-11-23-spotter-tvos-design.md).

The separate target, shared stores and unchanged playback package are viable. I built the proposed membership sets independently. What blocks approval as written is that the plan can pass without establishing three things an Apple TV user depends on: keeping their setup, seeing real video through the normal app, and knowing which tile has focus. **Amend before presenting the plan; obtain the owner's storage and scope decisions at sign-off, before implementation.**

## Ranked findings

### 1. High — File persistence needs an owner decision, not a successful reboot

**Affects:** Open question 1; Task 1 steps 3–5; Task 11 step 4; Task 17 step 1 items 1–2; Task 18 step 3 (design §§3, 8).

`StorageLocation.swift:6–28` puts `sources.json`, `preferences.json` and `overrides.json` in Application Support; the schedule, channel and guide caches are separate. `SourceLibrary.load()` returns an empty library for a missing index (`SourceLibrary.swift:80–88`). That index contains the source UUIDs **and pending deletions**; Keychain credentials are looked up by those UUIDs (`SecretStore.swift:13–22`). Losing the index can leave credentials with no reachable source. Losing only caches is different: a fresh timestamp in the surviving index can suppress a reload despite missing channels (`SourcesStore.swift:380–393,406–414`; `SourceRefreshPolicy.swift:9–22`).

**Change:** Keeping the files is faithful to “same files, same rules”; treating force-quit/reboot as validation under storage pressure is not. Put two choices in the sign-off:

- **Accept best-effort TV storage:** sources may need re-entry, preferences and overrides may reset, and a manual Refresh Now may be needed after cache eviction. Verify an actual save/reopen through the production paths. A device refusing an *ordinary first save* is a broken Sources feature, not an accepted purge. In a disposable test directory, remove just the cache with fresh metadata, then just the index with fake secrets still present; verify the observed refresh/re-add paths. Label this simulated file loss, not a hardware pressure test.
- **Require durable configuration:** return §8 for an amendment before coding. Bound the non-secret data, define overflow/failure and pending-deletion behavior, and account for any new UserDefaults privacy-manifest reason. Passwords and credential-bearing URLs stay in Keychain, large caches stay encrypted and rebuildable, and there is no iCloud sync. `PreferencesStore` and `MatchStore` take concrete `JSONFileStore`s; switching these is not a three-line path change. No implicit `SpotterKit` exception.

Apple's [tvOS storage guidance](https://developer.apple.com/library/archive/documentation/General/Conceptual/AppleTV_PG/) distinguishes persistent defaults from purgeable data; [Foundation](https://developer.apple.com/documentation/foundation/userdefaults/sizelimitexceedednotification) documents a warning at 512 KB and termination at 1 MB for the *whole defaults database*. A reboot establishes neither durability nor a safe size budget. Hardware smoke stays non-gating; the choice of what the product promises does not.

### 2. High — The mandatory surface spike can be skipped, or stopped for a harness failure

**Affects:** Task 3 steps 4–6; Task 6 Interfaces and steps 4–7; Task 9 step 5; Task 16 steps 1–2 (design §§3, 10.1).

Task 3 turns **every** later UI-test step into an owner check if XCUITest cannot drive the simulator. That includes the only execution of Task 6's mandatory live-surface gate. Independently, `TVSurfaceSpikeView` uses `MultiviewGridLayout` at step 4; that file does not join the target until Task 9. The cumulative typecheck of existing shared files does not compile the proposed spike view.

**Change:** Make 7B's first spike strictly one real `PlaybackSurface(controller:)`; add four-tile rendering and the grid dependency in Task 9, or move that membership explicitly to Task 6. Provide a second runner for the **same** DEBUG loopback fixture: agent-only clean install/launch with `simctl`, two captures from the same running process. If the runner lacks an internal display, select the enumerated TV output. Require a visible, changing test pattern **inside the video region**, with the real load in playing state; whole-PNG `cmp` can pass on changing chrome. Check foreground/liveness while measuring, not by grepping `launchctl` after XCTest teardown. `audioSessionMessage == nil` means no reported activation error, not audible AAC or HDMI audio. Keep those claims separate. A steady stream also does not exercise live recovery; record whether that API actually ran, rather than counting the fake reconnecting capture.

Use only a credential-free loopback fixture in launch arguments. Retain one coordinator, make exit/disappearance/background stop or suspend its engines, and prevent a pending add from starting another engine after teardown. **No advancing video by either runner → BLOCKED/unverified; no Task 7.** Distinguish an inaccessible display or bad fixture from an engine defect. Do not publish the prewritten “spike passed” log or commit message in either case.

### 3. High — The remote can select the right audio while the focus highlight never appears

**Affects:** Task 9 Interfaces and steps 1, 3–4; Task 10 step 1; Task 15 step 3 (design §7).

Task 9 observes `focusedTileID` but never attaches `.focused($focusedTileID, equals: tile.id)` to the actual tile button. Its custom button style suppresses the system focus appearance. A native button can still receive Select and switch audio, so the proposed UI assertions on `"Audio selected"`/`"Muted"` can pass with **no visible highlight or teams/score overlay**. The hosted test calls `focusChanged` directly. The first remote arrow also assumes initial focus on tile 1 although the control bar precedes the tiles.

**Change:** Bind each actual button by stable tile ID, keep the surface non-interactive, and establish or explicitly navigate to the starting focus. From A, arrow to B: assert `B.hasFocus`, B's visible score/highlight, A still audible, and all visible engines retained. Then Select B: assert the same engine identities, old/new fake engine volumes 0/1, and the same primary. `FakeEngineHub.log` records loads/stops, not volume assignments (`FakePlaybackEngine.swift:14–35`). Test a row edge and focus restoration after removing the highlighted tile. A `.focusSection()` alone does none of this. Also retain the shared `AudioSessionNotice` for the Multiview screen, including the empty state (`MultiviewView.swift:54`); otherwise a failed activation may leave the viewer with no explanation.

### 4. High — No test joins the real TV source, validation driver and player

**Affects:** Task 1 step 3; Task 6 steps 4–6; Task 11 steps 1, 4; Task 12 steps 1, 4; Task 18 step 3 (design §§6–7).

The real-engine spike bypasses channel validation. The normal player, search and Multiview UI demos use fake engines and also bypass validation (`PreviewPlaybackRuntime.swift:15–35`). The one real Sources test stops at “1 channel”. Even `"Close player"` is not proof of a valid stream: `PlaybackCoordinator.play` publishes `singlePlayer` **before** validation/audio permits loading (`PlaybackCoordinator.swift:280–299`; `PlaybackDriver.swift:60–68`). Omitting a live driver could pass all three tests.

**Change:** Extend the single gated loopback Sources UI flow. Add the fixture playlist, reopen the source library on the **same installation**, enter/edit `Loopback Sports HD` in the actual Search field, select that exact result, and verify the real pattern in the normal player, then Menu back to the initiating result. Keep production source loading, `requiresValidation: true` and the real `PlaybackDriver`; isolate schedule traffic with an offline fixture. This also verifies `.searchable` accepts input: Task 12's prefilled-result tests would pass with the input field deleted. Keep hosted unit tests offline. Task 11's raw empty-state launch is a **UI** test, not a unit-network violation, but it needlessly starts ESPN on ordinary runs; use an empty demo for that test. When text injection is unavailable, split capture/input evidence explicitly; `127.0.0.1` on the owner's Apple TV is **not** the build Mac.

### 5. High — Menu and player fallback do not meet the claimed modal contract

**Affects:** Task 8 steps 1, 3–5; Task 10 steps 1–4; Task 15 step 3 (design §§7, 10.3).

`PlayerPresentation.binding` and `MultiviewPresentation.admission` capture the presented ID. `MultiviewPresentation.swap` does **not**: every nil setter calls unqualified `clearSwapRequest()` (`MultiviewPresentation.swift:25–30`). A late dismissal of A can clear newer picker B. The proposed root `ZStack` fallback is not the design's pushed full-screen fallback; a binding test doesn't exercise that layer, and `.focusScope`/default focus is not a modal barrier. Merely finding the Games tab and losing `"Close player"` can mistake a four-second controls fade for dismissal.

**Change:** Use the specified cover or pushed presentation. If a root overlay is necessary, get that deviation approved and explicitly exclude the underlying tabs from focus, accessibility and visible-screen polling demand. Test Menu from stream info → player, chooser → same playing controller, and player → focused opener; demonstrate that arrows cannot reach the underlying buttons and that Cancel is reachable. Scope TV swap dismissal to the presented tile, with a stale-A/new-B assertion, rather than changing the iOS binding incidentally. Reveal and reset chrome on actual control-focus movement and on returning from a sheet. Keep remote Play/Pause failures recorded and assigned for verification/owner disposition; deleting the test (step 4) cannot establish the requirement.

### 6. Medium — Scope decisions are being made in task defaults

**Affects:** Task 7 Interfaces/steps 1–4; Tasks 9–10 menu steps; Task 11 steps 1, 3, 6; Task 13 steps 1–4; Task 16 step 3.

- **Source priority:** iOS really does reorder (`SourcesView.swift:57–61`; `SourcesStore.move` at 343–358). But §§2, 6 enumerate add/edit/validate/refresh/enable/delete for Sources and specify Move Up/Down for **favorites and league order**. Remove the source Move buttons from the default plan; move the helper and tests to Task 13. If the owner explicitly adds source priority, verify order survives reload and affects stream ranking, not just array-offset arithmetic.
- **Menus:** There is **no** proposed “More” or “Tile Options” screen in this draft. `TVTileMenuItem` supplies the native tile context menu required by §7; keep it. For stream rows, §6 literally lists `pin/exclude/+` and a separate focusable `+`. `StreamRowMenuButtons.swift:12–28` supplies pin/unpin and Wrong Game only. Resolve that wording: if both placements are required, compose one TV menu and the adjacent button with the same **row's** add action. Test a non-best row. Do not invent a second menu.
- **Sharing:** `HiddenLeaguesSettingsView` is a whole destination (list, empty state, navigation title), not a focus-clean row. Make it a TV screen per §§2, 5; share `SettingsEditActions`/`SettingsCatalog`. Update the membership total accordingly.
- **Alleged iOS-visible `SourcesStore` fix:** the reviewed draft contains **no such edit**; Task 11 consumes existing methods and Task 16's file list excludes the store. Do not authorize a fix from an earlier description. In particular, changing refresh-on-missing-cache policy (finding 1) would change iOS behavior: raise it separately with an offline reproduction and owner decision. No package change is proposed or needed for the port as reviewed.

### 7. Medium — Accessibility and focus acceptance is currently a settings inventory

**Affects:** Task 3 steps 1, 4–6; Task 5 steps 1, 4; Task 12 step 4; Task 13 step 4; Task 14 steps 1, 4; Task 15 steps 1–4; Tasks 17–18 owner handoff (design §§9–10).

Finding an OS switch or grepping `accessibilityReduceMotion` does not exercise VoiceOver, Reduce Motion, Differentiate Without Color or keyboard traversal. `app.buttons` with nonempty labels misses inaccessible controls, fields, toggles and destination links. Task 13 calls for a “focused Move Down” attachment with no UI test to produce it; Task 14's two tests never open Diagnostics for its promised attachment.

**Change:** Keep a small **XCUITest-only-for-UI** exception. Directional focus, a held Select, Menu and Play/Pause are worth testing through `XCUIRemote` and cannot be proven by Swift Testing. Use bounded moves/waits and `.hasFocus`, stable identifiers and actual resulting state, not an assumed number of arrows or a tab's mere existence. Exercise carousel ends, pin/exclude, source edit/cancel, Move/Unhide, the Diagnostics toggle, and a focused license end. If `idb` returns a tree, actually run `ax-audit.py` on the saved tree. Exercise each supported AT setting on the agent TV and restore it; record unavailable settings or hardware-only feel as such. Keep observed system audit exceptions specific. Assign each unavailable interaction by name to the owner; the design distinguishes non-gating thermals from the owner's focus/VoiceOver acceptance. A skipped UI suite is not a green focus audit.

### 8. Medium — Four status labels overstate four-up proof; “fallback: N” is inaccurate

**Affects:** Review Focus 5; Task 4 step 1; Task 9 step 5; Task 17 step 1 item 4; Task 18 step 3.

**Change:** Require four simultaneously advancing, nonblack **tile regions** and one primary, not four `.playing` strings and a pair of uninspected images. Report exactly “four engine instances on one synthetic HLS feed on the simulator”; this does not prove four independent provider streams, a connection cap, hardware decode, heat, dropped frames or HDMI audio. An inconclusive four-up run stays inconclusive; only the *one*-surface gate is mandatory. Keep the owner's 2→4 real-stream hardware run non-gating and distinct from the iPhone result. `MultiviewSession.setVisibleLimit(_:)` **ignores** everything except `2` and `4` (`MultiviewSession.swift:128–133`): the one-constant fallback is **two**, not three or arbitrary `N`. Adjust four-specific chooser/demo/tests if that follow-up is ordered; do not fork `SpotterKit`.

### 9. Medium — Preserve the iOS regression and simulator boundary in the commands themselves

**Affects:** Task 1 steps 4, 6–7; Task 2 steps 1, 4; Task 3 steps 5–6; Task 4 step 4; Task 6 step 4; Task 16 steps 1–3.

**Change:** Use the exact canonical TV destination (or no override), rather than matching a substring in arbitrary destination text. Validate platform, app product and worker UDID before any uninstall/install. Put the first clean capture through `agent-capture.sh --tv` after that path exists; Task 1's direct install/screenshot violates the sole clean-capture recipe. `scripts/test.sh:28–49` builds/tests and mirrors **in place** to the owner's iPhone; it does not itself perform the clean capture reinstall claimed at line 56 of the plan. Leave its existing owner mirror alone; never mirror a TV build.

Check actual shared path **sets** against each target's SwiftFileList (not just a count and two samples), plus resource membership and Release exclusions. Require both full scripts at Tasks 4 and 6 when shared code/fixtures change; keep a phone build/membership check for project edits and both suites at the final gate. A filename allowlist or matching text tokens does not prove a branch is seam-sized or that a driver executes. Inspect those diffs; include untracked source files in the final boundary check. Do the Task 2 negative `rules-check` test on a disposable copy instead of `git checkout --` on a live file.

### 10. Low — Fix red/green bookkeeping and shorten the plan where it repeats decisions

**Affects:** Task 1 steps 2, 5; Task 3 steps 2, 4, 6; downstream totals in Tasks 4–5; Tasks 7–14 verification/commit steps; Task 18 step 1; Self-Review.

**Change:** “Scheme missing” is a scaffolding failure, not a failing behavior test. Once the scheme exists, show a discovered test fail for the intended reason (e.g., missing ATS entry or missing focus binding), then pass. Name the suite command, assertion and expected count where the draft only says “compile failure; placeholder tab”. Count test **functions** separately from argument **cases**: the five `TVBundleTests` functions plus two privacy tests are seven functions; expanding nine license arguments yields fifteen executions. A scratch Swift Testing run here reported “1 test” for nine passing cases. Never treat zero cases, opted-out UI, or an unavailable runner as PASS.

The 1,371-line plan for a 124-line spec is justified in part by the port's size. Retain the per-task interfaces, membership inventory and STOP conditions; cut repeated future-tense Decision-log/commit transcripts, redundant captures and brittle total forecasts. Give every required attachment a producer; stage `AGENTS.md` in tasks that promise a same-commit decision (e.g. 9, 11, 14). Correct Task 18's plan-reviewer ID to `openai/gpt-6.2-astra`; `openai/gpt-6-luna#max` remains the implementation branch reviewer.

## Verification basis

| Independently checked | Result and limit |
|---|---|
| Xcode 27.2 / Swift 6.4.2, disposable project copy, build-only `generic/platform=tvOS Simulator` | A separate TV target owning only its own synchronized group accepted the additive exception on the phone group. Task 1 **53** shared Swift files built in Debug; final **119** built in Debug **and** Release. Each app embedded nine `AetherLib*.framework`s and the privacy manifest. Debug had `header-nba.json`; Release did not. Bundle ID, `[3]`, min `26.0`, ATS, `Automatic`, engine manifest and nine license files matched. This establishes membership/compilation/packaging, not any new screen's behavior. |
| Four proposed conditional branches, applied **only to the disposable copy** | `build-for-testing` succeeded for both the agent TV and iPhone destinations, including the additive test-fixture membership, the two conditional `@testable import`s, TV viewport and audio policy. Pinned AetherEngine `docs/api.md:646,1944–1950,1967` supports the route policy and host activation. No package change or engine example was needed. These were compilation checks, not executed iOS/TV suites. |
| Remote/AX evidence on the nominated TV simulator | `XCUIRemote.Button`, held Select, `hasFocus`, `typeText` and `performAccessibilityAudit()` typechecked for `arm64-apple-tvos26.0-simulator`. On the booted agent TV, read-only `idb ui describe-all --udid … --json` exited **1**, “Simulator currently reports no active integrated display”; `simctl io … enumerate` listed a powered **3840×2160 TVOut**. There was no SpotterTV UI under test. Reprobe in-app in Task 3; this is no claim that XCUITest, HID focus or playback ran. |

**Coverage disposition:** Target/packaging (§§2–5) has a viable implementation. Tasks 5, 7 and 11–14 account for the tab content (§6); Tasks 4, 6, 8–10 account for playback (§7). Findings 1–9 close the remaining persistence, remote-path and evidence gaps (§§8–10). Deferring upload assets and Top Shelf is consistent with §11. No change to the approved architecture is required unless the owner chooses a stronger persistence contract.
