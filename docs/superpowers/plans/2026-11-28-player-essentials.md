# Player Essentials (Scope A, iOS single player) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the iOS full-screen player Picture in Picture that keeps playing in the background, a Now Playing card, AirPlay entry/exit, subtitle and audio-track pickers with native-rendition handoff, a read-only quality/media-info readout and a Fit/Fill toggle. Live-only playback, Multiview and tvOS stay unchanged.

**Architecture:** `SpotterKit/Playback` gains data-only seam types and new `PlaybackEngineDriving` commands/events. Each new requirement has a no-op default, so every existing conformer still compiles. `AetherPlaybackEngine` bridges the engine's published facts, sanitized at the boundary, into epoch-gated events. `PlaybackController` reduces them into `@Observable` state. The coordinator stays the single authority. It gives the single player a `.pictureInPicture` session policy, injected by the iOS app only, and keeps the single engine running in the background while PiP is active. Only the app layer touches AVKit/UIKit: the `AVPictureInPictureController` owner, the `AVRoutePickerView` wrapper, the scene-capture probe and the subtitle overlay.

**Tech Stack:** Swift 6.4 (Swift 6 mode, strict concurrency), SwiftUI, Observation, AVKit/AVFoundation (app layer only), AetherEngine 7.70.0 (`docs/api.md` only), Swift Testing, XCTest-free hosted tests.

**Spec:** `docs/superpowers/specs/2026-11-28-player-essentials-design.md` (approved 2026-11-28; owner calls: Now Playing ON, `UIBackgroundModes = audio` allowed, inline "Show on TV", codec/channels fallback for untagged tracks).

## Global Constraints

- Hard rule 1: no Rivulet code. Do not read, copy or paraphrase the reference app's code. The owner's screenshots are interaction reference only.
- Hard rule 2: integrate AetherEngine from `docs/api.md` (pin 7.70.0 / `3cfe848`) only. Never copy `Examples/`. Use product `AetherEngine` only, with no `AetherEngineSMB`, no traits and no engine patches.
- Hard rule 3: nothing leaves the device beyond the already-allowed traffic. No Chromecast and no `openURL` with a stream URL. No "open in…" hooks.
- Hard rule 4: no URL, header, credential or raw error text may appear on screen, in an accessibility value, in Now Playing identity or in a log. Engine strings are sanitized at the adapter (Task 1). Track `name` is never carried across the seam.
- Hard rule 5: no new third-party dependencies.
- Hard rule 6: no DVR/seek/scrubber/live-edge UI and no EPG/"next show". `PlaybackLoadOptions.live` keeps `isLive = true`, `dvrWindowSeconds = nil` and `.fastZap`.
- Hard rule 7 / spec: nothing in `SpotterKit/Sources` imports UIKit, AVKit or MediaPlayer. `rules-check.sh` `uikit-in-kit` and `kit-os-branches` stay PASS, so add no `#if os(` to SpotterKit.
- Shared app files (`PlaybackCoordinator`, `PlaybackRuntime`, `StreamInfoRows` and any file in the `SpotterTV` exception set `…0104`) gain no `#if os(` (`shared-os-branches` stays PASS). tvOS behavior is unchanged, because the TV app keeps the default `.standard` policy.
- New iOS-only files live under `Spotter/Features/Player/` and are not added to the TV exception set. `PlayerPiPController.swift` is the only new app file importing `AetherEngine` (for `SoftwarePiPSource`). `EngineInfo.swift` stays the other.
- Deployment target iOS 26.0, Xcode 27.2. Use `@Observable` + `@MainActor`, one type per file, no GCD, no `AnyView`, no `GeometryReader` and `Task.sleep(for:)` only. Guard no-op writes to observed state.
- Fullscreen is the existing `fullScreenCover(item:)` with the ID-captured `PlayerPresentation`. Do not use `AVPlayerViewController`, a fullscreen button or any dismissal change. `PlayerControls` actions stay keyed by controller ID, and no view touches an engine.
- Secrets stay in Keychain. `PlaybackLogPrivacy` is unchanged and still runs before every load.
- `Spotter/Info.plist` gains `UIBackgroundModes = [audio]` (iOS only). `PrivacyInfo.xcprivacy` is unchanged. The App Review justification for the audio mode is an owner upload step.
- Tile engines keep `backgroundPlaybackEnabled = false`, `backgroundTeardownGraceSeconds = 0` and no Now Playing ownership.
- `rendererAudioSessionActivationEnabled = false`, `deactivatesAudioSessionOnStop = false` and `maximumSubtitleOffsetSeconds = 0` stay for every engine.
- `preferredSubtitleLanguages = []` and `nativeSubtitlePreferredLanguages = []`. The only automatic subtitle selection is the answer to `systemCaptionRequest`.
- DEBUG launch flags compile out. `release-check.sh` stays 9 iOS + 6 tv PASS, and `rules-check.sh` stays 18 PASS + 1 INFO.
- Hosted `SpotterTests` touch no real services. The test destination is the agent simulator `id=0F9489BB-B851-4084-BD4B-AD441DFB84C5` only. Use suite-level `-only-testing:` and check the executed count.
- Commit after each task with a conventional message. In the same commit, record decisions and gotchas in AGENTS.md (Decision log / Gotchas).

## Review Focus

These are the most likely failures that no spec line pins. Each has a test in its owning task.

1. **The stream hiccups during background PiP.** A recovery full reload builds a fresh engine and the old PiP layer dies. Expected: the controller reports PiP inactive. In the background that falls back to today's suspend path: no engine, no audio demand, no silent restart while backgrounded. Owner: Task 2, `recoveryReloadDuringBackgroundPiPNeverRestartsSilently`.
2. **The viewer closes the player, the stream fails terminally, or Next is chosen while PiP is active.** Expected: PiP demand is withdrawn, the engine stops, no background audio is left behind, and no stale PiP flag survives into the next player. Owner: Task 2, `closingPlayerDuringPiPClearsDemandAndStopsEngine` and `terminalFailureDuringBackgroundPiPClearsDemand`.
3. **A lock-screen, Control Center or PiP-window Play/Pause arrives.** Expected: it goes through the coordinator's intent path, so `wantsToPlay`, the on-screen button, audio demand and background teardown all agree. Skip and seek commands are consumed and do nothing (live-only). Owner: Task 2, `lockScreenPauseRoutesThroughCoordinatorIntent` and `skipAndSeekCommandsAreConsumed`.
4. **A recovery reload happens, or the viewer picks tracks rapidly.** Expected: after a full reload the viewer's subtitle/audio pick is re-applied when the new list has the same id and language, and otherwise shows Off/default truthfully. With rapid picks the last one wins. Owner: Task 4, `recoveryReloadReappliesPickWhenSameTrackExists` and `rapidPicksLastWins`.
5. **Track tags or engine labels are hostile or empty** (a URL-looking language, credentials, newlines, an empty codec). Expected: nothing reaches a label, an AX value or a media-info row. The label falls back to codec/channels, then to "Track N". Owner: Task 1, `labelRejectsURLsCredentialsAndControlText`; Task 4, `unusableCodecIsOmitted`; Task 5, `rowsNeverCarryURLOrCredentials`.

---

## File Structure

