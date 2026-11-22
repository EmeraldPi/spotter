# Phase 6 Tranche 1 — Correctness Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prove `main` private and correct: an app privacy manifest, no `download(for:)` for credential-bearing URLs, no Preview Content fixtures in the Release app, the Search source-disable race and prefill edges pinned by tests, coherent error and empty states, an offline proof of discovery-fallback outage behavior, and the live choke point respected. All of it recorded as owner-acceptable evidence.

**Architecture:** Mostly proofs and small fixes at seams that already exist. New pure helpers (`SearchPrefill`, `GamesEmptyPresentation`, `SourceRefusalPresentation`) keep the decisions testable, and views only call them. Guide loading moves from `download(for:)` to `bytes(for:)` streamed into the existing work-directory file, and `download(for:)` is removed from `HTTPDataLoading` so nothing can call it. A `scripts/release-check.sh` script encodes the Release recipe once.

**Tech Stack:** Swift 6.4 (Swift 6 mode, strict concurrency), SwiftUI, iOS 26.0, Swift Testing, xcodebuild, `simctl`/`idb` on the agent simulator.

**Spec:** `docs/superpowers/specs/2026-11-22-phase-6-hardening-design.md`. This plan covers §5 Tranche 1, items 1–7. Tranche 2 is out of scope.

## Global Constraints

- Branch `openchamber/phase-6-hardening`. Use file-system-synchronized groups (add files on disk, never in pbxproj; a build-setting edit is allowed). One type per file, small structs, no computed-property sub-views.
- Swift 6.4 strict concurrency, `@Observable` + `@MainActor` stores, async/await, FormatStyle, Dynamic Type, no GCD, `Task.sleep(for:)`, `localizedStandardContains` for filtering.
- The hard rules are unchanged: no Rivulet code; AetherEngine from `docs/api.md` only (product `AetherEngine` only, dynamic FFmpeg); no data leaves the device; secrets stay in Keychain; no new third-party dependencies; no VOD/DVR/guide-grid hooks; `SpotterKit` stays UIKit-free.
- Unit tests make no live network requests and never use wall-clock sleeps. Hosted `SpotterTests` never link package products.
- Simulators: clean installs and screenshots happen only on the agent simulator `0F9489BB-B851-4084-BD4B-AD441DFB84C5`. Every installed build is also mirrored to the owner's iPhone `E4622C39-E9F0-40EE-A185-74893B668F50` with an in-place `xcrun simctl install` only. Never uninstall, erase, terminate or pass launch arguments on the owner's simulators. Always target a simulator by UDID.
- The Release recipe must stay green: Release build, `strings` demo-flag check, 9 license hashes, lockfile tuples, one dynamic FFmpeg set plus the engine manifest. DEBUG launch flags stay compiled out of Release.
- Fix boundary (owner): fix crashes, data loss, privacy or secret leaks, and correctness bugs. Record everything else. No new product behavior beyond the tranche items.
- Copy (owner reviews at sign-off): new strings are exactly the ones quoted in Tasks 5–7, in sentence case like the existing "No games today", "No streams found" and "Game not found".
- Commit after each task with a conventional message. Add each task's `AGENTS.md` Decision-log or Gotchas line in the same commit.
- Hosted focused runs use a fresh derived-data directory: `D=$(mktemp -d "${TMPDIR:-/tmp}/spotter-p6t1.XXXXXX")`, then
  `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -derivedDataPath "$D" -parallel-testing-enabled NO -only-testing:SpotterTests/<Suite>`.
  Always filter at suite level and check that the executed test count is non-zero (a single-test filter can match nothing and falsely pass).

## Review Focus

1. **A huge or slow XMLTV guide (hundreds of MB, gzip, a dropped connection mid-body) on the new `bytes(for:)` path.** It should land byte-identical in the work directory, a mid-body failure should fall through to the next guide URL, and the stream should be cancelled on every early exit. *Task 2:* `guideStreamIsWrittenByteIdenticalAcrossManyChunks`, `midBodyFailureFallsThroughToNextGuideURL`, `guideNon2xxCancelsStream`, `midBodyFailureCancelsStream`, `unwritableWorkFileIsStorageProblem`, `cancellationMidStreamCancelsStream`.
2. **Competitors with blank or duplicate short names** (TBD slots, personalized rows with no `shortName`, a tennis or UFC card). The prefill should never be blank, should never repeat the same name twice, and the button should be hidden when there is nothing to search. *Task 5:* `SearchPrefillTests` (all five tests).
3. **A source turned off while its channel scan is in flight, or while a game page is pushed from Search.** None of its rows should reappear when the user returns, and its in-flight results should never be published. *Task 4:* `disablingSourceDuringInFlightScanNeverPublishesItsRows`, `disabledInFlightScanThatIgnoresCancellationIsFenced`, `disableWhileDetailPushedFiltersBeforeDebounceOnReturn`.
4. **First launch offline with no cache.** Games should show "Couldn't load games" with Retry, never "No games today". *Task 6:* `neverFetchedAndFailingIsUnavailableNotEmpty`, `offlineFirstLaunchResolvesToUnavailable`.
5. **Tapping a stream whose source was just turned off.** The user should see an explanation, playback should not silently do nothing, and no engine should start. Turning off a source that is already playing must not raise this alert. This covers Game page `+` (`addToMultiview`), Swap Stream (`replace`) and a source turned off while a transfer awaits validation. *Task 7:* `refusedDisabledSourcePresentsAndAcknowledgeClears`, `disablingAPlayingSourceRaisesNoRefusalAlert`, `addToMultiviewWithDisabledSourceIsRefusedVisibly`, `replaceWithDisabledSourceIsRefusedVisibly`, `addToMultiviewDisabledWhileAwaitingValidationIsRefusedVisibly`, `refusalWhileSinglePlayerIsUpIsNotAlertedAndCloseClearsIt`.

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `Spotter/PrivacyInfo.xcprivacy` | Create | App privacy manifest: no tracking, no collected data, SystemBootTime `35F9.1` (the app uses `ProcessInfo.systemUptime` in `ESPNScheduleClient`) |
| `SpotterTests/PrivacyManifestTests.swift` | Create | Asserts that the app and engine manifests are bundled and what they declare |
| `SpotterKit/Sources/SpotterNetworking/HTTPDataLoading.swift` | Modify | Remove the `download(for:)` requirement |
| `SpotterKit/Sources/SpotterNetworking/URLSessionLoader.swift` | Modify | Remove `download(for:)` |
| `SpotterKit/Sources/IPTVKit/SourceLoader.swift` | Modify | Guides: `bytes(for:)` streamed into `<work>/<uuid>/download` |
| `SpotterKit/Tests/**`, `SpotterTests/**`, `Spotter/Preview Content/OfflineScheduleLoader.swift` | Modify | Drop `download(for:)` from every conformer; replace `MissingFileLoader` |
| `SpotterKit/Tests/IPTVKitTests/WorkDirectoryRemovingLoader.swift` | Create | Test loader that deletes the work subdirectories before streaming (storage-failure path) |
| `Spotter.xcodeproj/project.pbxproj` | Modify | Spotter target Release only: `EXCLUDED_SOURCE_FILE_NAMES` |
| `scripts/release-check.sh` | Create | The Release recipe as one script |
| `SpotterTests/SearchStoreTests.swift` | Modify | Race and reopen characterization tests |
| `Spotter/Features/Streams/SearchPrefill.swift` | Create | Pure prefill query for a game |
| `Spotter/Features/Streams/StreamsStatusView.swift` | Modify | Uses `SearchPrefill`; hides the button when the query is empty |
| `SpotterTests/SearchPrefillTests.swift` | Create | Prefill edge cases |
| `Spotter/Features/Games/GamesEmptyPresentation.swift` | Create | Pure loading / unavailable / filtered / empty decision |
| `Spotter/Features/Games/GamesEmptyState.swift`, `GamesView.swift` | Modify | Render the presentation; no duplicate footnote; Retry |
| `SpotterTests/GamesEmptyPresentationTests.swift` | Create | Decision table and the offline first-launch path |
| `Spotter/App/Playback/PlaybackCoordinator.swift` | Modify | `sourceRefusalMessage`, `acknowledgeSourceRefusal()` |
| `Spotter/Features/Player/SourceRefusalPresentation.swift` | Create | Alert binding (same pattern as `PlayerPresentation`) |
| `Spotter/App/RootTabView.swift` | Modify | One root alert |
| `SpotterTests/SourceRefusalPresentationTests.swift` | Create | Refusal presents, acknowledge clears, restrict does not present |
| `SpotterTests/DiscoveryFallbackStoreTests.swift` | Modify | Outage sequence, both-legs report, bounded log |
| `Spotter/App/Playback/PlaybackScoreDemand.swift` | Modify | Injected `now`; `isLive(at:)` |
| `SpotterTests/PlaybackScoreDemandTests.swift` | Modify | Expired-live boundary |
| `docs/superpowers/verification/2026-11-22-phase-6-tranche-1.md` | Create | Evidence record |
| `docs/screenshots/phase-6-tranche-1/` | Create | Captures |
| `AGENTS.md` | Modify | Status, decision log, gotchas |

