# Phase 7D loopback record (gated cases; agent Apple TV only)

Agent TV simulator `8D12AB7B-BBAA-418F-BE22-3F2A0879688C`, tvOS 27.2. Nothing here ran on owner hardware or an owner
simulator. The gated class `SpotterTVUITests/TVLoopbackUITests` is excluded from `scripts/test-tv.sh` (printed as
`tv-loopback: NOT RUN (gated; not green)`) and is **not** counted in the `tv-ui` line.

## Fixture (build machine only, never committed)

- `ffmpeg -re testsrc2 1920x1080@30 + 440 Hz sine → libx264/aac → HLS (2 s segments, 6 listed, delete_segments)` as `live.m3u8`,
  and a one-channel M3U `spotter-p7.m3u` ("Loopback Sports HD" → the HLS URL), both in one scratch directory served by
  `python3 -m http.server 8765 --bind 127.0.0.1`. Both processes were stopped afterwards (see the end of this file).
- The runner compares `SPOTTER_LOOPBACK_M3U` with the exact fixture string **before** launching or building any argument.
  The app holds no loopback literal; the URL reaches the app only by TV-keyboard typing.

## Probes (Task 11 Step 0)

- **V-KB (typing in the Sources editor): Branch A, typing works.** `TVSourcesUITests.testTypedPlaylistURLReachesTheField`
  (demo mode, no network): Select on the focused "Playlist URL" field presents the tvOS keyboard (`app.keyboards` exists),
  `app.typeText` enters `http://example.invalid/list.m3u`, Menu leaves the keyboard, the field's `value` equals the text, and
  Add goes from disabled to enabled (model binding). Cancel; nothing was submitted ("No sources yet" still shows).
  Search typing is **probed separately in Task 12** (a URL-field result does not establish Search).
- **V-FL (cache removed under fresh metadata): waits for Refresh Now.** `missingChannelCacheUnderFreshMetadataWaitsForRefreshNow`
  observed, on a new store over the same directory and secrets: no channel-load call, the channels are gone
  (`matchContent()` holds no channel), the status still reads 1 channel, no library problem. Forced Refresh Now (new store)
  gives exactly one more channel load and restores the exact channel ("Stub Channel One"). This is a SIMULATED file loss, not
  storage-pressure evidence; no `SourcesStore` change is in scope (owner decision, finding 6).
- **Index loss with secrets present** (`missingIndexWithSecretsPresentReadsEmptyAndReAddWorks`): a new store reads an empty
  library (`hasLoaded`, no `libraryProblem`); re-adding with a distinct ID works; the old source's known secret account
  (`sourceSecrets(oldID)`) is still present (1 orphan counted; the in-memory store has no enumeration, so only that known
  account is counted).

## Red evidence

- Unit: with `TVEmptyLibraryArgument`/`TVOfflineScheduleArgument` absent, `xcodebuild build-for-testing -scheme SpotterTV`
  failed to compile (`cannot find 'TVEmptyLibraryArgument' in scope`, `cannot find 'TVOfflineScheduleArgument' in scope`):
  a compile red, not executions. The file-loss tests exercise unchanged storage, so they are characterization, not a
  behavioral red.
