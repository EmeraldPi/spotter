# Phase 7 Task 6 — `AetherPlayerSurface` single-surface spike (agent Apple TV simulator)

Branch `phase-7b`, 2026-11-24. Agent TV `8D12AB7B-BBAA-418F-BE22-3F2A0879688C` (tvOS 27.2). Plan: `2026-11-24-phase-7b-slice.md` §0 A1 + Task 6.

**Verdict: PASS — Phase 7 continues (Task 7 unblocked), as corroboration on the simulator only.** Not owner acceptance, not hardware evidence, and `requiresValidation: false`, so **not** evidence for the validation path (review 4; Task 12 / A5 carries that).

## Step 1 — engine docs (`docs/api.md`, AetherEngine 7.70.0)

- "Constructing and binding": `AetherPlayerSurface(engine:)` is a SwiftUI view you drop in the tree; it mounts and binds an `AetherPlayerView`. One engine per surface. The engine never activates the audio session at construction; AVKit/renderer paths activate per playback. No tvOS-specific host requirement beyond that was found; the existing `PlaybackSurface(controller:)` (SpotterKit, unchanged) already does exactly this.
- "The audio session": tvOS declares `.longFormAudio`, iOS `.default` (#116). The app now declares the same via the shared seam `PlaybackAudioSession.routeSharingPolicy`.
- "Stop every engine before you let go of it": the spike view `closeSingle(id:)`s (which `stop()`s) on disappear and Menu, and guards cancellation/teardown before **and** after the `play` await.
- No requirement the app layer could not meet → no STOP.

## What ran

- DEBUG harness `-SpotterSurfaceSpike <url>` (`SpotterTV/Preview Content/`, absent from Release; `tv-demo-strings` covers `SpotterSurfaceSpike`/`TVSurfaceSpike`). One retained `PlaybackCoordinator(runtime: .live(), requiresValidation: false)`, one `PlaybackSurface`, active lifecycle context, ID-scoped teardown.
- Only the exact credential-free fixture `http://127.0.0.1:8765/live.m3u8` is accepted (no userinfo, query, fragment, other port/path/host/scheme), enforced in the DEBUG parser and again in the UI runner **before** the value reaches launch arguments. An invalid value renders an inert "Invalid -SpotterSurfaceSpike value" screen and never falls through to live ESPN/IPTV startup. Offline hosted proof: `TVSurfaceSpikeArgumentTests` (5 functions).
- Fixture (build machine only, never committed): `ffmpeg testsrc2 1920x1080@30 + 440 Hz sine → libx264/aac → HLS (2 s segments, 6 listed)` served by `python3 -m http.server 8765 --bind 127.0.0.1`. Checked live: `#EXTM3U`, `#EXT-X-MEDIA-SEQUENCE` 14 → 16 five seconds apart. Both processes stopped afterwards (no `http.server 8765` left).
- Burn-in clock and frame counter in the top-left of `testsrc2` give a human-readable advance oracle independent of the metrics.

### Runner A — XCUITest (`TVSpikeUITests.testLoopbackStreamPlaysWithAudio`)

`TEST_RUNNER_SPOTTER_SPIKE_URL=http://127.0.0.1:8765/live.m3u8 xcodebuild test -scheme SpotterTVUI -destination 'platform=tvOS Simulator,id=8D12AB7B-…' -parallel-testing-enabled NO -disable-concurrent-destination-testing -resultBundlePath <fresh mktemp -d>/spikeA.xcresult -only-testing:SpotterTVUITests/TVSpikeUITests`

Result: **1 passed, 0 skipped, 0 failed** (6.7 s), `** TEST SUCCEEDED **`. The assertion parses the **current** segments (`playing` · `primary` · `audio ok`) at both captures (not `contains("playing")`), plus `app.state == .runningForeground` at the second capture of the same launch. Overlay at both captures: `playing · primary · audio ok · seen: idle,loading,playing`.

### Runner B — `simctl` (no XCTest)

§4.5 guard passed first: literal UDID, `SpotterTV.app`, `CFBundleIdentifier com.emeraldpi.spotter`, `DTPlatformName appletvsimulator`, UDID under `tvOS-27-2`, `Booted`. Then `terminate` → `install` → `launch … -SpotterSurfaceSpike http://127.0.0.1:8765/live.m3u8` → **PID 78474**; 20 s; `simctl io screenshot` (`spike-b-1`); `launchctl list | grep UIKitApplication:com.emeraldpi.spotter` → **78474**; 2 s; `spike-b-2`; `launchctl` again → **78474** (same process); `terminate`. This is **in-process runner evidence** (install over the agent TV), not a clean-install capture. Overlay at both captures: `playing · primary · audio ok · seen: idle,loading,playing`.

## Measurement (full-resolution originals, 3840×2160, both runners)

Pipeline: same centered, overlay-free **fraction** crop (1600×900 at 3840×2160 → x=1120, y=630), fixed conversion to the **luma plane** (`format=gray`) on both crops, then `blend=all_mode=difference` **on the luma planes**, then `signalstats` `YAVG` (no range conversion after differencing). The status overlay (top-leading) and the burn-in timestamp are outside the crop.

| Control | Result | Expectation |
|---|---|---|
| identical frame vs itself (Runner A capture 1) | DIFF YAVG = **0** | fails `> 1` ✔ |
| black 3840×2160 | crop YAVG = **0** | fails `> 24` ✔ |
| two fixture frames 45 frames (1.5 s) apart, straight from the HLS segment (1920×1080) | DIFF YAVG = **1.315** | passes `> 1` ✔ |

| Runner | crop YAVG (1, 2) | DIFF YAVG (1 vs 2) | Visible advance (burn-in clock/frame) | Pattern displacement |
|---|---|---|---|---|
| A (XCUITest) | 127.803, 128.377 | **1.539** | 00:00:51.333 / 1540 → 00:00:53.567 / 1607 | gray block, diagonal rainbow bar and dotted tracks at different positions |
| B (`simctl`) | 122.304, 128.391 | **6.894** | 00:01:51.500 / 3345 → 00:01:53.800 / 3414 | rainbow bar swept from the top to the bottom, gray block replaced by a vertical bar |

Both runners: non-black (> 24) ✔, advancing (> 1) ✔, same PID for B ✔. No control or threshold was adjusted. Images (resized from the originals to 1920 wide, labeled): `docs/screenshots/phase-7/7b/spike/spike-{a,b}-{1,2}-resized-1920.png`. All four were read by eye: the full-screen colour-bar test pattern fills the screen aspect-correct with the top-leading overlay above the video.

## Caveats (not claims)

- `audio ok` = **no activation error reported** (`coordinator.audioSessionMessage == nil`). Audible AAC/HDMI output is **not** verified (owner hardware item).
- `seen` never contained `reconnecting` in either runner; live recovery was **not exercised/verified**.
- `requiresValidation: false` and the DEBUG bypass: not evidence for the normal path (Sources → Search → validated player), which Task 12 must demonstrate on the same installation (A5).
- Simulator only; no 4-tile or hardware decode claim.

## Harness faults / reruns

None. The first fixture `curl` raced ffmpeg's startup (empty reply); a retry 8 s later returned `#EXTM3U`, no rerun of a runner was needed.

---

# Four-up (Phase 7 Task 9, non-gating)

Branch `phase-7c`, 2026-11-25. Same agent Apple TV `8D12AB7B-…`. Plan: `2026-11-24-phase-7c-slice.md` §0 (Q4, A4) + Task 9 Step 6.

**Verdict (exact wording): four engine instances on one synthetic HLS feed on the simulator: played with advancing, non-black video in all four tile regions, with exactly one `primary` and three `secondary`, in Runner A and in a repeat of Runner B. Runner B's FIRST sample did not meet the pre-set luma-difference gate** (0.36–0.38 ≤ 1) although every tile visibly advanced; it is recorded as NOT PASS, not relabeled, and the repeat sample is reported beside it. This is **not** four independent provider streams, hardware decode, sustained performance, thermals or audible HDMI output. Hardware stays Task 17. Non-gating: it blocks nothing.

## What ran

- DEBUG harness `-SpotterSurfaceSpike http://127.0.0.1:8765/live.m3u8 -SpotterSurfaceSpikeTiles 4` (`SpotterTV/Preview Content/TVSurfaceSpikeGridView.swift`, absent from Release; `tv-demo-strings` covers `SpotterSurfaceSpikeTiles`). One retained `PlaybackCoordinator(runtime: .live(), requiresValidation: false)`, `start()`, `restrictSources`, `applyContext(selectedTab: .multiview, …, televisionLimit)` on **every** scene update (never `.games`), then four `addToMultiview` admissions on `spike-0…3` ("Spike 0…3", the one fixture URL), re-applying the context after each. Cancellation/teardown is checked before **and** after every admission; after teardown no admission is made and no context is re-applied (so a backgrounded app that tore down is never resumed). Teardown is `stopAllTiles()`; it is foreground-gated, and a backgrounded app has already suspended its engines. No active scene is synthesized. The single-surface `.games` harness is untouched.
- Parser (`TVSurfaceSpikeArgument`): the tiles flag accepts exactly `4`; absent = 1; anything else, a missing value, or an **orphan tiles flag with no URL flag** parses to nil and is still a spike request, so startup stays inert. Hosted: `TVSurfaceSpikeArgumentTests` (+`parsesFourTiles`, +`rejectsOtherTileCounts(_:)` ×6, orphan folded into the existing inertness test). The exact fixture URL is still enforced by the runner before launch arguments and again by the app parser.
- Fixture (build machine only, never committed): the Task 6 recipe (`ffmpeg testsrc2 1920x1080@30 + 440 Hz sine → libx264/aac → HLS, 2 s segments, 6 listed`, `python3 -m http.server 8765 --bind 127.0.0.1`). Both processes stopped afterwards (`pgrep` empty).

### Runner A — XCUITest

`TEST_RUNNER_SPOTTER_SPIKE_URL=http://127.0.0.1:8765/live.m3u8 xcodebuild test -scheme SpotterTVUI -destination 'platform=tvOS Simulator,id=8D12AB7B-…' -parallel-testing-enabled NO -disable-concurrent-destination-testing -resultBundlePath <fresh mktemp -d>/spikeA.xcresult -only-testing:SpotterTVUITests/TVSpikeUITests`

Result: **2 passed, 0 skipped, 0 failed** (`testLoopbackStreamPlaysWithAudio` + `testFourLoopbackTilesPlay`). The four-up case asserts at **both** captures (one continuous launch, `app.state == .runningForeground` at the second) that each `spike-status-<i>`'s FIRST field equals `playing`, that exactly one second field is `primary` and three `secondary`, and that no third field says `audio failed`. Read off `four-a-1`/`four-a-2`: tile 0 `playing · primary · audio ok · seen: loading,playing`; tiles 1–3 `playing · secondary · audio ok · seen: loading,playing`, at both captures.

### Runner B — `simctl` (no XCTest)

§4.5 guard passed first (literal UDID, `SpotterTV.app`, `com.emeraldpi.spotter`, `appletvsimulator`, the UDID under `tvOS-27-2`, `Booted`). `terminate` → `install` → `launch … -SpotterSurfaceSpike … -SpotterSurfaceSpikeTiles 4` → 20 s → `simctl io … screenshot` → `launchctl list` → 2 s → screenshot → `launchctl list` → `terminate`. This is **in-process runner evidence**, not a clean-install capture. Two independent launches:

| Sample | PID at launch | PID after shot 1 | PID after shot 2 | statuses at both shots (read by eye) |
|---|---|---|---|---|
| B (first) | 25733 | 25733 | 25733 | tile 0 `playing · primary`, tiles 1–3 `playing · secondary`, all `audio ok` |
| B2 (repeat, identical protocol) | 26019 | 26019 | 26019 | same |

## Measurement (3840×2160 originals; per-quadrant crop; Q4 thresholds fixed before the run)

Pipeline = the single-surface one, applied per tile: dimensions verified (3840×2160); each 1920×1080 quadrant is centre-cropped to **800×450** (same fraction as 1600×900 of the full frame; origins (560,315), (2480,315), (560,1395), (2480,1395); clear of the top-leading status overlay and the burn-in clock); fixed conversion to the **luma plane** (`format=gray`) on both crops; `blend=all_mode=difference` on the luma planes; `signalstats` `YAVG`. A tile passes only if `YAVG > 24` at **both** captures **and** absolute luma-difference `YAVG > 1`. No averaging across tiles; no threshold changed after seeing results.

| Control (run first) | Result | Expectation |
|---|---|---|
| identical frame (A tile 0 vs itself) | DIFF YAVG = **0.000** | fails `> 1` ✔ |
| black 3840×2160 | crop YAVG = **0.000** | fails `> 24` ✔ |
| two fixture frames 45 apart (1920×1080, same 560,315 800×450 crop) | DIFF YAVG = **3.917** (brightness 129.429) | passes ✔ |

| Sample | Tile | YAVG shot 1 | YAVG shot 2 | DIFF | Gate |
|---|---|---|---|---|---|
| A | TL | 127.642 | 127.152 | 5.239 | PASS |
| A | TR | 127.661 | 127.173 | 5.199 | PASS |
| A | BL | 127.596 | 127.132 | 5.156 | PASS |
| A | BR | 127.627 | 127.141 | 5.183 | PASS |
| B (first) | TL | 128.235 | 128.251 | 0.382 | **NOT PASS** |
| B (first) | TR | 128.234 | 128.240 | 0.370 | **NOT PASS** |
| B (first) | BL | 128.201 | 128.214 | 0.363 | **NOT PASS** |
| B (first) | BR | 128.194 | 128.199 | 0.360 | **NOT PASS** |
| B2 (repeat) | TL | 124.655 | 128.240 | 4.029 | PASS |
| B2 (repeat) | TR | 123.536 | 128.227 | 5.149 | PASS |
| B2 (repeat) | BL | 124.695 | 128.206 | 3.934 | PASS |
| B2 (repeat) | BR | 122.190 | 128.255 | 6.493 | PASS |

Visible advance (burn-in clock/frame, top-left of each tile, read by eye): A 24.4 s/frame ~732 → 26.6 s/~799 in all four tiles, bar/grey-tracks displaced; B 1:41.467/3044 → 1:43.833/3115 in all four tiles; B2 2:31.433/4543 → 2:33.800/4614 in all four. B's first sample therefore **did advance**; its centre crops happened to hold mostly the static colour bars while the moving bar and grey block were outside them, which the pre-set gate counted as not passing. That is recorded as it happened.

Images (resized from the 3840×2160 originals to 1920 wide, labeled; all six read by eye): `docs/screenshots/phase-7/7c/spike-four/four-{a,b,b2}-{1,2}-resized-1920.png`.

## Caveats (not claims)

- One synthetic feed duplicated four times: not four provider streams, no connection cap, no real decode load, no thermals, no HDMI audio. `audio ok` = no activation error only.
- `requiresValidation: false` bypass: not evidence for the validation path.
- Simulator rendering of the four surfaces is software-composited; it says nothing about Apple TV hardware.
- The one-constant fallback is `MultiviewViewport.televisionLimit = 2` (`MultiviewSession.setVisibleLimit` accepts only 2 and 4); four-specific demos/chooser/tests would then need adjusting. No `SpotterKit` fork. Not ordered.

## Harness faults / reruns

Two compile faults while writing the gated case (a key path over a main-actor property; fixed with closures) and one fixture-frame control that failed because this `ffmpeg` has no `-vsync` (switched to `-fps_mode passthrough`); no engine fault and no runner rerun for a harness reason. The B repeat was an additional identical-protocol sample, not a replacement.