---

### Task 1: App privacy manifest and privacy audit

**Files:**
- Create: `Spotter/PrivacyInfo.xcprivacy`
- Create: `SpotterTests/PrivacyManifestTests.swift`
- Modify: `AGENTS.md` (Decision log)

**Interfaces:**
- Consumes: none.
- Produces: the bundled `PrivacyInfo.xcprivacy` at the root of `Spotter.app` (Task 3's script checks for it).

- [x] **Step 1: Write the failing tests** in `SpotterTests/PrivacyManifestTests.swift` (`@Suite struct PrivacyManifestTests`). Load the plist with `PropertyListSerialization` from `Bundle.main`.

```swift
@Test func appManifestDeclaresNoTrackingAndOnlyBootTimeReason() throws {
    let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
    let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    #expect(plist["NSPrivacyTracking"] as? Bool == false)
    #expect((plist["NSPrivacyTrackingDomains"] as? [Any])?.isEmpty == true)
    #expect((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
    let apis = try #require(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
    #expect(apis.count == 1)
    #expect(apis.first?["NSPrivacyAccessedAPIType"] as? String == "NSPrivacyAccessedAPICategorySystemBootTime")
    #expect(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String] == ["35F9.1"])
}
@Test func engineManifestIsBundled() throws {
    let engine = try #require(Bundle.main.url(forResource: "AetherEngine_AetherEngine", withExtension: "bundle"))
    #expect(FileManager.default.fileExists(atPath: engine.appending(path: "PrivacyInfo.xcprivacy").path(percentEncoded: false)))
}
```

- [x] **Step 2: Run them to verify they fail**

Run: the focused hosted command with `-only-testing:SpotterTests/PrivacyManifestTests`.
Expected: `appManifestDeclaresNoTrackingAndOnlyBootTimeReason` FAILS (the `#require` on the URL). `engineManifestIsBundled` passes.

- [x] **Step 3: Create `Spotter/PrivacyInfo.xcprivacy`**

It is a plist with `NSPrivacyTracking` false, empty `NSPrivacyTrackingDomains`, empty `NSPrivacyCollectedDataTypes`, and one `NSPrivacyAccessedAPITypes` entry: `NSPrivacyAccessedAPICategorySystemBootTime` with reasons `["35F9.1"]`. Use the same plist layout as AetherEngine's manifest. Run `plutil -lint Spotter/PrivacyInfo.xcprivacy` and expect `OK`. The synchronized group copies it as a resource; do not touch the pbxproj.

- [x] **Step 4: Run the tests to verify they pass**

Run: the same focused command. Expected: 2 tests passed.

- [x] **Step 5: Run the audit commands and paste their output into the commit body**

Expected results:
- `grep -rn "systemUptime\|mach_absolute_time\|UserDefaults\|AppStorage\|attributesOfItem\|resourceValues\|volumeAvailableCapacity\|activeInputModes" Spotter SpotterKit/Sources --include=*.swift | grep -v "Preview Content"` finds only `ESPNScheduleClient.swift:17` (systemUptime).
- `grep -rhoE 'https?://[A-Za-z0-9.-]+' Spotter SpotterKit/Sources --include=*.swift | sort -u` finds only `site.web.api.espn.com`, `site.api.espn.com`, `github.com` (user-tapped About links), and `.invalid`/`example.com` placeholders (DEBUG previews and the `SourceProblem` copy).
- Existing proofs pass inside `swift test --package-path SpotterKit`: `URLSessionLoaderTests.defaultSessionHasNoCacheOrCookies`, `plainRequestGetsNoCachePolicy`. Inside the hosted `ChannelLogoCacheTests`: the memory-only and limit tests.
- Recorded observation (not a fix): ESPN team logos load through `AsyncImage` (`TeamLogoView.swift:21`), so the shared `URLCache` may cache them. ESPN logo URLs are allowed traffic and not source traffic, so the rule holds. Record this for the Task 10 evidence.

- [x] **Step 6: Commit**

```bash
git add Spotter/PrivacyInfo.xcprivacy SpotterTests/PrivacyManifestTests.swift AGENTS.md
git commit -m "feat(privacy): add app privacy manifest declaring boot-time reason 35F9.1"
```
Decision-log line: "2026-11-22 — Phase 6 T1 Task 1: app `PrivacyInfo.xcprivacy` (no tracking, no collected data, SystemBootTime 35F9.1 for `ESPNScheduleClient`'s monotonic `systemUptime` clock). AetherEngine and FFmpeg ship their own manifests. ESPN team logos use `AsyncImage` and the shared URLCache (allowed traffic, recorded, not changed)."

---

### Task 2: Guides via `bytes(for:)`; remove `download(for:)`

Why: the Xtream guide URL is `xmltv.php?username=…&password=…` (`XtreamClient.guideURL`), and today it goes through `download(for:)` (`SourceLoader.swift:135`). That breaks the project's rule "use `bytes(for:)` for anything whose URL or content carries credentials". This task applies the rule and makes it structural.

**Files:**
- Modify: `SpotterKit/Sources/SpotterNetworking/HTTPDataLoading.swift`, `SpotterKit/Sources/SpotterNetworking/URLSessionLoader.swift`, `SpotterKit/Sources/IPTVKit/SourceLoader.swift:63-88,130-148`
- Modify: every `HTTPDataLoading` conformer that has `func download(for` (`grep -rln 'func download(for' SpotterKit Spotter SpotterTests`), including `Spotter/Preview Content/OfflineScheduleLoader.swift`, `SpotterKit/Tests/IPTVKitTests/SuspendingLoader.swift` (delete `MissingFileLoader`) and `ProbeLoader.swift` (delete `downloadCalled`, along with its use in `SourceLoaderTests.m3uLoadNeverWritesAFile`)
- Delete test: `URLSessionLoaderTests.downloadMovesFileToCallerOwnedURL`
- Create: `SpotterKit/Tests/IPTVKitTests/WorkDirectoryRemovingLoader.swift`
- Test: `SpotterKit/Tests/IPTVKitTests/SourceLoaderTests.swift`

**Interfaces:**
- Consumes: `HTTPDataLoading.bytes(for:) async throws -> (HTTPByteStream, HTTPURLResponse)`, `HTTPByteStream.cancel()`, `URLRequest.spotter(_:timeout:)`.
- Produces: `HTTPDataLoading` with only `data(for:)` and `bytes(for:)`. `SourceLoader.loadGuide(urls:window:)` keeps its signature and error contract: `.guideUnavailable` when nothing arrived, `.guideUnreadable` when something arrived but nothing parsed, `.storage` for a local file failure, and `CancellationError`.

- [x] **Step 1: Write the failing tests** in `SourceLoaderTests`. `FileStubLoader`, `ProbeLoader` and `CancelRecordingLoader` already serve `bytes(for:)`.
  - `guideLoadStreamsThroughBytes`: `ProbeLoader(body: Data(contentsOf: fixture("xmltv-basic","xml")), probing: work)` (its `download` throws). `loadGuide(urls: [http://g.example.com/g.xml])` returns channels `["espn.us", "cnn.us"]`, and there are no leftovers.
  - `guideStreamIsWrittenByteIdenticalAcrossManyChunks`: build an XMLTV body above 1 MB by repeating the `<programme>` elements of `xmltv-basic` with in-window times (more than 150 chunks of 7 KB through `FileStubLoader .body`). The load parses, and the programme count equals the number written.
  - `midBodyFailureFallsThroughToNextGuideURL`: add `case stream([Data], failure: URLError)` to `FileStubLoader.Reply`; `bytes` returns `HTTPByteStream(chunks:failure:)` and `download`/`data` throw. URL 1 replies `.stream([Data("<tv>".utf8)], failure: URLError(.networkConnectionLost))`; URL 2 replies `.file(xmltv-basic)`. The load succeeds from URL 2, and there are no leftovers.
  - `guideNon2xxCancelsStream`: `CancelRecordingLoader([("g.xml", [.init(chunks: [Data("x".utf8)], status: 404)])])`. The load throws `.guideUnavailable`, and `cancelCount == 1`.
  - `unwritableWorkFileIsStorageProblem`: replaces `missingDownloadedFileIsStorageProblem`. `WorkDirectoryRemovingLoader(work:)` removes every subdirectory of `work` and then returns a 200 stream of `xmltv-basic` whose `cancel()` is counted (same counter shape as `CancelRecordingLoader`). The load throws `.storage`, and `cancelCount == 1`.
  - `midBodyFailureCancelsStream`: a `CancelRecordingLoader` stream that yields one chunk and then throws `URLError(.networkConnectionLost)`, as the only guide URL. The load throws `.guideUnavailable`, and `cancelCount == 1`.
  - `cancellationMidStreamCancelsStream`: a `CancelRecordingLoader` stream that yields one chunk and then suspends on a gate (no wall-clock sleep); the test cancels the loading task once the first chunk has been written. The load throws `CancellationError`, `cancelCount >= 1` (the iterator's `onCancel` may also fire; at least one is required, double-cancel is safe), and there are no leftovers.
  - The existing `cancellationIsRethrownAndCleansUp` keeps passing (`SuspendingLoader.bytes` already suspends).

- [x] **Step 2: Run them to verify they fail**

Run: `swift test --package-path SpotterKit --filter SourceLoaderTests`
Expected: `guideLoadStreamsThroughBytes` fails with `.guideUnavailable`, because today's path calls `download`. `midBodyFailure…` (download throws for `.stream`), `guideNon2xx…` (cancelCount 0), `unwritableWorkFile…`, `midBodyFailureCancelsStream` and `cancellationMidStreamCancelsStream` (cancelCount 0) also fail.

- [x] **Step 3: Implement in `SourceLoader.swift`**

Replace `private func download(_ url: URL, into directory: URL) async throws -> URL` with `private func streamToFile(_ url: URL, into directory: URL) async throws -> URL`. It keeps the same destination `directory.appending(path: "download")` and the same request timeout of 120 s.
- A transport error before the response, a non-2xx status, or an error thrown while iterating the stream becomes `SourceProblem.unreachable`.
- Failing to create or open the file (`FileManager.createFile`, `FileHandle(forWritingTo:)`) or `write(contentsOf:)` becomes `SourceProblem.storage`.
- Cancellation (`CancellationError` or `URLError.cancelled`, through the existing `isCancellation`) is rethrown as `CancellationError`. Check `Task.checkCancellation()` after each write too, so a cancel that lands between reads (during `write(contentsOf:)`) is seen.
- **`stream.cancel()` on every thrown exit after `loader.bytes(for:)` returns**: non-2xx, file create/open failure, a write failure (`.storage`), a mid-body transport error (`.unreachable`) and cancellation. Structure it as one `do { … } catch { stream.cancel(); throw mapped(error) }` around the status check, file setup and the read/write loop (or a `defer` with a `finished` flag that skips the cancel only after a clean EOF). Do not rely on the iterator's `onCancel`, which only covers a cancel that arrives while `nextChunk()` is suspended.
- Close the handle on every path.
- A partial file from a failed URL is never reused: `loadGuide` sets `downloadedAny = true` only after `streamToFile` returns, and each URL's `directory` is removed by the existing per-URL `defer` before the next URL is tried. Keep both as they are.

`loadGuide`'s loop is unchanged apart from the call name: `.storage` and cancellation propagate, and anything else continues to the next URL.

- [x] **Step 4: Remove `download(for:)` from `HTTPDataLoading` and `URLSessionLoader`.** Also remove it from every conformer, delete `MissingFileLoader`, `ProbeLoader.downloadCalled`, the `downloadCalled` assertion and `URLSessionLoaderTests.downloadMovesFileToCallerOwnedURL`. Update the doc comment on `bytes(for:)` to: "Streams the body in chunks; the only way to fetch a body whose URL or content may carry credentials."

Check: `grep -rn 'download(for' SpotterKit Spotter SpotterTests` returns nothing.

- [x] **Step 5: Run the tests to verify they pass**

Run: `swift test --package-path SpotterKit` (all suites). Then build the app: `xcodebuild -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -derivedDataPath "$D" build`.
Expected: 0 failures and `BUILD SUCCEEDED`.

- [x] **Step 6: Commit**

```bash
git commit -am "fix(privacy): stream guides via bytes(for:) and remove download(for:)"
```
(Add the new test file first with `git add`.)

Gotchas edit: replace the `download(for:)` gotcha with "`HTTPDataLoading` has no `download(for:)` (removed Phase 6 T1). Guides stream through `bytes(for:)` into the swept work directory (the body holds no secrets, but the Xtream guide URL does). Every credential-bearing request is `bytes(for:)` or `data(for:)`." Fix the 2026-11-19 decision line "only guides (no credentials) use the work directory" to read "only guide **bodies** (no credentials) use the work directory".

Accepted risk to record for Task 10: `HTTPByteStream(batching:)` iterates `URLSession.AsyncBytes` byte by byte, and the M3U path already does the same at 50k channels. Whether a real large Xtream guide refresh feels as fast as before is an owner check on a real source.

---

### Task 3: Release hygiene and the Release recipe script

**Files:**
- Create: `scripts/release-check.sh` (executable)
- Modify: `Spotter.xcodeproj/project.pbxproj`, only in the Spotter target's Release `XCBuildConfiguration` (`5A0000000000000000000010`)
- Modify: `AGENTS.md` (Gotchas: the Phase 4 Task 12 "Release still bundles Preview Content JSON" note becomes "excluded since Phase 6 T1")

**Interfaces:**
- Consumes: Task 1's `PrivacyInfo.xcprivacy`.
- Produces: `scripts/release-check.sh [derived-data-dir]`, which exits 0 only when every check prints `PASS`. Task 10 runs it.

- [x] **Step 1: Write `scripts/release-check.sh`.** Use `set -euo pipefail`. `D="${1:-$(mktemp -d …)}"`. It builds `-configuration Release` for the agent UDID destination into `$D` and sets `APP=$D/Build/Products/Release-iphonesimulator/Spotter.app`. Each check prints `PASS <name>` or `FAIL <name>` and records failure; the script exits 1 if any check failed. Checks:
  1. `fixtures`: `find "$APP" \( -name header-nba.json -o -name header-soccer-discovery.json \)` prints nothing.
  2. `manifests`: `$APP/PrivacyInfo.xcprivacy` passes `plutil -lint`, and `$APP/AetherEngine_AetherEngine.bundle/PrivacyInfo.xcprivacy` exists.
  3. `demo-strings`: no `*.debug.dylib` in `$APP`, and `strings -a "$APP/Spotter" | grep -E 'SpotterDemoContent|SpotterUnitTestHost|SpotterInitialTab|SpotterInitialDay|SpotterOpenGame|SpotterOpenSourceEditor|SpotterInitialStreamKind|SpotterPhase5Demo|SpotterPlaybackDemo|SpotterMultiviewDemo|SpotterProgressDemo|SpotterChromeRevealDemo|Phase5PreviewData|GhostGuardPreview'` finds nothing. These are every `-Spotter*` launch flag in the tree (all `#if DEBUG`-guarded as of this plan; `-SpotterOpenSourceEditor` is included too). Also cross-check the list: `grep -rhoE '"-Spotter[A-Za-z0-9]+"' Spotter | sort -u` must be a subset of the pattern; if a new flag appears, the check prints `FAIL demo-strings-list` naming it.
  4. `ffmpeg-set`: `ls "$APP/Frameworks" | sort` equals exactly the 9 AetherLib frameworks (avcodec, avfilter, avformat, avutil, dav1d, swresample, swscale, zimg, zvbi). Read the exact names from one real listing and hard-code them.
  5. `licenses`: exactly 9 `*.txt` in `$APP/SpotterKit_SpotterAbout.bundle`, each `cmp`-identical to `SpotterKit/Sources/SpotterAbout/Resources/Licenses/<name>`. Those sources are hash-pinned by `LicenseBundleTests`.
  6. `lockfiles`: `python3 -I` (stdlib `json`) compares the `(identity, location, version, revision)` sets of `SpotterKit/Package.resolved` and `Spotter.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`, and asserts AetherEngine 7.70.0/3cfe848…, FFmpegBuild 3.15.0/d445e6d…, LibDovi 2.2.0/caff700…, SMBClient 0.3.1/e636c2b… (full revisions are in the ghost-guard verification record).
  7. `no-debug-parsers`: **execute** an assertion program, as the Phase 5 and ghost-guard records did (not just `-typecheck`). The script writes a `main.swift` into a fresh `mktemp -d` directory (never inside the repo) that, for each pair (`InitialPhase5Argument`+`Phase5DemoScenario`, `InitialPlaybackArgument`+`PlaybackDemoScenario`, `InitialMultiviewArgument`+`MultiviewDemoScenario`, all in `Spotter/App/`), calls the parser with both flags present and a valid scenario for **every** case (`["-SpotterDemoContent", "-SpotterPhase5Demo", "<case>"]` over `Phase5DemoScenario.allCases`, and likewise for Playback/Multiview; use the parsers' real argument-taking entry point, reading its exact signature from the files) and counts non-nil results. Compile it with the host toolchain (`xcrun swiftc -o "$T/check" "$T/main.swift" <pair files…>`, no `-D DEBUG`; the files are Foundation-only, so a macOS build is valid; if one needs UIKit/SwiftUI, compile for the simulator and run with `xcrun simctl spawn 0F9489BB-B851-4084-BD4B-AD441DFB84C5`) and run it. PASS requires the program to print `failures: 0` with a non-zero case count. Sanity leg: the same program compiled **with** `-D DEBUG` must report every case non-nil, otherwise `FAIL no-debug-parsers-sanity` (the check would be meaningless).

- [x] **Step 2: Run it to verify it fails**

Run: `scripts/release-check.sh`
Expected: `FAIL fixtures`, with every other check `PASS`. If any other check fails, stop and report it; that would be a pre-existing regression.

- [x] **Step 3: Add `EXCLUDED_SOURCE_FILE_NAMES = "header-nba.json header-soccer-discovery.json";` to the Spotter target's Release build settings only.** Debug is unchanged, so previews and hosted tests (`ScheduleLeaseHarness.fixture`) keep `Bundle.main` access in Debug. If the setting does not remove the resources from a synchronized group, stop and report BLOCKED with the build log. Do not improvise a run-script phase.

- [x] **Step 4: Run it to verify it passes**

Run: `scripts/release-check.sh`. Expected: 7 `PASS` lines (plus the passing sanity leg of check 7), exit 0. Then run `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` and expect exit 0. That proves Debug still bundles the fixtures (the hosted fixture tests pass) and mirrors the build to the owner's iPhone in place.

- [x] **Step 5: Commit**

```bash
git add scripts/release-check.sh Spotter.xcodeproj/project.pbxproj AGENTS.md
git commit -m "chore(release): exclude Preview Content JSON from Release and script the Release recipe"
```

---

### Task 4: Source disabled mid-search (pin to the Phase 5 Task 6 spec)

The spec (`AGENTS.md`, 2026-11-21 Phase 5 Task 6) says a changed enabled set:
- synchronously filters the published ≤ 50 rows,
- drops both caches (the query cache and the source-only snapshot),
- re-filters loaded content by enabled IDs,
- and reuses same-key in-flight work.

Coordinator refusal is already pinned by `SearchPlaybackEntryTests.disabledSearchSourceIsRefusedWithoutEngineStart` and `PlaybackReconciliationTests.requestWithDisabledSourceStartsNoEngine` / `disabledSourceStopsSingleSynchronouslyBeforeGatedContentAndNeverResurrects`. This task adds the two windows that are not pinned yet.

**Files:**
- Test: `SpotterTests/SearchStoreTests.swift` (reuse the private `Rig`, `content`, `names`, `sourceA`/`sourceB`)
- Modify (only if a test is red): `Spotter/Stores/SearchStore.swift`

**Interfaces:**
- Consumes: `SearchStore.update(query:games:gamesRevision:contentRevision:enabledSourceIDs:loadContent:) async`, `SearchStore.cancel()`, `results`, `isSearching`. Also `SearchTestGate.close()/open()/untilEntered(_:)` and `SearchTestCounter.value`.
- Produces: no API change.

- [x] **Step 1: Write the tests**

```swift
@Test func disablingSourceDuringInFlightScanNeverPublishesItsRows() async {
    let rig = Rig()
    let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
    await rig.sleepGate.open(); await rig.channelGate.close()
    let first = rig.start("lakers", enabled: [sourceA, sourceB], sources: sources)
    await rig.channelGate.untilEntered(1)                    // scan of {A,B} is running
    let second = rig.start("lakers", enabled: [sourceA], sources: sources)   // same revision
    await rig.channelGate.untilEntered(2)                    // second's scan of {A} is parked too
    #expect(!names(rig.store.results).contains("Lakers B")) // first never published before the gate opened
    await rig.channelGate.open()
    await first.value; await second.value
    #expect(names(rig.store.results) == ["Lakers A"])
    #expect(await rig.channelScans.value == 2)
    #expect(rig.store.isSearching == false)
}
@Test func disabledInFlightScanThatIgnoresCancellationIsFenced() async {
    let rig = Rig(swallowCancellation: true)                 // first's scan finishes with {A,B} rows anyway
    let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
    await rig.sleepGate.open(); await rig.channelGate.close()
    let first = rig.start("lakers", enabled: [sourceA, sourceB], sources: sources)
    await rig.channelGate.untilEntered(1)
    let second = rig.start("lakers", enabled: [sourceA], sources: sources)
    await rig.channelGate.untilEntered(2)
    await rig.channelGate.open()
    await first.value                                         // first's late completion arrives
    #expect(!names(rig.store.results).contains("Lakers B")) // the work-id / generation fence dropped it
    await second.value
    #expect(names(rig.store.results) == ["Lakers A"])
    #expect(rig.store.isSearching == false)
}
@Test func disableWhileDetailPushedFiltersBeforeDebounceOnReturn() async {
    let rig = Rig()
    let sources = [content(sourceA, ["Lakers A"]), content(sourceB, order: 1, ["Lakers B"])]
    await rig.settle("lakers", enabled: [sourceA, sourceB], sources: sources)
    rig.store.cancel()                                        // a game page was pushed
    await rig.sleepGate.close()
    let back = rig.start("lakers", enabled: [sourceA], sources: sources)   // popped after disabling B
    await rig.sleepGate.untilEntered(2)
    #expect(names(rig.store.results) == ["Lakers A"])        // before the debounce ends
    await rig.sleepGate.open(); await back.value
    #expect(names(rig.store.results) == ["Lakers A"])
    #expect(await rig.loads.value == 2)                      // snapshot dropped, reloaded
}
```

Notes on the race tests: `rig.start` returns an unstructured `Task`, so the test must never open `channelGate` until `second` has provably entered it (`untilEntered(2)`); otherwise `first` could finish and publish before `second` starts and the test would prove nothing. `second` uses a different enabled set, so it is a different channel key and runs its own scan (entry 2). If `second`'s `applyEnabledChange` cancels `first` and `first`'s gate wait throws, `first` simply ends unpublished; the `swallowCancellation` variant covers the case where the scan ignores cancellation and returns `{A,B}` rows, which only the `channelWork?.id == id` / generation fence can stop. If `untilEntered(2)` never returns (i.e. `second` reused `first`'s in-flight work), that is itself a spec violation (different keys must not share work): fix it under Step 2.

- [x] **Step 2: Run them**

Run: the focused hosted command with `-only-testing:SpotterTests/SearchStoreTests`.
Expected: PASS (the suite is under its existing time limit, so a hang fails rather than stalls). These are characterization tests of shipped code. If either fails, fix `SearchStore` so it matches the spec bullets above (no API change, no new behavior), rerun, and say in the commit body which bullet was broken.

- [x] **Step 3: Commit**

```bash
git commit -am "test(search): pin source-disable during in-flight scan and pushed detail"
```
(Use `fix(search): …` if Step 2 needed a fix.) Decision-log line: "Phase 6 T1 Task 4: source-disabled-mid-search verified against Phase 5 Task 6 (in-flight scan and pushed-detail windows pinned); <no fix needed | fix: …>."

---

### Task 5: Search prefill edges

**Files:**
- Create: `Spotter/Features/Streams/SearchPrefill.swift`
- Modify: `Spotter/Features/Streams/StreamsStatusView.swift:20-28`
- Create: `SpotterTests/SearchPrefillTests.swift`
- Test: `SpotterTests/SearchStoreTests.swift` (reopen cases)

**Interfaces:**
- Consumes: `Game` (`name`, `away`/`home`: `Competitor.shortName/displayName/abbreviation`). Also `SearchNavigationState.open(_:)` (unchanged, already pinned by `SearchNavigationStateTests.reopenSameQueryResetsPath`).
- Produces: `enum SearchPrefill { static func query(for game: Game) -> String }`.

Rules:
- For each side, use the first non-blank value among `shortName`, `displayName` and `abbreviation`, trimmed of whitespace and newlines.
- Join away then home with one space. If the two picks are equal case-insensitively, use one.
- If both sides are blank, use `game.name` trimmed. If that is blank too, return `""`.

- [x] **Step 1: Write the failing tests** in `SpotterTests/SearchPrefillTests.swift`. Use a local `game(away:home:name:)` builder like the one in `SearchStoreTests` that sets all three competitor name fields.
  - `usesBothShortNames`: "Grizzlies" / "Cavaliers" gives `"Grizzlies Cavaliers"` (the same string the Phase 5 `prefill` demo produced).
  - `blankShortNameFallsBackToDisplayNameThenAbbreviation`: away shortName `"  "` with displayName "Memphis Grizzlies" gives `"Memphis Grizzlies Cavaliers"`. Away shortName and displayName `""` with abbreviation "MEM" gives `"MEM Cavaliers"`.
  - `identicalNamesAppearOnce`: "TBD" / "tbd" gives `"TBD"`.
  - `allBlankFallsBackToGameNameThenEmpty`: blank competitors with name "UFC 300: Main Card" give `"UFC 300: Main Card"`. All blank gives `""`.
  - `trimsWhitespaceAndNewlines`: " Lakers\n" / "\tCeltics " gives `"Lakers Celtics"`.

- [x] **Step 2: Run them to verify they fail**

Run: the focused hosted command with `-only-testing:SpotterTests/SearchPrefillTests`. Expected: compile failure, because `SearchPrefill` is not defined.

- [x] **Step 3: Implement `SearchPrefill.query(for:)` and use it in `StreamsStatusView`.** In `.noStreams`, compute `let query = SearchPrefill.query(for: game)`. Show the existing `Button("Search Channels")` only when `!query.isEmpty`; it calls `openSearch(query)`. The title and description copy are unchanged.

- [x] **Step 4: Add the reopen tests to `SearchStoreTests`**
  - `sameQueryReopenAfterPushedDetailReusesCachedChannels`: `settle("lakers", sources: [content(["Lakers HD"])])`, record the `sleeps`/`loads`/`channelScans` values, call `store.cancel()`, then `start("lakers", same revisions).value`. All three counters are unchanged, the results are still `["Lakers HD"]`, and `isSearching == false`.
  - `sameQueryReopenAfterCancelledDebounceCompletes`: with `sleepGate` closed, `start("lakers")`, `untilEntered(1)`, `store.cancel()`, and expect `isSearching == false`. Then `sleepGate.open()` and `start("lakers").value`. The results are `["Lakers HD"]` and `isSearching == false` (no stuck spinner).

- [x] **Step 5: Run the tests to verify they pass**

Run: the focused command with `-only-testing:SpotterTests/SearchPrefillTests -only-testing:SpotterTests/SearchStoreTests`. Expected: all pass, and the count includes the 5 + 2 new tests.

- [x] **Step 6: Interaction proof on the agent simulator only** (plain demo mode)

Do a clean install of the Debug app from `$D`: `xcrun simctl terminate`/`uninstall`/`install` on `0F9489BB-…`. Launch with `-SpotterDemoContent -SpotterInitialTab games`, wait at least 4 s, and use `idb ui describe-all` to find the game whose page shows "No streams found" (`PreviewData.noMatchGame`).
  1. Tap it, then tap `--match-key AXLabel "Search Channels"`. `describe-all` shows the Search tab selected with the field value equal to that game's two short names. Save `docs/screenshots/phase-6-tranche-1/prefill-plain-demo.png`.
  2. In Search, tap that game's row (this pushes the detail inside the Search stack), then tap "Search Channels" again. `describe-all` shows the Search root (no back button), the same query, and results without a spinner. Save `prefill-same-query-reopen.png`.

Mirror in place: `xcrun simctl install E4622C39-E9F0-40EE-A185-74893B668F50 "$D/Build/Products/Debug-iphonesimulator/Spotter.app"`. If idb taps fail, follow the AGENTS idb gotcha (check `idb list-targets`, retry) and record any fallback honestly.

- [x] **Step 7: Commit**

```bash
git add Spotter/Features/Streams/SearchPrefill.swift SpotterTests/SearchPrefillTests.swift docs/screenshots/phase-6-tranche-1
git commit -am "fix(search): robust no-streams prefill and pinned same-query reopen"
```
Decision-log line with the prefill rules above.

---

### Task 6: Games error and empty states

Today, a first launch with no network and no cache shows the footnote "Couldn't reach ESPN." *and* "No games today". The second claim is false. Before `start()` runs, the screen also briefly shows "No games today".

**Files:**
- Create: `Spotter/Features/Games/GamesEmptyPresentation.swift`, `SpotterTests/GamesEmptyPresentationTests.swift`
- Modify: `Spotter/Features/Games/GamesEmptyState.swift`, `Spotter/Features/Games/GamesView.swift:28-40`

**Interfaces:**
- Consumes: `ScheduleStore.lastFullFetch`, `isRefreshing`, `refreshProblem`, `refresh() async`. Also `FeedFilter(liveOnly:sport:)`.
- Produces:

```swift
enum GamesEmptyPresentation: Equatable {
    case loading, unavailable(String), filtered, empty
    static func resolve(hasFetched: Bool, isRefreshing: Bool, problem: String?, filter: FeedFilter) -> Self
    /// True for `.loading` and `.unavailable`: until a fetch has succeeded the empty state owns the status,
    /// so the inline `refreshProblem` footnote is hidden (including while Retry is in flight).
    var hidesInlineProblemFootnote: Bool
}
```

Order of the rules:
1. `!hasFetched && isRefreshing` → `.loading`
2. `!hasFetched`, with a problem → `.unavailable(problem)`
3. `!hasFetched` → `.loading`
4. `filter.liveOnly || filter.sport != nil` → `.filtered`
5. otherwise → `.empty`

`hasFetched` means `lastFullFetch != nil`; a cache load sets it.

- [x] **Step 1: Write the failing tests**
  - `neverFetchedAndFailingIsUnavailableNotEmpty`: `(false, false, "Couldn't reach ESPN.", FeedFilter())` gives `.unavailable("Couldn't reach ESPN.")`.
  - `neverFetchedWhileRefreshingOrBeforeStartIsLoading`: `(false, true, "x", .init())` gives `.loading`. `(false, false, nil, .init())` gives `.loading`.
  - `fetchedWithFiltersIsFiltered`: `FeedFilter(liveOnly: true)` gives `.filtered`, and `FeedFilter(sport: .soccer)` gives `.filtered`.
  - `fetchedWithPartialProblemIsPlainEmpty`: `(true, false, "Some leagues couldn't load.", .init())` gives `.empty`.
  - `hidesInlineProblemFootnote`: `.loading` and `.unavailable("x")` are `true`; `.filtered` and `.empty` are `false`. Also the Retry-in-flight case: `resolve(false, true, "Couldn't reach ESPN.", .init())` is `.loading` and hides the footnote (`ScheduleStore.refresh()` keeps the old `refreshProblem` until the fetch finishes, so the stale "Couldn't reach ESPN." must not reappear above "Loading games…").
  - `offlineFirstLaunchResolvesToUnavailable` (`@MainActor`): `ScheduleStore(client: ESPNScheduleClient(loader: OfflineScheduleLoader(), sleep: { _ in }), cache: JSONFileStore(fileURL: URL.temporaryDirectory.appending(path: "p6t1-\(UUID()).json")), sleep: { _ in })`, then `await store.start()`. Resolving from the store's three properties with `FeedFilter()` gives `.unavailable("Couldn't reach ESPN.")`.

- [x] **Step 2: Run them to verify they fail**

Run: the focused command with `-only-testing:SpotterTests/GamesEmptyPresentationTests`. Expected: compile failure.

- [x] **Step 3: Implement `resolve`, then render it** _(Owner check pending: previews not rendered; copy review of "Couldn't load games"/"Retry".)_

- `GamesEmptyState` becomes `GamesEmptyState(presentation: GamesEmptyPresentation, day: ScheduleDay, filter: Binding<FeedFilter>, retry: @escaping () async -> Void)`.
- `.loading`: the existing `ProgressView("Loading games…")`.
- `.unavailable(message)`: `ContentUnavailableView` with label "Couldn't load games" (`systemImage: "wifi.exclamationmark"`), description `Text(message)`, and action `Button("Retry") { Task { await retry() } }.buttonStyle(.glass)`.
- `.filtered`: the existing "No live games right now" / "No games \(day.rawValue)" title, "Try clearing your filters." and "Show all".
- `.empty`: the existing title without the description.
- In `GamesView`, compute the presentation once. Hide the inline `refreshProblem` footnote when `feed.isEmpty && presentation.hidesInlineProblemFootnote` (i.e. `.loading` or `.unavailable`, whenever `!hasFetched`). A fetched-but-empty feed (`.filtered`/`.empty`, e.g. "Some leagues couldn't load." with 0 games) keeps the footnote. Pass `retry: { await scheduleStore.refresh() }`.
- Update the `#Preview("Empty – live filter")` call. Add `#Preview("Empty – couldn't load")` built from `.unavailable("Couldn't reach ESPN.")`, inside `#if DEBUG`.

- [x] **Step 4: Run the tests to verify they pass**

Run: the same focused command. Expected: 6 passed.

- [x] **Step 5: Commit**

```bash
git add Spotter/Features/Games/GamesEmptyPresentation.swift SpotterTests/GamesEmptyPresentationTests.swift
git commit -am "fix(games): show couldn't-load state instead of 'No games' when the schedule never loaded"
```

---

### Task 7: Visible disabled-source playback refusal

Today, `PlaybackCoordinator.play` / the transfer path set `problem = .sourceUnavailable` (lines 273 and 507) with no player, and no view reads `coordinator.problem` for that case, so the tap silently does nothing. Worse, three paths never set it at all:
- `addToMultiview(_:fromSingleID:)` (line 346: `guard admits(request), isForegroundEligible else { return }`), reached from the Game page `+` (`StreamRow.swift:64`) and the player's Add to Multiview;
- `replace(tileID:with:)` (line 474, same guard shape), reached from `MultiviewStreamPicker.swift:52` (Swap Stream);
- `transfer(...)` when the source is disabled while it awaits validation or audio: `isCurrent()` fails on `admits(request)` and returns at line 505 (or at `guard await waitForAudio(), isCurrent()`) before line 506's `rejectedTransfers` check.

All of them must record the refusal.

**Single-player rule (defined here):** a refusal always records `problem = .sourceUnavailable`. `sourceRefusalMessage` stays nil while `singlePlayer != nil`, because the full-screen player covers the root alert and already shows its own reconciled unavailable state (the only stream it can add is its own current one, and `restrictSources` reconciles it). `closeSingle(id:)` clears a `.sourceUnavailable` problem so the root alert never pops late, after the player is dismissed, for a refusal the player already explained. When `singlePlayer == nil` (a `+` tap on a Game page, a Swap Stream pick, a Search row), the root alert presents.

**Files:**
- Modify: `Spotter/App/Playback/PlaybackCoordinator.swift` (next to `audioSessionMessage`)
- Create: `Spotter/Features/Player/SourceRefusalPresentation.swift`, `SpotterTests/SourceRefusalPresentationTests.swift`
- Modify: `Spotter/App/RootTabView.swift` (one `.alert` beside the root `.sheet`)

**Interfaces:**
- Consumes: `PlaybackCoordinator(runtime:multiview:controllerFactory:requiresValidation:)`, `restrictSources(to:)`, `applyContext(selectedTab:scenePhase:visibleLimit:)`, `play(_:) async`, `PlaybackAppFixtures.request(_:source:)`/`.sourceA`/`.sourceB`, `FakePlaybackEngine`, `PreviewPlaybackRuntime()`.
- Produces:
  - `var sourceRefusalMessage: String?`: `PlaybackProblem.sourceUnavailable.message` when `problem == .sourceUnavailable && singlePlayer == nil`, else nil.
  - Behavior fixes (no signature change): `addToMultiview(_:fromSingleID:)`, `replace(tileID:with:)` and `transfer(...)` record `.sourceUnavailable` as described above; `closeSingle(id:)` clears a `.sourceUnavailable` problem.
  - `func acknowledgeSourceRefusal()`: clears `problem` only when it is `.sourceUnavailable`.
  - `enum SourceRefusalPresentation { @MainActor static func isPresented(coordinator: PlaybackCoordinator) -> Binding<Bool> }`: get is `sourceRefusalMessage != nil`; setting it to false calls `acknowledgeSourceRefusal()`.

- [x] **Step 1: Write the failing tests** (`@MainActor @Suite(.timeLimit(.minutes(1)))`; a coordinator over `PreviewPlaybackRuntime()` and `FakePlaybackEngine`, context `.search`/`.active`/2, restricted to `[sourceA]`)
  - `refusedDisabledSourcePresentsAndAcknowledgeClears`: `await play(F.request("c1", source: F.sourceB))`. Then `sourceRefusalMessage == PlaybackProblem.sourceUnavailable.message`, `isPresented(...).wrappedValue == true`, and `singlePlayer == nil`. Setting `.wrappedValue = false` leaves `problem == nil` and the message nil.
  - `disablingAPlayingSourceRaisesNoRefusalAlert`: `requiresValidation: false`; play `F.request("c1")` from sourceA; `restrictSources(to: [])`. Then `sourceRefusalMessage == nil`.
  - `acknowledgeIsNoOpWithoutRefusal`: on a fresh coordinator, `acknowledgeSourceRefusal()` leaves `problem == nil`.
  - `addToMultiviewWithDisabledSourceIsRefusedVisibly`: context `.multiview`/`.active`/2 (or the tab the existing `PlaybackCoordinatorTests` use for adds), `singlePlayer == nil`. `await addToMultiview(F.request("c1", source: F.sourceB))`. Then `problem == .sourceUnavailable`, `sourceRefusalMessage == PlaybackProblem.sourceUnavailable.message`, the Multiview session has no tiles, `pendingAddition == nil`, and the fake engine factory created no engine.
  - `addToMultiviewRefusalPrecedesForegroundCheck`: same, but context `.background`. `problem == .sourceUnavailable` still (refusal is checked first, matching `play`).
  - `replaceWithDisabledSourceIsRefusedVisibly`: `requiresValidation: false`, add a tile for `F.request("c1")` (sourceA), then `let ok = await replace(tileID: tile, with: F.request("c2", source: F.sourceB))`. `ok == false`, `problem == .sourceUnavailable`, the message is non-nil, the tile still holds `c1`, and no second engine was created.
  - `addToMultiviewDisabledWhileAwaitingValidationIsRefusedVisibly`: `requiresValidation: true`, restricted to `[sourceA, sourceB]`. Start `Task { await coordinator.addToMultiview(F.request("c2", source: F.sourceB)) }`, yield until it is parked in validation (e.g. `inFlight`/demand observable through `syncEngines`, or the existing waiter seam the `PlaybackReconciliationTests` use), then `restrictSources(to: [sourceA])` and `reconcileChannels([:], completeSources: [])` to resume waiters. After the task finishes: `problem == .sourceUnavailable`, message non-nil, no tile, no engine.
  - `replaceDisabledWhileAwaitingValidationIsRefusedVisibly`: the same shape through `replace(tileID:with:)`; the result is `false`, the original tile is unchanged.
  - `refusalWhileSinglePlayerIsUpIsNotAlertedAndCloseClearsIt`: `requiresValidation: false`, play `F.request("c1")` (sourceA) so `singlePlayer != nil`, `restrictSources(to: [])`, then `await addToMultiview(F.request("c1"), fromSingleID: single.id)`. `problem == .sourceUnavailable`, `sourceRefusalMessage == nil`, no tile. Then `closeSingle(id: single.id)`: `problem == nil` and `sourceRefusalMessage == nil` (no late alert).

- [x] **Step 2: Run them to verify they fail**

Run: the focused command with `-only-testing:SpotterTests/SourceRefusalPresentationTests`. Expected: compile failure.

- [x] **Step 3: Implement** the coordinator fixes, the two coordinator members and `SourceRefusalPresentation`.
  - `addToMultiview(_:fromSingleID:)` and `replace(tileID:with:)`: split the first guard as `play` does — `guard admits(request) else { problem = .sourceUnavailable; return /* false for replace */ }` **before** `guard isForegroundEligible …`.
  - `transfer(...)`: at both post-`await` checks (inside the validation loop and after `waitForAudio()`), if `isCurrent()` fails and `!admits(request)`, set `problem = .sourceUnavailable` before `return false`. Other `isCurrent()` failures (stale token, background, origin changed, addition withdrawn) stay silent, as today.
  - `closeSingle(id:)`: after `singlePlayer = nil`, `if problem == .sourceUnavailable { problem = nil }`. In `RootTabView`, add `.alert("Stream unavailable", isPresented: SourceRefusalPresentation.isPresented(coordinator: coordinator)) { Button("OK", role: .cancel) {} } message: { Text(coordinator.sourceRefusalMessage ?? "") }`. The message is the existing string "This stream is no longer available from an enabled source."

- [x] **Step 4: Run the tests to verify they pass**

Run: the same focused command, plus `-only-testing:SpotterTests/PlaybackCoordinatorTests -only-testing:SpotterTests/SearchPlaybackEntryTests -only-testing:SpotterTests/PlaybackReconciliationTests`. Expected: all pass, and the count includes the 9 `SourceRefusalPresentationTests`.

- [x] **Step 5: Commit**

```bash
git add Spotter/Features/Player/SourceRefusalPresentation.swift SpotterTests/SourceRefusalPresentationTests.swift
git commit -am "fix(playback): explain a disabled-source refusal instead of failing silently"
```
Decision-log line: "Phase 6 T1 Task 7: every user-initiated disabled-source refusal (`play`, `addToMultiview`, `replace`, and a `transfer` whose source is disabled while awaiting validation/audio) records `.sourceUnavailable` before the foreground check; with no single player it shows one root alert 'Stream unavailable' with the existing message. With a single player up the alert is suppressed (the player shows its own unavailable state) and `closeSingle` clears the refusal so it never pops late. Restriction of a playing stream never raises it."

---

### Task 8: Discovery-fallback outage, offline proof

Existing proof: `DiscoveryFallbackTests` (16 package tests) and `DiscoveryFallbackStoreTests` (5 hosted). This task adds a sustained outage across refreshes, a total outage showing both legs, and the log bound.

**Files:**
- Test: `SpotterTests/DiscoveryFallbackStoreTests.swift`. Make `RoutingLoader.rules` a `private var` and add `func setRules(_ rules: [(String, Reply)])`.

**Interfaces:**
- Consumes: `ScheduleStore(previewGames:client:sleep:)`, `refresh() async`, `refreshProblem`, `games`, `lastFetchReport`, `diagnosticLogEntries`, `setVerboseRequestLogging(_:)`. Also `ScheduleDiagnosticsPresentation.rows(for:locale:timeZone:)` and `logLine(for:locale:timeZone:)`, `LeagueCatalog.defaultQueries`, `ScheduleQueryDiagnostic.attempts[].request?.text`.
- Produces: none.

- [x] **Step 1: Write the tests**
  - `sustainedOutageKeepsBannerAndGamesAcrossRefreshes`, three refreshes on one store:
    1. `soccerRules(fallback: .body(personalizedSoccer))` gives `refreshProblem == "Some leagues couldn't load."` and game `9002` present.
    2. `setRules([("espn.com", .status(502))])` gives `refreshProblem?.hasPrefix("Couldn't reach ESPN. Showing schedule from") == true` and `9002` still present.
    3. Healthy rules (the `apis/site/v2` CFB rule from `soccerRules` **first**, then `("espn.com", .body(#"{"sports":[]}"#))`) give `refreshProblem == nil` and no `.personalized` query in `lastFetchReport`.
  - `totalOutageReportShowsBothLegsWithRedactedLabels`: verbose on, rules `[("espn.com", .status(502))]`, one refresh. Then:
    - `report.queries.count == LeagueCatalog.defaultQueries.count + 5` and exactly 5 rows have `.personalized`.
    - `rows(for:)` has the same count, and exactly 5 rows mention "Personalized fallback" in their title or details.
    - Every personalized attempt's `request?.text` contains `"/apis/personalized/v2/scoreboard/header?sport="` and not `"league="`.
    - `refreshProblem?.hasPrefix("Couldn't reach ESPN.") == true` (complete failure; the preview store's `lastFullFetch = .now` adds the relative suffix).
  - `repeatedOutageRefreshesKeepLogBoundedAndNewestFirst`: verbose off, total outage, 13 sequential refreshes (16 summaries each). Then `diagnosticLogEntries.count == 200`, and the first 5 log lines (newest first) each contain "Personalized fallback".

- [x] **Step 2: Run them**

Run: the focused command with `-only-testing:SpotterTests/DiscoveryFallbackStoreTests`. Expected: PASS (characterization; 8 tests). A failure is a correctness bug against the 2026-11-22 Task 3 decision. Fix it in `ESPNScheduleClient`/`ScheduleStore` without changing any API, and say so in the commit.

- [x] **Step 3: Commit**

```bash
git commit -am "test(schedule): offline proof of sustained discovery outage, both legs and bounded log"
```

Gaps that only a real outage can prove (carry them into Task 10's record, not gating): real header-discovery 5xx while personalized recovers; whether real personalized tennis rows carry `competitionId`; the real offseason baseball envelope; ESPN behavior under an actual multi-hour outage.

---

### Task 9: Ghost-guard choke-point discipline

`PlaybackScoreDemand` is pure policy (its own doc says so) but calls the `.now` convenience `Game.isLive` (lines 31 and 33), which breaks the "pure code calls `isLive(at:)`" gotcha.

**Files:**
- Modify: `Spotter/App/Playback/PlaybackScoreDemand.swift`
- Test: `SpotterTests/PlaybackScoreDemandTests.swift`

**Interfaces:**
- Consumes: `Game.isLive(at:)`, `LiveGameValidity.maximumAge(for:)`, `PreviewData.liveGame`.
- Produces: `init(owner: UUID, now: @escaping @MainActor () -> Date = Date.init, setVisibility: @escaping @MainActor (Bool, UUID) -> Void)`. The `PlaybackDriver` call site is unchanged because `now` has a default and `setVisibility` stays the trailing closure.

- [x] **Step 1: Write the failing test** `expiredLiveGameNeverLeasesAtTheCutoff`. Let `age = TimeInterval(LiveGameValidity.maximumAge(for: live.league.sport).components.seconds)`. A demand whose `now` is `live.startDate + age − 1` records one `(true, owner)` call for `update(single: live, rendersSingle: true)`. A second demand whose `now` is `live.startDate + age` records no calls.

- [x] **Step 2: Run it to verify it fails**

Run: the focused command with `-only-testing:SpotterTests/PlaybackScoreDemandTests`. Expected: compile failure (no `now:` parameter).

- [x] **Step 3: Implement.** Store `now`. In `update(singleGame:…)`, evaluate `let date = now()` once and use `singleGame?.isLive(at: date) == true` and `multiviewGames.contains { $0.isLive(at: date) }`.

- [x] **Step 4: Run it to verify it passes** (the whole suite, 9 tests).

- [x] **Step 5: Run the discipline audit and paste it into the commit body**

`grep -rnE '\.isLive\b' SpotterKit/Sources Spotter --include=*.swift | grep -v 'isLive(at:' | grep -v 'Preview Content'`
Expected: only `Game.swift` (the definition), `PlaybackLoadOptions.swift` (`options.isLive`, an engine option, not `Game`), and view files under `Spotter/Features/`. Views may use the `.now` convenience; no `Stores/`, `App/` or `SpotterKit` match is allowed. Also confirm that no Tranche 1 file (Tasks 4–8) calls `.isLive`.

- [x] **Step 6: Commit**

```bash
git commit -am "fix(playback): score-demand policy uses isLive(at:) with an injected clock"
```
Decision-log line, including the accepted risks: (a) a lightning delay plus extra time can exceed the 4 h soccer window and lose live treatment; (b) a rendered screen re-evaluates only on its next body update, with no clock driver. Both are recorded, not fixed (owner fix boundary).

---

### Task 10: Evidence, full runs and the AGENTS status

**Files:**
- Create: `docs/superpowers/verification/2026-11-22-phase-6-tranche-1.md`
- Create: `docs/screenshots/phase-6-tranche-1/player-connection-limit.png` (the two prefill captures come from Task 5)
- Modify: `AGENTS.md` (Status row 6: "Tranche 1 `docs/superpowers/plans/2026-11-22-phase-6-tranche-1-correctness.md` — landed, owner acceptance pending"; Tranche 2 not started)

**Interfaces:**
- Consumes: everything above, plus `scripts/release-check.sh` and `scripts/test.sh`.
- Produces: the record the owner accepts.

- [x] **Step 1: Full runs**

Run `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh`. Expected: exit 0, the package and hosted totals (record both counts and compare them with the 647 / 416 ghost-guard baseline plus the new tests), and the owner mirror succeeds.

Then run `scripts/release-check.sh $(mktemp -d)`. Expected: 7 `PASS` lines. Do not install the Release build anywhere.

- [x] **Step 2: Capture on the agent simulator**

Clean install (fresh derived data, terminate + uninstall + install), launch with `-SpotterDemoContent -SpotterPlaybackDemo connection-limit`, wait at least 4 s, and capture. The image should show the `.connectionLimit` message "Your IPTV provider's connection limit was reached. Remove another stream or wait, then retry." Mirror in place to the owner's iPhone.

- [x] **Step 3: Write the record.** Follow the Phase 5 and ghost-guard pattern:
  - a command table (commands, derived-data paths, exit codes, counts)
  - a Release table (the 7 checks)
  - a screenshot table (only images actually inspected, with what each shows)
  - an error/empty-state matrix. One row per spec §5 item 5 state, each with its exact copy (read from the source, not paraphrased) and the test or capture that proves it. Cite these suites; before writing the record, run them (they are all in the Step 1 totals) and confirm each named test exists and passed. If a row has no backing test or capture, stop and report it rather than leaving the cell empty:

    | State | Proof |
    |---|---|
    | Schedule complete failure (with cache / without cache) | `ScheduleRefreshOutcomeTests.completeFailureKeepsCacheWithRelativeMessage`, `completeFailureWithoutCacheHasShortMessage` (package) |
    | Schedule partial failure | `ScheduleRefreshOutcomeTests.partialFailureMergesAndReports`; `GamesEmptyPresentationTests.fetchedWithPartialProblemIsPlainEmpty`; Task 8 `DiscoveryFallbackStoreTests.sustainedOutageKeepsBannerAndGamesAcrossRefreshes` |
    | Empty schedule | `GamesEmptyPresentationTests` (`.empty` rows, `hidesInlineProblemFootnote`) |
    | Filtered empty | `GamesEmptyPresentationTests.fetchedWithFiltersIsFiltered` |
    | Never loaded / offline first launch / Retry in flight | `GamesEmptyPresentationTests.neverFetchedAndFailingIsUnavailableNotEmpty`, `neverFetchedWhileRefreshingOrBeforeStartIsLoading`, `offlineFirstLaunchResolvesToUnavailable`, `hidesInlineProblemFootnote` (preview render is an owner check) |
    | No-source game page | `StreamsStatusTests.noSourcesWinsOverEverything` |
    | None-enabled game page | `StreamsStatusTests.allSourcesDisabledAsksToTurnOneOn` |
    | No-match game page, with / without prefill | `StreamsStatusTests.enabledSourcesPendingThenNoStreams`; `SearchPrefillTests` (all five, incl. the empty → button hidden case); captures `prefill-plain-demo.png`, `prefill-same-query-reopen.png`; `SearchStoreTests.sameQueryReopen…` (2) |
    | Empty search / prompt / channel problem | `SearchPresentationTests.noProblemKeepsTheOrdinaryStates`, `channelErrorWithNoTeamsOrGamesShowsTheProblemNotNoMatch`, `hitsStillShowResultsAlongsideAProblem` |
    | Disabled-source refusal (`.sourceUnavailable`, no engine) | `SourceRefusalPresentationTests` (all 9: play, addToMultiview, replace, upfront and disabled-while-awaiting, single-player rule); existing `SearchPlaybackEntryTests.disabledSearchSourceIsRefusedWithoutEngineStart`, `PlaybackReconciliationTests.requestWithDisabledSourceStartsNoEngine` |
    | Connection cap | `PlaybackProblemTests` (the parameterized kind → message cases incl. `.connectionLimit`/509) + `player-connection-limit.png` |

    Where the "no-source banner" in the spec means the Sources tab's own empty state ("No sources yet", `SourcesEmptyState`), record it as preview/capture-only if no test backs it, and say so in the row.
  - the Task 1 privacy audit outputs and observations
  - Task 8's real-outage gaps
  - Task 9's accepted risks
  - Task 2's guide-throughput owner check
  - **Pending owner checks:**
    - render the `#Preview("Empty – couldn't load")` preview
    - see the refusal alert on a real disabled source
    - run a real Xtream guide refresh after Task 2
    - check iPad, VoiceOver and About link taps (Tranche 2 scope)
  - The tranche is **not Done** until the owner accepts.

- [x] **Step 4: Commit**

```bash
git add docs/superpowers/verification/2026-11-22-phase-6-tranche-1.md docs/screenshots/phase-6-tranche-1 AGENTS.md
git commit -m "docs(phase6): Tranche 1 verification record and status"
```