- UI: with the Sources tab temporarily left on the placeholder, `TVSourcesUITests` executed **5**, **5 failed**:
  `testDeleteAsksFirstAndCancelKeepsTheSource` (`source-row.0` missing), `testEditorCancelReturnsFocusToTheSameRow` ("demo
  sources missing"), `testEmptyLibraryOffersAddSource` ("empty state missing"), `testRowMenuOffersSourceActions`
  (`source-row.0` missing), `testTypedPlaylistURLReachesTheField` ("M3U field missing").

## Task 11 gated run: `testPlainHTTPPlaylistLoadsChannelsAndSurvivesRelaunch`

(A final-build rerun of this case is recorded in the slice-gate section below.)

- Fresh agent-TV install (uninstall first), fresh result bundle, one execution, **1 passed, 0 failed, 0 skipped**.
- Precondition asserted by the test: "No sources yet" on first launch. Flow: Add Source → "Playlist URL" typed on the tvOS
  keyboard → Menu → Add; within 30 s `source-row.0` read "M3U Playlist, M3U, 1 channel …"; `app.terminate()`;
  relaunch on the same install with no uninstall; `source-row.0` listed again with "1 channel" within 20 s (best-effort
  save/reopen through production `SourcesStore` + `KeychainSecretStore` + `LiveSourceLoading`, schedule offline).
- Images (resized 1920 wide): `docs/screenshots/phase-7/7d/loopback/loopback-sources-added.png`,
  `…/loopback-sources-relaunched.png` (Sources tab; one "M3U Playlist · M3U" row, "1 channel · Updated 3 seconds ago",
  focus on the tab bar after the relaunch).

## Task 12 gated run: `testLoopbackSourceToPlayerJoinsValidation` (interim build; the final-build rerun is below)

- Fresh install, fresh result bundle, **1 passed, 0 failed, 0 skipped**. Flow, all on the real production path (no demo flag,
  `-SpotterOfflineSchedule`): precondition "No sources yet"; Add Source typed on the TV keyboard; `source-row.0` "M3U Playlist … 1 channel";
  `app.terminate()`; relaunch on the SAME install (no uninstall) and wait for the loaded saved row; focus the Search tab; focus enters the
  inline search keyboard (Down) and `typeText("Loopback")` — the SearchField's `value` is "Loopback"; exactly one `search-channel.*`,
  label "Loopback Sports HD, M3U Playlist" (the added source); Select → `SearchPlaybackEntry` → `coordinator.play` → real
  `PlaybackDriver` validation → `AetherPlaybackEngine` → `tv-player`; the player shows "Loopback Sports HD" within 3 s, the pause control's value is
  "Playing" (that is `wantsToPlay`, not decoded motion), no "Retry"; 6 s later (past the 4 s fade, no input) two full-screen captures 1.5 s
  apart with the app `runningForeground` at both; Menu → `tv-player` gone and focus back on the same row (label equal). No PID was sampled.
- V-SE: `.searchable` works as is. Typing in Search was probed on its own (`testTypingInTheSearchFieldChangesResults`, demo): the
  field is not a focus target; the keyboard is.
- **Measurement (off-test, thresholds fixed before the run; 3840×2160 originals, centre crop 1600×900 at x=1120,y=630, luma plane,
  `blend=all_mode=difference`, `signalstats`; the controls run first):**

| Item | Result | Expectation |
|---|---|---|
| control: identical frame twice | DIFF YAVG **0** | 0 |
| control: black 3840×2160 | crop YAVG **0** | fails `> 24` |
| control: two fixture (`testsrc2`) frames 45 apart | DIFF YAVG **3.361** | `> 1` |
| joined-1 / joined-2 | crop YAVG **128.837** / **129.344** | both `> 24` |
| joined-1 vs joined-2 | DIFF YAVG **6.303** | `> 1` |

  Burn-in clock/frame advanced 00:12:22.433 / 22273 → 00:12:24.167 / 22325 (read by eye from the two originals; the moving bar, grey
  cross, dotted pattern and checkerboard changed). **Gate: PASS** on this interim build. A system `_UIReplicantView` warning appears as a
  non-failing issue text in the bundle (not from Spotter code).
- Images (resized 1920): `docs/screenshots/phase-7/7d/loopback/joined-search-result.png` (Search tab, typed "Loopback", one channel row,
  keyboard above), `joined-player-controls.png` (player with controls: "Loopback Sports HD" title, close/info/add, pause focused, volume),
  `joined-1.png` / `joined-2.png` (controls faded, burn-in advancing), `joined-after-menu.png` (back on Search, the channel row lifted/focused).
- Red for the Search UI tests (placeholder tab): `TVSearchUITests` + the rewritten `testNoStreamsOffersSearchChannels` executed 5, 5 failed
  (`no Cavaliers result`, `no channel result`, `no team star`, `XCTAssertTrue failed`, `the Search field is not showing`). Unit: the
  scheme did not compile without `TVSearchResultsList` (compile red).
- Found by the green run, fixed in the view (not a test accommodation): (1) the team star could not be reached in a `List` cell → results are a
  `ScrollView` of focus sections; (2) after a typed query the player's Menu returned focus to the keyboard → explicit restore to the opening row.
