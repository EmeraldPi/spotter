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
