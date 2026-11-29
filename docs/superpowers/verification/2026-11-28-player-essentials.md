# Player essentials (Scope A, iOS single player) — verification record

Branch `player-improvements`; Task 6 BASE `24fe946`. Status: implemented, owner checks and reviewer pass pending. Nothing here is merged.

## Automated

| Gate | Result |
|---|---|
| `swift test --package-path SpotterKit` | 800 tests in 10 runs, all passed (Task 6 added `PlaybackControllerGravityTests`: 6 tests, plan said 5; the extra pins "Fit never calls a `.standard` engine") |
| Task 6 hosted suites (`StreamInfoRowsTests` 13, `PlayerControlLabelsTests` 2, `InitialPlaybackArgumentTests` 5, `PlayerPrivacySurfaceTests` 1) | 21 executed, passed. `PlayerTrackPickerRowsTests` +1 (`selectedTitleNamesThePickForTheButtonValue`) |
| `scripts/test.sh` | package + hosted passed: hosted 535 tests in 75 suites. Exit 149 only because the owner iPhone simulator is Shutdown and the in-place mirror cannot install (documented, unchanged) |
| `scripts/rules-check.sh` | 18 PASS + 1 INFO |
| `scripts/test-tv.sh`, `scripts/release-check.sh` | see "Gate addendum" below |

Captures (agent simulator only, Debug build, `docs/screenshots/player-essentials/`; every `.json` is the idb `describe-all`, grepped for `://`, `Bearer` and `@`: no match):
`single` (controls row: Close player, AirPlay, Picture in Picture, Stream information, Add to Multiview, Pause, Mute, Fill screen), `controls` (tracks: adds Subtitles, Audio tracks), `subtitles-picker` (Off / English / French), `subtitles-after` (Subtitles value "French"), `audio-picker` (English · 5.1 · eac3 / Stereo · ac3), `audio-after` (Audio tracks value "Stereo · ac3", Subtitles still "French"), `info-sheet` (Channel, Source, Quality, "Video, h264 · 1920 × 1080", "Format, SDR", "Audio, libavcodec AC3 → CoreAudio"), `airplay-local` (notice + "Show on TV" 44 pt tall), `fill-toggled` (button reads "Fit to screen", value "Fill"), and the accessibility-extra-extra-extra-large set `controls-ax`, `subtitles-picker-ax`, `info-sheet-ax`, `airplay-local-ax`. Each interactive step: describe, assert the expected controls (`expect.sh`) BEFORE auditing, tap by AX label, re-describe, verify. Every capture passes `ax-audit.py --bounds --strict` (exit 0). The agent simulator was restored (dark, content size large, portrait).

## Parked items, cleared or recorded