**SpotterKit/Sources/Playback/Engine/** (new, data only, no UIKit/AVKit)
- `PlaybackTrack.swift`: one listed audio/subtitle track (no `name`).
- `PlaybackMediaFacts.swift`: codec, coded size, PAR, formats, audio label, delivery, route.
- `PlaybackVideoFormat.swift`, `PlaybackAudioDelivery.swift`, `PlaybackVideoRoute.swift`: engine enums mirrored.
- `PlaybackAirPlayState.swift`: the stays-local and can-move flags.
- `PlaybackPictureSource.swift`: `.playerLayer(AVPlayerLayer)` / `.sampleBuffer(SoftwarePiPSource)`.
- `PlaybackSessionPolicy.swift`: `.standard` / `.pictureInPicture`.
- `PlaybackEngineConfiguration.swift`: pure per-policy engine settings.
- `PlaybackNowPlayingIdentity.swift`: title/subtitle from the request.
- `PlaybackRemoteCommand.swift`: play / pause / togglePlayPause / unsupported.
- `PlaybackVideoGravity.swift`: `.fit` / `.fill`.
- `PlaybackSubtitleLine.swift`: a timed text or image cue.
- `PlaybackFactSanitizer.swift`: codec and label allowlist.
- Modify `PlaybackEngineDriving.swift` (new requirements + default extension in the same file), `PlaybackEngineEvent.swift`, `PlaybackLoadOptions.swift` and `AetherPlaybackEngine.swift`.

**SpotterKit/Sources/Playback/** (new pure helpers)
- `PlaybackTrackLabel.swift`, `PlaybackCaptionMatching.swift`, `PlaybackSubtitleTimeline.swift`.
- Modify `PlaybackController.swift`: media state, PiP, selection, gravity, AirPlay, restore.

**Spotter/** (app)
- Modify `App/Playback/PlaybackCoordinator.swift` (PiP demand split, policy, remote commands, claim) and `App/SpotterApp.swift` (inject `.pictureInPicture`).
- Modify `Info.plist` (audio background mode).
- New `Features/Player/`: `PlayerPiPController.swift`, `PlayerPiPButtonState.swift`, `AirPlayRoutePicker.swift`, `AirPlayNoticePresentation.swift`, `PlayerAirPlayNotice.swift`, `SceneCaptureProbe.swift`, `PlayerTrackPickerRows.swift`, `PlayerTrackPickerRow.swift`, `PlayerTrackPicker.swift`, `PlayerSubtitleOverlay.swift`, `PlayerControlLabels.swift`.
- Modify `PlayerView.swift`, `PlayerControls.swift`, `StreamInfoRows.swift` and `StreamInfoView.swift`.
- DEBUG: `App/PlaybackDemoScenario.swift`, `Preview Content/PreviewPlaybackEngine.swift`, `Preview Content/PlaybackPreviewData.swift`.

**Tests:** `SpotterKit/Tests/PlaybackTests/` (new suites + `FakePlaybackEngine.swift` recording) and `SpotterTests/` (new suites + `FakePlaybackEngine.swift` recording).

---

### Task 1: Media seam, sanitizer and engine policy

**Files:**
- Create: the 13 `Engine/` files listed above (excluding the modified ones).
- Modify: `SpotterKit/Sources/Playback/Engine/PlaybackEngineDriving.swift`, `PlaybackEngineEvent.swift`, `PlaybackLoadOptions.swift`, `AetherPlaybackEngine.swift`, `SpotterKit/Sources/Playback/PlaybackController.swift`
- Modify: `SpotterKit/Tests/PlaybackTests/FakePlaybackEngine.swift`, `SpotterKit/Tests/PlaybackTests/PlaybackLoadOptionsTests.swift`
- Test: `SpotterKit/Tests/PlaybackTests/PlaybackFactSanitizerTests.swift`, `PlaybackEngineConfigurationTests.swift`, `PlaybackControllerMediaStateTests.swift`

**Interfaces:**
- Consumes: the existing `PlaybackEngineDriving`, `PlaybackEngineBridge` epoch gate and `PlaybackController.receive(_:attempt:)`.
- Produces (all `public`, all `Sendable` except `PlaybackPictureSource`):
  - `struct PlaybackTrack: Equatable, Identifiable { let id: Int; let language: String?; let codec: String?; let channels: Int; let isDefault: Bool; let isForced: Bool; let isHearingImpaired: Bool; let isNativelyRendered: Bool }` with a memberwise `public init`. `codec` is already sanitized.
  - `enum PlaybackVideoFormat { case sdr, hdr10, hdr10Plus, dolbyVision, hlg }`
  - `enum PlaybackAudioDelivery { case none, noAudioInSource, streamCopy, bridged, decoded, droppedNoPipeline, playerManaged }`
  - `enum PlaybackVideoRoute { case none, remoteBypass, loopback, software, audio }`
  - `struct PlaybackMediaFacts: Equatable { var videoCodec: String?; var codedWidth: Int?; var codedHeight: Int?; var pixelAspectRatio: Double; var presentedFormat: PlaybackVideoFormat?; var sourceFormat: PlaybackVideoFormat?; var audioDecoderLabel: String?; var audioDelivery: PlaybackAudioDelivery; var route: PlaybackVideoRoute; static let unknown }`. `.unknown` has every optional nil, PAR 1, `.none`, `.none`. A width/height of 0 maps to nil.
  - `struct PlaybackAirPlayState: Equatable { var pictureStaysLocal: Bool; var pictureCanMoveToReceiver: Bool; static let none }`
  - `enum PlaybackPictureSource { case playerLayer(AVPlayerLayer); case sampleBuffer(SoftwarePiPSource) }` (`import AVFoundation`, `import AetherEngine`).
  - `enum PlaybackSessionPolicy: Equatable { case standard, pictureInPicture }`
  - `struct PlaybackEngineConfiguration: Equatable { let backgroundPlaybackEnabled: Bool; let backgroundTeardownGraceSeconds: Double; let ownsNowPlaying: Bool; let rendererAudioSessionActivationEnabled: Bool; let deactivatesAudioSessionOnStop: Bool; let maximumSubtitleOffsetSeconds: Double; static func make(for policy: PlaybackSessionPolicy) -> PlaybackEngineConfiguration }`. `ownsNowPlaying` drives all four engine `owns…` flags.
  - `struct PlaybackNowPlayingIdentity: Equatable { let title: String; let subtitle: String?; static func make(for request: PlaybackRequest) -> PlaybackNowPlayingIdentity }`
  - `enum PlaybackRemoteCommand: Equatable { case play, pause, togglePlayPause, unsupported }`
  - `enum PlaybackVideoGravity: Equatable { case fit, fill }`
  - `struct PlaybackSubtitleLine: Identifiable { let id: Int; let start: Double; let end: Double; let content: Content; enum Content { case text(String); case image(CGImage, position: CGRect) } }`. Rich text is flattened to `.text`.
  - `enum PlaybackFactSanitizer { static func codec(_ raw: String?) -> String?; static func label(_ raw: String?) -> String? }`
  - New `PlaybackEngineEvent` cases: `.subtitleTracks([PlaybackTrack], selectedID: Int?)`, `.audioTracks([PlaybackTrack], selectedID: Int?)`, `.mediaFacts(PlaybackMediaFacts)`, `.airPlay(PlaybackAirPlayState)`, `.pictureSourceChanged`, `.nativeSubtitleReady(Bool)`, `.systemCaptionRequest(language: String?)`, `.remoteCommand(PlaybackRemoteCommand)`.
  - New `PlaybackEngineDriving` requirements, each with a no-op/neutral default in a `public extension` in the same file:
    - `func applySessionPolicy(_ policy: PlaybackSessionPolicy, identity: PlaybackNowPlayingIdentity)`
    - `var pictureSource: PlaybackPictureSource? { get }` (default nil)
    - `func setPictureInPictureActive(_ active: Bool)`
    - `var needsForegroundVideoRestore: Bool { get }` (default false)
    - `func claimNowPlaying()`
    - `func selectSubtitleTrack(id: Int?)` (nil = `clearSubtitle()`)
    - `func selectAudioTrack(id: Int)`
    - `func setNativeSubtitleRendering(_ active: Bool)`
    - `func setNativeSubtitleMirror(_ on: Bool)`
    - `func setAirPlayReceiverShowsVideo(_ shows: Bool)`
    - `func setScreenMirrored(_ mirrored: Bool)`
    - `func setVideoGravity(_ gravity: PlaybackVideoGravity)`
    - `func currentSubtitleLines() -> [PlaybackSubtitleLine]` (default `[]`)
  - `PlaybackController` observable state (`public private(set)`, no-op writes guarded):
    - `subtitleTracks: [PlaybackTrack]`, `audioTracks: [PlaybackTrack]`
    - `selectedSubtitleID: Int?`, `selectedAudioID: Int?`
    - `mediaFacts: PlaybackMediaFacts`
    - `airPlay: PlaybackAirPlayState`
    - `isNativeSubtitleReady: Bool`
    - `pictureSourceRevision: Int`
  - `PlaybackController` session inputs:
    - `public var pictureSource: PlaybackPictureSource? { get }`
    - `@ObservationIgnored public var sessionPolicy: PlaybackSessionPolicy = .standard`
    - `@ObservationIgnored public var onRemoteCommand: (@MainActor (PlaybackRemoteCommand) -> Void)?`

- [ ] **Step 1: Write the failing tests**

```swift
// PlaybackFactSanitizerTests.swift
@Test func codecKeepsLibavcodecSpelling() {
    #expect(PlaybackFactSanitizer.codec("h264") == "h264")
    #expect(PlaybackFactSanitizer.codec("HEVC") == "hevc")
    #expect(PlaybackFactSanitizer.codec("pcm_s16le") == "pcm_s16le")
}
@Test(arguments: ["", "h264?token=x", "http://a", "a b", String(repeating: "a", count: 17), nil as String?])
func codecRejectsAnythingElse(raw: String?) { #expect(PlaybackFactSanitizer.codec(raw) == nil) }
@Test(arguments: ["Stream-copy (EAC3+JOC Atmos)", "TrueHD → FLAC bridge", "libavcodec AC3 → CoreAudio"])
func labelKeepsDecoderNames(raw: String) { #expect(PlaybackFactSanitizer.label(raw) == raw) }
@Test(arguments: ["http://h/x", "user@host", "a?b", "k=v", "a%20b", "a/b", "line\nbreak", "  ", String(repeating: "a", count: 65)])
func labelRejectsURLsCredentialsAndControlText(raw: String) { #expect(PlaybackFactSanitizer.label(raw) == nil) }

// PlaybackEngineConfigurationTests.swift
@Test func standardPolicyKeepsTodaysForegroundOnlySettings() {
    let c = PlaybackEngineConfiguration.make(for: .standard)
    #expect(!c.backgroundPlaybackEnabled && c.backgroundTeardownGraceSeconds == 0 && !c.ownsNowPlaying)
    #expect(!c.rendererAudioSessionActivationEnabled && !c.deactivatesAudioSessionOnStop && c.maximumSubtitleOffsetSeconds == 0)
}
@Test func pictureInPicturePolicyEnablesBackgroundAndNowPlaying() {
    let c = PlaybackEngineConfiguration.make(for: .pictureInPicture)
    #expect(c.backgroundPlaybackEnabled && c.backgroundTeardownGraceSeconds == 15 && c.ownsNowPlaying)
    #expect(!c.rendererAudioSessionActivationEnabled && !c.deactivatesAudioSessionOnStop && c.maximumSubtitleOffsetSeconds == 0)
}

// PlaybackControllerMediaStateTests.swift (@MainActor; FakeEngineFactory + settle())
@Test func trackEventsPublishListsAndSelection()      // emit .subtitleTracks([t3eng, t4fra], selectedID: 4) and .audioTracks([a1], selectedID: 1)
                                                       // → controller.subtitleTracks == [t3eng, t4fra], selectedSubtitleID == 4, audioTracks == [a1], selectedAudioID == 1
@Test func staleAttemptEventsAreDropped()             // start; capture attempt A; stop; start (attempt B); emit(.mediaFacts(f), attempt: A) → mediaFacts == .unknown
@Test func fullLoadResetsTrackFactsAndAirPlayState()  // populate tracks/facts/airPlay(staysLocal true); stop() → lists empty, selections nil, .unknown, .none, isNativeSubtitleReady false
@Test func equalEventsDoNotRepublish()                // emit .mediaFacts(f) twice; withObservationTracking({ _ = controller.mediaFacts }) armed between → onChange never fires on the second
@Test func pictureSourceChangedBumpsRevision()        // emit .pictureSourceChanged → pictureSourceRevision == 1
@Test func sessionPolicyIsAppliedBeforeEveryLoad()    // controller.sessionPolicy = .pictureInPicture; start → fake.log has "policy=pictureInPicture" before "load-enter";
                                                       // a recovery rung's new fake shows the same order
```

The Kit `FakePlaybackEngine` records each new call into `log`. The spellings are `"policy=\(policy)"`, `"pip=\(Bool)"`, `"claim"`, `"subtitle=\(id)"` or `"subtitle=off"`, `"audio=\(id)"`, `"nativeRendering=\(Bool)"`, `"nativeMirror=on|off"`, `"receiverVideo=\(Bool)"`, `"mirrored=\(Bool)"` and `"gravity=fit|fill"`. It also gets `var needsForegroundVideoRestore = false` and `var pictureSource: PlaybackPictureSource? = nil`.

In `PlaybackLoadOptionsTests.liveOptionsPolicy`, change `#expect(!options.prepareNativeSubtitles)` to `#expect(options.prepareNativeSubtitles)`. Keep `#expect(!options.eagerNativeSubtitleReaders)` and both empty-language expectations.

- [ ] **Step 2: Run them and confirm they fail**

Run: `swift test --package-path SpotterKit --filter 'PlaybackFactSanitizerTests|PlaybackEngineConfigurationTests|PlaybackControllerMediaStateTests|PlaybackLoadOptionsTests'`
Expected: compile failure (types missing), then FAIL on `prepareNativeSubtitles`.

- [ ] **Step 3: Implement the seam types and sanitizer**

`codec`: lowercase it, then accept only `^[a-z0-9_]{1,16}$`. `label`: trim whitespace/newlines. Reject empty, more than 64 characters, any of `://`, `@`, `?`, `=`, `%`, `/`, `\`, and any control character. `PlaybackNowPlayingIdentity.make`: `title = request.game?.name ?? channel.name` and `subtitle = request.game == nil ? nil : channel.name`.

- [ ] **Step 4: Wire the adapter (`AetherPlaybackEngine`)**

`configure(_:)` applies `PlaybackEngineConfiguration.make(for: currentPolicy)` to `backgroundPlaybackEnabled`, `backgroundTeardownGraceSeconds`, `rendererAudioSessionActivationEnabled`, `deactivatesAudioSessionOnStop` and `maximumSubtitleOffsetSeconds`. It sets `ownsVideoNowPlayingSession`, `ownsVideoNowPlayingCommands`, `ownsSoftwareNowPlaying` and `ownsAudioNowPlaying` from `ownsNowPlaying`. When `ownsNowPlaying` is true, it also calls `setNowPlayingInfo([MPMediaItemPropertyTitle: identity.title, MPMediaItemPropertyArtist: identity.subtitle ?? "Spotter"])`, using the string keys `"title"`/`"artist"`, since MediaPlayer can't be imported in the kit. Verify the literal key values against `MPMediaItemPropertyTitle`/`Artist` in Task 2's hosted test. It also installs `nowPlayingCommandInterceptor`, which maps `.play/.pause/.togglePlayPause` to the matching `PlaybackRemoteCommand` and everything else to `.unsupported`, emits `.remoteCommand` through the bridge and returns `true`. `applySessionPolicy` stores the policy and identity for the next `configure`. `configure` also applies the stored gravity, mirrored and PiP values.

`subscribe(_:epoch:)` adds sinks, each through `bridge.handle(engineEvent:epoch:)` and `.removeDuplicates()` where the value is Equatable:
- `$subtitleTracks` + `$activeSubtitleTrackIndex` → `.subtitleTracks`
- `$audioTracks` + `$activeAudioTrackIndex` → `.audioTracks`
- `$sourceVideoCodecName`, `$sourceVideoWidth/Height`, `$videoFormat`, `$sourceVideoFormat`, `$activeAudioDecoder`, `$audioDelivery` and `$videoRoute` → one `.mediaFacts`, built with `PlaybackFactSanitizer` and PAR from `sourceVideoPixelAspectRatio`
- `$airPlayPictureStaysLocal` + `$airPlayPictureCanMoveToReceiver` → `.airPlay`
- `$softwarePiPSource` → `.pictureSourceChanged`
- `$nativeSubtitleRenditionAvailable` → `.nativeSubtitleReady`
- `systemCaptionRequest` → `.systemCaptionRequest(language:)`, subscribed once per engine lifetime before `load`

`TrackInfo` maps to `PlaybackTrack` without `name`. `pictureSource` returns `.playerLayer(nativePlayerLayer)` when non-nil, else `.sampleBuffer(softwarePiPSource)` when non-nil, else nil. The commands map 1:1:
- `selectSubtitleTrack(index:)` / `clearSubtitle()`
- `selectAudioTrack(index:)`
- `setNativeSubtitleRendering`
- `setNativeSubtitleSelected(track: on ? nativeSubtitleDefaultOrdinal : nil)`
- `setAirPlayReceiverShowsVideo`, `setScreenMirrored`
- `videoGravity = .resizeAspect` / `.resizeAspectFill`
- `claimNowPlaying()`, `pictureInPictureActive`
- `currentSubtitleLines()` reads `subtitleCues` at the non-published `sourceTime`

Set `prepareNativeSubtitles = true` in `PlaybackLoadOptions.live`.

- [ ] **Step 5: Reduce the events in `PlaybackController`**

`receive` handles the new cases. Clear the media state in `releaseEngine()`. `installEngine` calls `applySessionPolicy(sessionPolicy, identity: .make(for: request))` before `load`. `.remoteCommand` forwards to `onRemoteCommand` and never touches the driver itself.

- [ ] **Step 6: Run the tests and confirm they pass, with no regressions**

Run: `swift test --package-path SpotterKit`
Expected: all PASS; package count = previous + new.

Run: `scripts/rules-check.sh`
Expected: 18 PASS + 1 INFO (`uikit-in-kit`, `kit-os-branches` PASS).

- [ ] **Step 7: Commit**

```bash
git add SpotterKit
git commit -m "feat: add player media seam, fact sanitizer and per-policy engine configuration"
```

---

### Task 2: PiP lifecycle and Now Playing

**Files:**
- Modify: `SpotterKit/Sources/Playback/PlaybackController.swift`, `Spotter/App/Playback/PlaybackCoordinator.swift`, `Spotter/App/SpotterApp.swift`, `Spotter/Info.plist`, `Spotter/Features/Player/PlayerView.swift`, `PlayerControls.swift`, `SpotterTests/FakePlaybackEngine.swift`
- Create: `Spotter/Features/Player/PlayerPiPController.swift`, `PlayerPiPButtonState.swift`
- Test: `SpotterKit/Tests/PlaybackTests/PlaybackControllerPiPTests.swift`, `SpotterTests/PlayerPiPLifecycleTests.swift`, `SpotterTests/PlayerPiPButtonStateTests.swift`, `SpotterTests/InfoPlistBackgroundModeTests.swift`

**Interfaces:**
- Consumes (Task 1): `sessionPolicy`, `pictureSource`, `pictureSourceRevision`, `onRemoteCommand`, `PlaybackRemoteCommand`, `PlaybackNowPlayingIdentity`, and the driver requirements `setPictureInPictureActive`, `needsForegroundVideoRestore` and `claimNowPlaying`.
- Produces:
  - `PlaybackController.isPictureInPictureActive: Bool` (`public private(set)`)
  - `public func setPictureInPictureActive(_ active: Bool)`, forwarded to the driver and re-applied to each new engine. `.pictureSourceChanged` from a fresh engine, or a nil source, sets it false.
  - `public func restoreAfterBackgroundIfNeeded() -> Bool`: true → the engine is released, `wantsToPlay == false` and the session is invalidated, so only explicit Play reloads.
  - `public func claimNowPlaying()`
  - `PlaybackCoordinator.init(runtime:multiview:controllerFactory:requiresValidation:singlePolicy: PlaybackSessionPolicy = .standard)`
  - `PlaybackCoordinator.setPictureInPictureActive(singleID: UUID, active: Bool)`: a stale ID is ignored.
  - `@MainActor @Observable final class PlayerPiPController: NSObject, AVPictureInPictureControllerDelegate` with `init(controller: PlaybackController, coordinator: PlaybackCoordinator)`, `private(set) var isPossible: Bool`, `private(set) var isActive: Bool`, `func rebuild()`, `func toggle()` and `func stop()`
  - `struct PlayerPiPButtonState: Equatable { let title: String; let systemImage: String; let value: String; let isEnabled: Bool; static func make(isPossible: Bool, isActive: Bool) -> PlayerPiPButtonState }`

- [ ] **Step 1: Write the failing tests**

```swift
// PlaybackControllerPiPTests.swift (package)
@Test func pictureInPictureFlagReachesDriver()                    // start; setPictureInPictureActive(true) → fake.log contains "pip=true"; isPictureInPictureActive
@Test func freshEngineClearsPictureInPictureAndBumpsSourceRevision() // pip true; transient failure → recovery creates engine 2 → isPictureInPictureActive == false, pictureSourceRevision increased,
                                                                   // engine 2 log has no "pip=true"
@Test func restoreAfterBackgroundReleasesEngineAndRequiresExplicitPlay() // fake.needsForegroundVideoRestore = true → restoreAfterBackgroundIfNeeded() == true, stopCount == 1,
                                                                   // wantsToPlay == false, factory.engines.count unchanged; play() → one new engine, loadCount 1
@Test func restoreIsNoOpWhenVideoRetained()                       // needsForegroundVideoRestore false → returns false, stopCount 0
@Test func remoteCommandsAreForwardedNotActedOn()                 // emit .remoteCommand(.pause) → onRemoteCommand got [.pause]; fake.pauseCount == 0
@Test func nowPlayingIdentityUsesGameThenChannelNeverURL()        // with game: title == game.name, subtitle == channel.name; game nil: title == channel.name, subtitle == nil;
                                                                   // neither contains "://" (fixture URL has user:pass)

// PlayerPiPLifecycleTests.swift (hosted; PlaybackEnv with singlePolicy: .pictureInPicture)
@Test func pipActiveKeepsSingleEngineAndAudioAcrossBackground()   // play single, settle, coordinator.setPictureInPictureActive(singleID: single.id, active: true), context(.games, .background)
                                                                   // → engine.stopCount == 0, runtime.clearCount unchanged, runtime.demands.last == (false, true)
@Test func withoutPiPBackgroundStillSuspendsAndClears()           // same without PiP → stopCount ≥ 1, runtime.calls.last == "clear"
@Test func pipEndingInBackgroundFallsBackToSuspend()              // background with PiP, then setPictureInPictureActive(false) → stopCount ≥ 1, calls.last == "clear"
@Test func pausedInPiPDropsAudioDemandButKeepsEngineForGrace()    // background with PiP; setPlaying(false) → stopCount == 0, calls.last == "clear"
@Test func interruptionDuringPiPStillSuspends()                   // background with PiP; runtime.send(.interruptionBegan) → stopCount ≥ 1
@Test func foregroundReturnWithReleasedVideoShowsPlayAndDoesNotReload() // background with PiP; fake.needsForegroundVideoRestore = true; context(.games, .active)
                                                                   // → engines.count unchanged, single.wantsToPlay == false; setPlaying(true) → exactly one new load
@Test func tilesNeverGetPictureInPicturePolicy()                  // tile engines' policy log == ["policy=standard"]; single's == "policy=pictureInPicture"
@Test func defaultCoordinatorKeepsStandardSinglePolicy()          // PlaybackCoordinator without singlePolicy → single engine "policy=standard" (tvOS unchanged)
@Test func pipFlagFromStaleSingleIDIsIgnored()                    // setPictureInPictureActive(singleID: oldID, active: true) after reopen → new single not PiP
@Test func singleClaimsNowPlayingWhenPlayingTilesNever()          // single status → .playing: claimCount ≥ 1; every tile engine claimCount == 0
@Test func lockScreenPauseRoutesThroughCoordinatorIntent()        // emit .remoteCommand(.pause) on single engine → single.wantsToPlay == false, pauseCount == 1;
                                                                   // .togglePlayPause → wantsToPlay == true
@Test func skipAndSeekCommandsAreConsumed()                       // emit .remoteCommand(.unsupported) → wantsToPlay, loadCount, pauseCount unchanged
@Test func closingPlayerDuringPiPClearsDemandAndStopsEngine()     // pip true (foreground); closeSingle(id:) → stopCount ≥ 1, calls.last == "clear"; next play() single has isPictureInPictureActive == false
@Test func terminalFailureDuringBackgroundPiPClearsDemand()       // background with PiP; emit .failed(.unsupported) → engine stopped, calls.last == "clear"
@Test func recoveryReloadDuringBackgroundPiPNeverRestartsSilently() // background with PiP; emit transient failure; settle → hub.liveCount == 0, calls.last == "clear",
                                                                   // single.isPictureInPictureActive == false

// PlayerPiPButtonStateTests.swift
@Test func unavailableIsDisabled()  // make(false, false) == .init(title: "Picture in Picture", systemImage: "pip.enter", value: "Unavailable", isEnabled: false)
@Test func inactiveOffersEnter()    // make(true, false) → value "Enter", systemImage "pip.enter", enabled
@Test func activeOffersExit()       // make(true, true)  → value "Exit", systemImage "pip.exit", enabled

// InfoPlistBackgroundModeTests.swift
@Test func declaresAudioBackgroundModeOnly()  // Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] == ["audio"]
@Test func nowPlayingKeysMatchMediaPlayer()   // import MediaPlayer: MPMediaItemPropertyTitle == "title", MPMediaItemPropertyArtist == "artist" (pins the kit's literals)
```

The `SpotterTests` `FakePlaybackEngine` gets these recordings: `lastAttemptID`, `emit(_:)`, `pauseCount`, `claimCount`, `policies: [String]`, `pipLog: [Bool]` and `var needsForegroundVideoRestore = false`. They match the Kit fake's spellings.

- [ ] **Step 2: Run them and confirm they fail**

Run: `swift test --package-path SpotterKit --filter PlaybackControllerPiPTests`
Run: `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -only-testing:SpotterTests/PlayerPiPLifecycleTests -only-testing:SpotterTests/PlayerPiPButtonStateTests -only-testing:SpotterTests/InfoPlistBackgroundModeTests`
Expected: compile failure, then FAIL.

- [ ] **Step 3: Implement controller PiP and restore**

The PiP flag is controller state that is pushed to each new engine at install. Recovery and fresh loads clear it as specified above. `restoreAfterBackgroundIfNeeded` uses the existing `sessionInvalidated` path.

- [ ] **Step 4: Implement the coordinator demand split**

Add `singleKeepsRunning = isForegroundEligible || (backgrounded && interruption == .none && singlePlayer?.isPictureInPictureActive == true)`. It replaces `isForegroundEligible` only in the single-player branch of `syncEngines` and the single clause of `wantsPlayback`. Multiview and in-flight reservations keep `isForegroundEligible`.

Demand calls `runtime.setDemand(keepsScreenAwake: !backgrounded, needsAudio: true)`. When `audioReady` is already true and only `keepsScreenAwake` changed, re-issue `setDemand`, generation-guarded as today.

On `applyContext(.active)` after a background, call `singlePlayer?.restoreAfterBackgroundIfNeeded()` before the resume branch. The `play` factory path sets `controller.sessionPolicy = singlePolicy` and `controller.onRemoteCommand`. `.play` → `setPlaying(true)`, `.pause` → `setPlaying(false)`, `.togglePlayPause` → `!wantsToPlay`, `.unsupported` → nothing. Call `claimNowPlaying()` when the single reaches `.playing` and on every return to `.active`. `SpotterApp` passes `singlePolicy: .pictureInPicture` in both production constructions. Keep the `PlaybackRuntime.live()` token, which `tv-app-wiring` checks.

- [ ] **Step 5: Implement the app-layer PiP pieces**

`PlayerPiPController` builds `AVPictureInPictureController(contentSource: .init(playerLayer:))` for `.playerLayer`, and uses `source.makePictureInPictureController()` for `.sampleBuffer`. It rebuilds on every `pictureSourceRevision` change and stops PiP first if it is active. It sets `canStartPictureInPictureAutomaticallyFromInline = true`.

Delegate methods:
- `willStart` → `coordinator.setPictureInPictureActive(singleID:active: true)`. This must happen before the transition, per `docs/api.md`.
- `didStop` and `failedToStartWithError` → `false`.
- `restoreUserInterfaceForPictureInPictureStop` → `completionHandler(true)`.

`isPossible` follows KVO-free polling of `isPictureInPicturePossible` on rebuild and state changes. `PlayerView` owns it as `@State`. `PlayerControls` gains the PiP button in the top row, after the AirPlay slot that Task 3 fills, labeled from `PlayerPiPButtonState`. `Info.plist` gets `<key>UIBackgroundModes</key><array><string>audio</string></array>`.

- [ ] **Step 6: Run the tests and confirm they pass, with no regressions**

Run: `swift test --package-path SpotterKit`
Run: `scripts/test.sh`
Expected: package and hosted PASS. If the owner mirror reports exit 149, the counts must still show 0 failures.

Run: `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh`
Expected: exit 0 with unchanged TV counts.

- [ ] **Step 7: Commit**

```bash
git add SpotterKit Spotter SpotterTests AGENTS.md
git commit -m "feat: keep the single player running in Picture in Picture with a Now Playing card"
```

---

### Task 3: AirPlay entry and exit

**Files:**
- Modify: `SpotterKit/Sources/Playback/PlaybackController.swift`, `Spotter/Features/Player/PlayerView.swift`, `PlayerControls.swift`
- Create: `Spotter/Features/Player/AirPlayRoutePicker.swift`, `AirPlayNoticePresentation.swift`, `PlayerAirPlayNotice.swift`, `SceneCaptureProbe.swift`
- Test: `SpotterKit/Tests/PlaybackTests/PlaybackControllerAirPlayTests.swift`, `SpotterTests/AirPlayNoticePresentationTests.swift`

**Interfaces:**
- Consumes (Task 1): `airPlay: PlaybackAirPlayState`, plus the driver's `setAirPlayReceiverShowsVideo` and `setScreenMirrored`.
- Produces:
  - `PlaybackController.showVideoOnReceiver()`: calls the driver only while `airPlay.pictureCanMoveToReceiver`.
  - `PlaybackController.setScreenMirrored(_ mirrored: Bool)`: stored and re-applied on every new engine.
  - `struct AirPlayNoticePresentation: Equatable { let message: String; let actionTitle: String?; static func make(_ state: PlaybackAirPlayState) -> AirPlayNoticePresentation? }`
  - `struct AirPlayRoutePicker: UIViewRepresentable` wraps `AVRoutePickerView` with `prioritizesVideoDevices = true`, white tint and the system label.
  - `struct SceneCaptureProbe: UIViewRepresentable { let onChange: (Bool) -> Void }` reports `traitCollection.sceneCaptureState == .active` via `registerForTraitChanges([UITraitSceneCaptureState.self])`. A screen recording also reads as captured, which the engine documents. Accepted: while recording, the stays-local notice is hidden.

- [ ] **Step 1: Write the failing tests**

```swift
// PlaybackControllerAirPlayTests.swift
@Test func airPlayStateFollowsEvents()                    // emit .airPlay(.init(pictureStaysLocal: true, pictureCanMoveToReceiver: false)) → controller.airPlay equal
@Test func showOnTVCallsReceiverOnlyWhileMovable()        // canMove false: showVideoOnReceiver() → no "receiverVideo=" in log; canMove true → exactly one "receiverVideo=true"
@Test func screenMirroredIsReappliedOnNewEngine()         // setScreenMirrored(true); stop; start → engine 2 log has "mirrored=true" before "load-enter"

// AirPlayNoticePresentationTests.swift
@Test func noNoticeWhilePictureMoves()                    // make(.none) == nil; make(.init(false, true)) == nil
@Test func noticeWithoutActionWhenCodecCannotMove()       // make(.init(true, false)) == .init(message: "AirPlay is playing sound only. The picture stays on this device.", actionTitle: nil)
@Test func noticeWithShowOnTVWhileMovable()               // make(.init(true, true))?.actionTitle == "Show on TV", same message
```

- [ ] **Step 2: Run them and confirm they fail**

Run: `swift test --package-path SpotterKit --filter PlaybackControllerAirPlayTests` and `xcodebuild test … -only-testing:SpotterTests/AirPlayNoticePresentationTests`
Expected: FAIL.

- [ ] **Step 3: Implement the controller commands, presentation and views**

`PlayerAirPlayNotice` is an inline capsule above the bottom row. It is visible whether or not the chrome is, and does not fade. It holds the message and a bordered "Show on TV" button that calls `controller.showVideoOnReceiver()`. On appear it posts `AccessibilityNotification.Announcement(message)` (live region, not an alert). `AirPlayRoutePicker` goes first in the top-row trailing group, then PiP, Stream information and Add to Multiview. A zero-size `SceneCaptureProbe` in `PlayerView` feeds `controller.setScreenMirrored`. Add no custom AirPlay audio/video toggle and no route logic.

- [ ] **Step 4: Run the tests, confirm they pass, then build**

Run: `swift test --package-path SpotterKit` then `xcodebuild -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build`
Expected: PASS, BUILD SUCCEEDED.

- [ ] **Step 5: Commit**

```bash
git add SpotterKit Spotter SpotterTests AGENTS.md
git commit -m "feat: add the AirPlay route picker and the picture-stays-local notice with Show on TV"
```

---

### Task 4: Subtitle and audio pickers, native handoff and system caption requests

**Files:**
- Create: `SpotterKit/Sources/Playback/PlaybackTrackLabel.swift`, `PlaybackCaptionMatching.swift`, `PlaybackSubtitleTimeline.swift`, `Spotter/Features/Player/PlayerTrackPickerRow.swift`, `PlayerTrackPickerRows.swift`, `PlayerTrackPicker.swift`, `PlayerSubtitleOverlay.swift`
- Modify: `SpotterKit/Sources/Playback/PlaybackController.swift`, `Spotter/Features/Player/PlayerView.swift`, `PlayerControls.swift`
- Test: `SpotterKit/Tests/PlaybackTests/PlaybackTrackLabelTests.swift`, `PlaybackCaptionMatchingTests.swift`, `PlaybackSubtitleTimelineTests.swift`, `PlaybackControllerTrackSelectionTests.swift`, `SpotterTests/PlayerTrackPickerRowsTests.swift`

**Interfaces:**
- Consumes (Task 1): track state, `isNativeSubtitleReady`, `mediaFacts.route`, `.systemCaptionRequest`, `currentSubtitleLines()`. From Task 2: `isPictureInPictureActive`.
- Produces:
  - `enum PlaybackTrackKind { case audio, subtitle }`
  - `enum PlaybackTrackLabel { static func text(for track: PlaybackTrack, kind: PlaybackTrackKind, position: Int, locale: Locale) -> String }`. `position` is 1-based.
  - `enum PlaybackCaptionMatching { static func subtitleID(for language: String?, in tracks: [PlaybackTrack]) -> Int? }`
  - `enum PlaybackSubtitleTimeline { static func visible(_ lines: [PlaybackSubtitleLine], at time: Double) -> [PlaybackSubtitleLine] }`
  - `PlaybackController.selectSubtitle(id: Int?)` and `selectAudio(id: Int)`. Unknown ids are ignored. Selection is published immediately. The latest pick is remembered as `(id, language)`.
  - `PlaybackController.canSelectAudio: Bool` (`mediaFacts.route != .remoteBypass`)
  - `PlaybackController.showsSubtitleOverlay: Bool` (a subtitle is selected, the route is not `.remoteBypass`, the track is not natively rendered and PiP is inactive)
  - `PlaybackController.subtitleLines() -> [PlaybackSubtitleLine]` (`PlaybackSubtitleTimeline.visible` over the driver's lines)
  - `struct PlayerTrackPickerRow: Identifiable, Equatable { let id: Int?; let title: String; let isSelected: Bool }` (nil id = Off)
  - `enum PlayerTrackPickerRows { static func subtitles(_ tracks: [PlaybackTrack], selected: Int?, locale: Locale) -> [PlayerTrackPickerRow]; static func audio(_ tracks: [PlaybackTrack], selected: Int?, locale: Locale) -> [PlayerTrackPickerRow] }`

Label rule (exact). Parts are joined with `" · "`.
- Language: the display name from `Locale.LanguageCode(raw).identifier(.alpha2)` through `locale.localizedString(forLanguageCode:)`. Omit it when the code is nil or unresolvable.
- Audio parts: language, then the channels text (1 "Mono", 2 "Stereo", 6 "5.1", 8 "7.1", 0 omitted, else "\(n) channels"), then the codec.
- Subtitle parts: language, "Forced" if `isForced`, "SDH" if `isHearingImpaired`, then the codec, but the codec only when the language is missing.
- An untagged subtitle is `"Track \(position) · \(codec)"`.
- If nothing remains, the label is `"Track \(position)"`.

- [ ] **Step 1: Write the failing tests**

```swift
// PlaybackTrackLabelTests.swift (locale: Locale(identifier: "en_US"))
@Test func taggedAudioShowsLanguageChannelsCodec()      // eng, 6, "eac3" → "English · 5.1 · eac3"
@Test func untaggedAudioFallsBackToChannelsAndCodec()   // nil, 2, "ac3" → "Stereo · ac3"
@Test func untaggedSubtitleFallsBackToCodec()           // nil, codec "subrip", position 2 → "Track 2 · subrip"
@Test func flagsAppendForcedAndSDH()                    // eng forced → "English · Forced"; eng SDH → "English · SDH"
@Test func unusableCodecIsOmitted()                     // audio nil lang, 2 ch, codec nil → "Stereo"; nil, 0, nil, position 1 → "Track 1"
@Test func threeAndTwoLetterCodesAgree()                // "eng" and "en" → "English"; "zz9" (unresolvable) treated as untagged

// PlaybackCaptionMatchingTests.swift
@Test func matchesSystemLanguageAcrossCodeLengths()     // "en" vs [fra id 1, eng id 2] → 2
@Test func prefersUnforcedTrack()                       // [eng forced id 1, eng id 2] → 2
@Test func nilLanguagePicksFirstUnforced()              // nil vs [fra forced 1, eng 2] → 2
@Test func noMatchSelectsNothing()                      // "de" vs [fra, eng] → nil

// PlaybackSubtitleTimelineTests.swift
@Test func showsCuesCoveringTime()      // lines 0–2, 1–3, 5–6 at 1.5 → ids [0-2 line, 1-3 line]
@Test func endIsExclusive()             // line 0–2 at 2.0 → []
@Test func ordersByStart()              // unordered input → sorted by start, then id

// PlaybackControllerTrackSelectionTests.swift
@Test func selectSubtitleCallsDriverAndOffClears()      // tracks [3 eng]; selectSubtitle(id: 3) → "subtitle=3", selectedSubtitleID == 3; selectSubtitle(id: nil) → "subtitle=off"
@Test func unknownTrackIDIsIgnored()                    // selectSubtitle(id: 99) → no "subtitle=" entry
@Test func audioSelectionKeepsVolumeAndEngine()         // setVolume(0); selectAudio(id: 2) → "audio=2", volume == 0, stopCount == 0, loadCount == 1
@Test func remoteBypassMakesAudioListInformational()    // mediaFacts.route .remoteBypass → canSelectAudio == false; selectAudio(id:) → no "audio=" entry
@Test func onlySystemCaptionRequestAutoSelects()        // tracks arrive (eng isDefault) → no "subtitle="; emit .systemCaptionRequest(language: "en") → "subtitle=<eng id>"
@Test func pipMirrorsOverlayPickToNativeDefaultOnceReady() // selectSubtitle(3); setPictureInPictureActive(true) → "nativeRendering=true", no "nativeMirror=on";
                                                       // emit .nativeSubtitleReady(true) → "nativeMirror=on" exactly once; setPictureInPictureActive(false) → "nativeRendering=false"
@Test func subtitleOffDuringPiPDeselectsNative()       // PiP + mirrored; selectSubtitle(id: nil) → "nativeMirror=off"
@Test func overlayHiddenDuringPiPAndForNativeTracks()  // showsSubtitleOverlay false while PiP; false for an isNativelyRendered selection
@Test func recoveryReloadReappliesPickWhenSameTrackExists() // select 3 (eng); transient → engine 2; emit tracks [3 eng] → engine 2 log "subtitle=3";
                                                       // variant: tracks [5 fra] → no call, selectedSubtitleID == nil
@Test func rapidPicksLastWins()                         // selectSubtitle 3, 4, nil without settle → last driver entry "subtitle=off", selectedSubtitleID == nil;
                                                       // a late .subtitleTracks(selectedID: 4) from the engine does not override the user's nil

// PlayerTrackPickerRowsTests.swift (hosted)
@Test func subtitleRowsStartWithOff()   // first row (id: nil, title: "Off", isSelected: true) when selected == nil
@Test func audioRowsHaveNoOff()         // no nil-id row
@Test func selectedRowIsMarked()        // exactly one isSelected, the selected id
```

- [ ] **Step 2: Run them and confirm they fail**

Run: `swift test --package-path SpotterKit --filter 'PlaybackTrackLabelTests|PlaybackCaptionMatchingTests|PlaybackSubtitleTimelineTests|PlaybackControllerTrackSelectionTests'` and `xcodebuild test … -only-testing:SpotterTests/PlayerTrackPickerRowsTests`
Expected: FAIL.

- [ ] **Step 3: Implement the pure helpers and controller selection**

Native handoff:
- PiP changes call `setNativeSubtitleRendering(isPictureInPictureActive)`.
- While PiP is active with a subtitle selected, `setNativeSubtitleMirror(true)` is sent once, after `isNativeSubtitleReady`.
- Off sends `setNativeSubtitleMirror(false)`.

The remembered pick is re-applied on the first track list of a new engine when `id` and `language` both match. Otherwise the remembered pick is cleared. An engine `selectedID` that differs from a pick made after that event was emitted is ignored until the engine confirms the pick. Keep a pending-pick token.

- [ ] **Step 4: Implement the views**

`PlayerControls` bottom row: Play/Pause, Mute, Subtitles (`captions.bubble`), Audio tracks (`waveform`). Fit/Fill comes in Task 5. Each picker button opens `PlayerTrackPicker`: a `NavigationStack { List }` with a medium detent like `StreamInfoView`. Rows are Buttons with a checkmark and `.accessibilityAddTraits(.isSelected)` on the selected one. Selecting a row dismisses the picker. Button values: Subtitles = the selected row's title or "Off". Audio = the selected title, or "Unknown" with no tracks. Hide a button when its list is empty (audio: also when `!canSelectAudio`). `PlayerSubtitleOverlay` uses `TimelineView(.periodic(from: .now, by: 0.1))` only while `showsSubtitleOverlay`. Text cues are white `.body` text on 60% black with rounded corners, bottom-centered above the bottom row. Image cues use `Image(decorative:scale:)` placed in their normalized `position` rect via `.position`/`.frame` (no GeometryReader; use `containerRelativeFrame`). It sets `.allowsHitTesting(false)` and `.accessibilityHidden(true)`.

- [ ] **Step 5: Run the tests and confirm they pass, then build**

Run: `swift test --package-path SpotterKit`, then the hosted suite, then the iOS build command.
Expected: PASS, BUILD SUCCEEDED.

- [ ] **Step 6: Commit**

```bash
git add SpotterKit Spotter SpotterTests AGENTS.md
git commit -m "feat: add subtitle and audio pickers with native rendition handoff and system caption requests"
```

---

### Task 5: Media info, Fit/Fill, VoiceOver/Dynamic Type, demos and evidence

**Files:**
- Modify: `SpotterKit/Sources/Playback/PlaybackController.swift`, `Spotter/Features/Player/StreamInfoRows.swift`, `StreamInfoView.swift`, `PlayerControls.swift`, `PlayerView.swift`, `Spotter/App/PlaybackDemoScenario.swift`, `Spotter/App/InitialPlaybackArgument.swift` (doc comment), `Spotter/Preview Content/PreviewPlaybackEngine.swift`, `PlaybackPreviewData.swift`, `Spotter/App/SpotterApp.swift` (demo seeding), `AGENTS.md`
- Create: `Spotter/Features/Player/PlayerControlLabels.swift`, `docs/superpowers/verification/2026-11-28-player-essentials.md`, `docs/screenshots/player-essentials/*`
- Test: `SpotterKit/Tests/PlaybackTests/PlaybackControllerGravityTests.swift`, `SpotterTests/StreamInfoRowsTests.swift` (extend), `SpotterTests/PlayerControlLabelsTests.swift`, `SpotterTests/InitialPlaybackArgumentTests.swift` (extend)

**Interfaces:**
- Consumes: `mediaFacts` (Task 1), the PiP/AirPlay/picker controls (Tasks 2–4) and the driver's `setVideoGravity`.
- Produces:
  - `PlaybackController.videoGravity: PlaybackVideoGravity` (`public private(set)`, default `.fit`) and `setVideoGravity(_:)`. Applied live, no reload, and re-applied to each new engine. Reset to `.fit` by user loads (`start`, Play after invalidation, `retry`, `tryNextStream`) but kept across recovery rungs. This is the plan's reading of the spec's "resets to Fit on each load" (see spec gaps).
  - `StreamInfoRows.values(for candidate: PlaybackCandidate, facts: PlaybackMediaFacts) -> [(label: String, value: String)]`. The existing `values(for:)` stays for tvOS.
  - `enum PlayerControlLabels { static func gravity(_ g: PlaybackVideoGravity) -> (title: String, value: String, systemImage: String) }`
  - `PlaybackDemoScenario` new cases `tracks` and `airplayLocal = "airplay-local"`

Row rules (exact):
- **Video:** `codec · W × H`, plus `" · PAR \(ratio, 2 decimals)"` when the PAR ≠ 1. Codec missing → `W × H`. Size missing → codec. Both missing → "Unknown".
- **Format:** both nil → "Unknown". Equal (or source nil) → the presented name. Different → `"\(presented) ← \(source)"`. Names: SDR, HDR10, HDR10+, Dolby Vision, HLG.
- **Audio:**
  - `.droppedNoPipeline` → "Video only (audio couldn't play)".
  - `.noAudioInSource` → "No audio".
  - Otherwise the label, or "Unknown".

- [ ] **Step 1: Write the failing tests**

```swift
// PlaybackControllerGravityTests.swift
@Test func gravityAppliesLiveWithoutReload()     // start; setVideoGravity(.fill) → "gravity=fill", loadCount == 1, stopCount == 0
@Test func userLoadsResetToFit()                 // .fill; tryNextStream() → videoGravity == .fit, engine 2 log "gravity=fit" before "load-enter"
@Test func recoveryRungKeepsFill()               // .fill; transient → engine 2 log "gravity=fill" before "load-enter", videoGravity == .fill

// StreamInfoRowsTests.swift (extend)
@Test func mediaRowsUseOnlyEngineFacts()         // h264, 1920×1080, PAR 1, sdr/sdr, "libavcodec AAC → CoreAudio", .decoded →
                                                 // labels == ["Channel","Source","Quality","Video","Format","Audio"]; Video "h264 · 1920 × 1080", Format "SDR", Audio "libavcodec AAC → CoreAudio"
@Test func unknownFactsReadUnknown()             // .unknown → Video/Format/Audio all "Unknown"
@Test func formatShowsPresentedFromSource()      // hdr10 ← dolbyVision → "HDR10 ← Dolby Vision"
@Test func nonSquarePixelsShowRatio()            // 1440×1080, 1.3333 → "h264 · 1440 × 1080 · PAR 1.33"
@Test func droppedAudioReadsVideoOnly()          // .droppedNoPipeline, label nil → "Video only (audio couldn't play)"
@Test func noAudioInSourceReadsNoAudio()         // .noAudioInSource → "No audio"
@Test func tvRowsUnchanged()                     // values(for:) == the three rows Channel/Source/Quality
@Test func rowsNeverCarryURLOrCredentials()      // candidate with streamURL "http://user:s3cret@host/live/user/s3cret/1.ts"; facts from the sanitizer fed hostile labels
                                                 // → no value contains "://", "s3cret", "@"

// PlayerControlLabelsTests.swift
@Test func fitOffersFill()    // gravity(.fit) == ("Fill screen", "Fit", "arrow.up.left.and.arrow.down.right")
@Test func fillOffersFit()    // gravity(.fill) == ("Fit to screen", "Fill", "arrow.down.right.and.arrow.up.left")

// InitialPlaybackArgumentTests.swift (extend)
@Test func parsesNewDemoScenarios()   // "tracks" → .tracks, "airplay-local" → .airplayLocal (DEBUG, with -SpotterDemoContent)
```

- [ ] **Step 2: Run them and confirm they fail**

Run: `swift test --package-path SpotterKit --filter PlaybackControllerGravityTests` and `xcodebuild test … -only-testing:SpotterTests/StreamInfoRowsTests -only-testing:SpotterTests/PlayerControlLabelsTests -only-testing:SpotterTests/InitialPlaybackArgumentTests`
Expected: FAIL.

- [ ] **Step 3: Implement gravity, rows, the Fit/Fill button and the accessibility caps**

`StreamInfoView(controller:)` passes `controller.mediaFacts`, so the rows update live while the sheet is open. The Fit/Fill button goes last in the bottom row. Each `PlayerControlButton` row applies `.dynamicTypeSize(...DynamicTypeSize.accessibility2)`. The channel title keeps `lineLimit(1)` with `.layoutPriority(-1)`. VoiceOver keeps the chrome visible (existing `showsControls`). Every new control has a title and value as specified in Tasks 2–5. The route picker keeps the system label.

- [ ] **Step 4: Implement the demo scenarios (DEBUG only)**

New `PreviewPlaybackEngine` behaviors:
- `.withTracks`: after load, emits `.subtitleTracks([eng subrip id 3, fra subrip id 4], selectedID: nil)`, `.audioTracks([eng 6ch eac3 id 1, nil 2ch ac3 id 2], selectedID: 1)` and `.mediaFacts(h264, 1920×1080, sdr/sdr, "libavcodec AC3 → CoreAudio", .decoded, .loopback)`.
- `.airPlayLocal`: emits `.airPlay(.init(pictureStaysLocal: true, pictureCanMoveToReceiver: true))`.

`PlaybackDemoScenario.tracks` / `.airplayLocal` select them. Everything stays in `#if DEBUG` / Preview Content.

- [ ] **Step 5: Run the full gates**

Run, in order:
1. `swift test --package-path SpotterKit`: PASS.
2. `scripts/test.sh`: package + hosted PASS, counts recorded.
3. `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh`: exit 0, TV counts equal to `main`.
4. `scripts/release-check.sh "$(mktemp -d)"`: 9 iOS + 6 tv PASS. The new scenarios are covered by the parser loop and the demo strings are absent.
5. `scripts/rules-check.sh`: 18 PASS + 1 INFO.

- [ ] **Step 6: Capture the evidence**

Use the agent simulator only, from a Debug build. Run `SPOTTER_APP=<Debug Spotter.app> scripts/agent-capture.sh docs/screenshots/player-essentials/<name>.png --wait 2 --describe <name>.json -- -SpotterDemoContent -SpotterPlaybackDemo <scenario>` for:
- `single` (controls row)
- `tracks` (rows; then the info sheet via `idb ui tap --match-key AXLabel "Stream information"`)
- `airplay-local` (notice + Show on TV)
- `tracks` again with `--content-size accessibility-extra-extra-extra-large`

Then run `python3 scripts/ax-audit.py --bounds --strict <json>` on each. Expected: clean. Also grep every `.json` for `://` and `@`. Expected: no match outside the system elements.

- [ ] **Step 7: Write the verification record and update AGENTS.md**

The record (`docs/superpowers/verification/2026-11-28-player-essentials.md`) separates three columns:
- **automated:** suites and counts, gate outputs, captures.
- **owner:** real PiP background playback on a device, the lock-screen card and its buttons, AirPlay to a real Apple TV plus "Show on TV" rejoin, captions surviving PiP, the App Review audio-mode justification.
- **gap:** see the spec gaps below.

AGENTS.md gets a Status row "Player essentials (Scope A)", Decision log entries (policy injection, demand split, Fit/Fill reset reading, sanitizer allowlist, PiP-lost-on-fresh-engine) and Gotchas (string Now Playing keys pinned by a hosted test, `canStartPictureInPictureAutomaticallyFromInline`, `SceneCaptureProbe` counting recording as captured).

- [ ] **Step 8: Commit**

```bash
git add SpotterKit Spotter SpotterTests docs AGENTS.md
git commit -m "feat: add media info rows, Fit/Fill, accessible player controls and player-essentials evidence"
```

---

## Spec gaps (recorded for the owner; the plan's default is in brackets)

1. **PiP across a fresh engine.** Recovery full reloads create a new `AetherEngine`, so an active PiP window cannot carry over; only `retryLiveSourceRecovery` keeps the same engine. [Default: PiP ends and the background suspend path runs (Review Focus 1). No retry is kept alive in the background.]
2. **Native default ordinal vs the overlay pick.** `$nativeSubtitleDefaultOrdinal` is resolved from `nativeSubtitlePreferredLanguages`, which the spec leaves empty. With several renditions, the PiP caption may show a different language than the overlay pick. [Default: follow the spec. Owner check in the record. A fix would set the preferred language at load, which needs a reload.]
3. **"Resets to Fit on each load"** is ambiguous for recovery rungs. [Default: user loads reset; recovery keeps the viewer's choice.]
4. **Screen recording vs mirroring.** The engine notes that `sceneCaptureState` cannot tell them apart. [Default: treat captured as mirrored, so the stays-local notice is hidden while recording.]
5. **Track selection across a full reload** is not addressed by the spec. [Default: re-apply on an id + language match (Review Focus 4).]