- **P4-1 AirPlay label:** without `accessibilityLabel = "AirPlay"` the system `AVRoutePickerView` exposes NO AX element (idb); with it a Button "AirPlay" appears. Override kept on that evidence. The plan's "system label" is not reachable.
- **P4-2 notice offset:** replaced by a structural position (the notice is in `PlayerControls`' VStack between the rows). Checked default and AX3: notice bottom 748, bottom row top 766 (default); no overlap at AX3. Landscape is an owner check (no `Simulator.app`).
- **P4-3 top-row width:** the title was 14 pt wide beside five controls at 402 pt. It now sits on its own line (`lineLimit(2)`), which deviates from the plan's `lineLimit(1)` + `layoutPriority(-1)` beside the buttons. Checked at default and AX3.
- **P4-4 Show on TV target:** was 28 pt tall; now `frame(minHeight: 44)` + `contentShape` (44 pt default, 82 pt AX3). The bounds audit does not check size, so the size was read from the frames.
- **P4-5 (optional, not done):** the system route picker still does not restart the chrome's quiet window (a system view with no action closure). Recorded, not changed.
- **P4-6:** (a) the plan's red step for Task 4 was skipped, and in Task 6 the hosted red step was not observed (implementation was written before the first hosted run; only the package gravity tests were seen failing, by compile error). (b) OD3 recording limitation below. (c) The notice copy needs owner review.
- **T5 parks:** audio codec is shown lowercase as sanitized ("eac3"), owner copy decision. The image-cue canvas fallback (no canvas size crosses the seam; a position inside the unit square is a fraction, anything else is bottom-centred) is a limitation. The picker/overlay/buttons render and AX evidence is the capture set above. `.standard` selection is unreachable (tiles/tvOS have no picker). Resolved-pick flags reset in the engine-install path (`installEngine`), NOT in `resetMediaState`.
- **T2:** `TVRowEndFixtureTests/firstLeagueRowOrderIsStable()` fails on this branch AND on BASE (demo feed order drifts with the wall clock): parked, not fixed, excluded from gates.

## Owner column (not verifiable here)

Real PiP background playback on a device; lock-screen card and its buttons; PiP-window play/pause on both routes (native and software); AirPlay to a real Apple TV plus the "Show on TV" rejoin; captions off-device on a real stream (expected per OD1-A: none for live); rotation/landscape of the controls and notice (no `Simulator.app`); a real receiver; the App Review audio-mode justification for `UIBackgroundModes = audio`. T3 device parks: real AVKit native and software start/stop, possibility flipping without a status change, automatic inline start on background, PiP-window transport, lock-screen commands, and the cover-vs-PiP UX.

Owner-review list: OD1-A wording and behaviour; OD2 (recovery resets Fill to Fit, spec as written); OD3 (recording reads as mirroring); notice copy ("Sound is playing on your TV. The picture stays on this device.", "Show on TV"); the picker footers; the fail-closed fallbacks that exist in code: "Live stream" (Now Playing title when the channel name is unsafe and there is no safe game name; also the info sheet's Channel row), "Source" (info sheet Source row), and a nil Now Playing subtitle when the channel name is unsafe; lowercase codec text; title moved to its own line; the AirPlay label override.

## Gap / limitation

- **OD1 = A:** captions reach AVKit only when a native rendition exists and its default language matches the pick; live sources normally have none, so off-device captions are normally unavailable and the viewer is told.
- **OD2 = spec as written:** every full load, recovery included, resets to Fit (unit-tested: `recoveryFreshLoadResetsToFit`); a retained retry keeps Fill (`retainedRetryKeepsFill`).
- **OD3:** a screen recording reads as mirroring, so the stays-local notice is hidden during a recording. NOT counted as a passing check.
- No iOS XCUITest target exists; the "UI tests" are the idb evidence flows above (both pickers, info sheet, AX-size controls), not repeatable automated tests.
- No rotation capture and no real receiver.

## Gate addendum

- `scripts/test-tv.sh`: exit 65. tv-unit 61 functions / 82 executions, 81 passed, 1 failed, 0 skipped. The single failure is the parked, pre-existing `TVRowEndFixtureTests/firstLeagueRowOrderIsStable()` (also fails on BASE). The script stops at the unit failure, so tv-ui was NOT run in this pass; the TV UI count is not claimed. Every other TV unit test passes, including the shared-file compile of the new `tracks`/`airplay-local` scenarios.
- `scripts/release-check.sh`: exit 0, 15 PASS (9 iOS + 6 tv), so the new scenario strings are absent from Release.

## Fix round (review VERDICT CHANGES)

- **P1-2:** the phantom "Token Sports" owner-review entry was replaced with the real fallbacks above ("Live stream", "Source", nil Now Playing subtitle).
- **P2-1:** the accessibility2 Dynamic Type cap moved from the whole controls stack onto the two icon-button rows only (`PlayerControls`), as the plan says. The title and the AirPlay notice scale uncapped. The `-ax` captures below are at `accessibility-extra-extra-extra-large` (AX5, the largest size); `controls-ax` and `airplay-local-ax` were re-captured and re-audited after the change.
- **P2-2 (follow-up, owner decision, no code change):** the player's top-row title shows the raw `channel.name` while the info sheet's Channel row filters it through `PlaybackDisplayText.safe`. A credential-bearing playlist name is therefore blanked in the sheet but visible in the title. This predates Task 6 and is outside its surface list. Proposed: pass the title through the same `safe` filter (fallback "Live stream"). Not changed here because it alters existing visible behaviour.
- **P2-1 result:** after the cap moved, `controls-ax` (title now 346 × 63, wraps) and `airplay-local-ax` pass `ax-audit.py --bounds --strict`. At AX5 the uncapped notice is 469 pt tall (y 279–748) with "Show on TV" 185 pt tall; it stops 18 pt above the bottom row (y 766) and below the title (ends y 207), so there is no overlap with either row. It does sit over the demo's "No video is playing" placeholder, which is demo-only content. Landscape at AX5 stays an owner check.
- **P1-1 (TV UI leg): was NOT RUN; CLOSED, see the last section (78/78).** The plan's Step 5.4 (tv-ui executed/passed, expected 78) has no result. First attempt (the UI leg alone, `-skip-testing` of the spike/loopback/assistive gated classes, unit leg removed in a scratch copy of `test-tv.sh`, not committed) ended with 0 UI tests executed: "Failed to initialize for UI testing: Timed out while loading Accessibility" (runner infrastructure; I was also driving the iOS agent simulator at the time, so this was probably my interference). A rerun on a freshly shut-down TV simulator was stopped by the user before it produced results and was not restarted. The 78 baseline is therefore neither confirmed nor refuted. Only the TV unit leg ran (81 passed, 1 parked failure). To close it: `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` with the parked `TVRowEndFixtureTests` skipped, or the UI leg alone, with nothing else using simulators.
- Re-run after the fix round: `rules-check.sh` 18 PASS (+1 INFO unchanged); `scripts/test.sh` hosted 535 tests in 75 suites passed (exit 149 only from the shut-down owner iPhone mirror); package unchanged at 800 (no SpotterKit change). `release-check.sh` not re-run (no change to anything it inspects beyond a view modifier).

## P1-1 closed: TV UI leg (exclusive run)

Run on HEAD `862e68d` with only the agent Apple TV `8D12AB7B-BBAA-418F-BE22-3F2A0879688C` booted (iOS agent and owner simulators shut down, no idb). Command: a scratch copy of `scripts/test-tv.sh` with only the unit-leg line removed (not committed), run as `SPOTTER_DERIVED_DATA=$(mktemp -d) <scratch copy>`, i.e. `run_scheme SpotterTVUI SpotterTVUITests tv-ui …` with `-skip-testing` of the gated TVSpikeUITests, TVLoopbackUITests and TVAssistiveSettingsUITests. Result: `tv-ui: passed=78 failed=0 skipped=0 (functions=78 executions=78)`, exit 0. This equals the `main` baseline of 78, so the TV UI count is unchanged. The earlier AX-timeout was the iOS-simulator interference. The TV unit leg is unchanged from the Gate addendum above (81 passed, 1 parked `TVRowEndFixtureTests` failure, not touched). Gated spike/loopback/assistive classes remain NOT RUN.
