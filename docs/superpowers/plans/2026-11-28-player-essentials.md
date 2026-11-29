# Player Essentials (Scope A, iOS single player) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the iOS full-screen player Picture in Picture that keeps playing in the background, a Now Playing card, AirPlay entry/exit, subtitle and audio-track pickers, a read-only quality/media-info readout and a Fit/Fill toggle. Live-only playback, Multiview and tvOS stay unchanged. Captions in PiP/AirPlay are delivered only where the engine's native-rendition contract can show the viewer's pick truthfully (owner decision **OD1** below).

**Architecture:** `SpotterKit/Playback` gains data-only seam types and new `PlaybackEngineDriving` commands/events with no-op defaults, so every existing conformer compiles. `AetherPlaybackEngine` bridges the engine's facts, sanitized at the boundary, into epoch-gated events. `PlaybackController` reduces them into `@Observable` state. Everything new is gated on `PlaybackSessionPolicy.pictureInPicture`, which only the iOS coordinator's single player gets. Tiles and the tvOS single keep `.standard`, which reproduces today's load options, engine settings and driver calls exactly. The coordinator stays the single authority for demand, transport intent and background eligibility. Only the app layer touches AVKit/UIKit.

**Tech Stack:** Swift 6.4 (Swift 6 mode, strict concurrency), SwiftUI, Observation, AVFoundation (kit: player-layer and external-playback facts only), AVKit/UIKit (app only), AetherEngine 7.70.0 (`docs/api.md` + `docs/formats.md` only), Swift Testing.

**Spec:** `docs/superpowers/specs/2026-11-28-player-essentials-design.md` (approved 2026-11-28; owner calls: Now Playing ON, `UIBackgroundModes = audio`, inline "Show on TV", codec/channels fallback for untagged tracks).

**Status:** APPROVED by the owner 2026-11-28 for subagent-driven execution. OD1–OD3 answered below.

## Owner decisions (answered 2026-11-28; the plan builds the chosen option, nothing here silently changes the spec)

**Answers:** OD1 = Option A. OD2 = spec as written (recovery resets to Fit; no spec amendment). OD3 = default accepted (recording reads as mirroring, documented limitation, not a TV-reached pass).

- **OD1, captions in PiP/AirPlay (blocks Task 5 Step 4).** Engine docs (`formats.md` › Routing scope) say live sources get **no** native subtitle renditions, and software-path sessions get none either. `api.md` says a programmatic legible selection renders only when it is the `DEFAULT=YES` rendition (`$nativeSubtitleDefaultOrdinal`), which is resolved from `nativeSubtitlePreferredLanguages`. The spec keeps that list empty. So for Spotter's live streams the spec goal "subtitle picker that survives PiP/AirPlay via native renditions" is probably unreachable, and where renditions exist, an arbitrary pick may not be the default. **Default (A):** hand captions to AVKit only when a rendition exists **and** the default rendition's language equals the pick's language. Otherwise keep native rendering off and tell the viewer plainly ("Subtitles don't show in Picture in Picture or on a TV for this stream."). A wrong-language caption is never shown. **Alternative (B, spec amendment):** set `nativeSubtitlePreferredLanguages = [pick language]` on the *next* full load only, so later loads agree. **Changes the goal:** yes, under A the goal narrows to "captions follow the pick where the engine can show it; otherwise the viewer is told". **OWNER DECISION: Option A** (captions handed to AVKit only when a native rendition exists AND the default rendition's language matches the viewer's pick; otherwise the viewer is told, never a wrong-language caption). Record it in AGENTS.md before Task 5 Step 4.
- **OD2, Fit/Fill across recovery.** The spec says "resets to Fit on each load" (twice). A recovery rung that creates a fresh engine and calls `load` *is* a load. **The plan follows the spec:** every full load (user or recovery) resets to Fit. Fill survives only a retained retry (`retryLiveSourceRecovery`, no load) and the engine's own internal reloads ("Show on TV", subtitle/audio switches), which are not Spotter loads. If the owner wants recovery to keep Fill, that is a **spec amendment** and must be recorded as such, not slipped in. **OWNER DECISION: spec as written** — Fit resets on every full load, recovery included; no spec amendment taken.
- **OD3, screen recording.** `sceneCaptureState == .active` cannot tell a mirror from a recording (engine docs). Reading "captured" as "mirrored" hides the stays-local notice during a recording, so a recording viewer who is also on AirPlay sees no notice (a false negative). **Default:** accept it and record it as a known limitation in the verification record. It is not counted as a passing check. The owner may instead ask that a recording never feed `setScreenMirrored` (then a real mirror shows a spurious notice). **OWNER DECISION: default accepted** — screen recording reads as mirroring, the stays-local notice is hidden while recording, documented as a limitation, not counted as a TV-reached pass.

## Global constraints

- Hard rules 1–7 hold. No Rivulet code. AetherEngine from docs only: product `AetherEngine`, pin 7.70.0 / `3cfe848`, no `Examples/` and no patches. No new dependencies. Nothing leaves the device. Secrets stay in Keychain. No DVR/seek/EPG. `PlaybackLoadOptions.live` keeps `isLive = true`, `dvrWindowSeconds = nil` and `.fastZap`.
- **Privacy at every new surface.** No URL, header, credential or raw error text reaches the screen, an accessibility value, Now Playing or a log. Engine strings pass a *positive* grammar at the adapter (Task 1). Untrusted display names (`channel.name`, `game.name`) pass `PlaybackDisplayText.safe(_:)` before Now Playing. Track `name` never crosses the seam.
- `SpotterKit/Sources` imports no UIKit, AVKit or MediaPlayer, and contains no `#if os(`. Shared app files gain no `#if os(` either: `PlaybackCoordinator`, `PlaybackRuntime`, `StreamInfoRows`, `PlaybackDemoScenario`, `InitialPlaybackArgument`, `Preview Content/PreviewPlaybackRuntime.swift`, `PreviewPlaybackEngine.swift`, `PlaybackPreviewData.swift` and `SpotterTests/FakePlaybackEngine.swift` (all in the TV exception set `…0104` or shared with `SpotterTVTests`). `rules-check.sh` stays 18 PASS + 1 INFO.
- **Policy scope (finding 6).** `.pictureInPicture` is set only on the iOS coordinator's single controller (`singlePolicy`, injected by `SpotterApp`). Under `.standard`, every one of these is exactly today's: `prepareNativeSubtitles = false`, engine background/Now Playing settings, no `setNowPlayingInfo`, no interceptor, no `claimNowPlaying`, no `systemCaptionRequest` answer, no native-rendering call. The TV app, tiles and transferred tiles are always `.standard`.
- Unchanged for every engine: `rendererAudioSessionActivationEnabled = false`, `deactivatesAudioSessionOnStop = false`, `maximumSubtitleOffsetSeconds = 0`, `preferredSubtitleLanguages = []`, `nativeSubtitlePreferredLanguages = []` (OD1-A).
- New iOS-only app files live in `Spotter/Features/Player/` and stay out of the TV exception set. `AVPictureInPictureSystemController.swift` is the only new app file importing `AetherEngine` (for `SoftwarePiPSource`). Use `@Observable` + `@MainActor`, one type per file, no GCD, no `AnyView`, no `GeometryReader`, `Task.sleep(for:)` only. Guard no-op writes.
- Fullscreen stays the existing `fullScreenCover(item:)` with the ID-captured `PlayerPresentation`. No view touches an engine. `PlaybackLogPrivacy` still runs before every load.
- `Spotter/Info.plist` gains `UIBackgroundModes = [audio]`. `PrivacyInfo.xcprivacy` is unchanged.
- DEBUG flags compile out. `release-check.sh` stays 9 iOS + 6 tv PASS.
- **Hosted test command (finding 11).** Every hosted run in this plan is written out in full with the literal agent destination, a fresh result bundle and suite-level filters. Each run must report a **nonzero** executed count equal to the number of `@Test` functions listed for those suites (parameterized tests count each argument). A run that executes 0 tests is a failure.
- Commit after each task, conventional message. Record decisions and gotchas in AGENTS.md in the same commit.

## Review Focus

Each item names its owning test(s).

1. **PiP source dies during background recovery.** A transient failure releases the engine, so the PiP layer dies. The controller must report source loss *synchronously inside `releaseEngine()`*, before any await. The coordinator must then decide, still synchronously, that a backgrounded single without PiP is ineligible and suspend it, before any replacement engine is created. Expected: through the whole recovery window (1+2+4+8 s delays plus the 45 s motion budget) the factory count and every load count stay unchanged, demand is cleared, and nothing restarts in the background. A retained retry on the *same* engine keeps PiP. Owner: Task 2 `backgroundRecoveryNeverBuildsAReplacementEngine`, `retainedRetryKeepsPictureInPictureOnSameEngine`, `nextDuringActivePictureInPictureEndsItAndLoadsInForeground`.
2. **Native PiP never enables.** `nativePlayerLayer` is not published, and possibility changes without any status change. Expected: the adapter reports source *identity* changes (nil → native, native → software, any replacement). `PlayerPiPController` observes possibility for the system controller's lifetime and fences every delegate callback by controller identity. Owner: Task 3 `nilToNativeSourceBecomesPossibleWithoutStatusChange`, `staleDidStopFromReplacedControllerIsIgnored`, `exitStaysEnabledWhileActiveEvenIfNotPossible`; Task 1 `PlaybackPictureSourceTrackerTests`.
3. **Transport bypasses.** Lock screen/Control Center commands arrive via the interceptor. PiP-window play/pause drives the engine directly: AVKit sets the native player's rate, and the software delegate calls engine transport. Expected: both routes end in `PlaybackCoordinator.handleRemote(singleID:command:)`, so `wantsToPlay`, the button, audio demand and teardown agree. Pause → play while still backgrounded keeps the same engine and source, and reactivates audio before `play()`. Owner: Task 3 `remoteRouteTable` tests, `pauseThenPlayWhileBackgroundedReusesEngineAfterAudio`, adapter `interceptorMapsEveryCommandAndConsumes`.
4. **Who draws captions.** Local, PiP, wireless external video, and PiP → AirPlay overlap, plus handback. Expected: one ownership resolver; the native request is held while *either* PiP or external video holds; handback only when both end; OD1-A gating. Owner: Task 5 `PlaybackSubtitleOwnershipTests`, `nativeHandoffWaitsForRenditionReadiness`, `pipToAirPlayOverlapKeepsNativeUntilBothEnd`.
5. **Track restoration and rapid picks.** Expected: a remembered pick is scoped to the same candidate, waits for an authoritative list, and resolves to applied / rejected / superseded. Pending picks need an engine acknowledgement or expire. Owner: Task 5 `PlaybackTrackMemoryTests`, `rapidPicksWithLateEventsKeepLastPick`, `nextToUnrelatedChannelReusingIDNeverRestores`.
6. **Hostile metadata.** Expected: hostile language, codec and decoder labels and credential-bearing channel names never reach Now Playing, picker rows, AX values or media rows. Owner: Task 1 `PlaybackFactSanitizerTests`, `PlaybackDisplayTextTests`, `hostileMetadataNeverReachesAnySurface` (Task 6).
7. **Policy leakage.** Expected: `.standard` engines (tiles, TV single) get today's exact options and calls. Owner: Task 1 `standardLoadOptionsMatchToday`; Task 2 `policyScopeAcrossSingleTilesAndTransfer`; TV `TVPlaybackPolicyTests`.

---

## File structure

**`SpotterKit/Sources/Playback/Engine/`** (new, data only)
- `PlaybackTrack.swift` (+ `sanitized(...)` factory), `PlaybackTrackKind.swift`
- `PlaybackMediaFacts.swift`, `PlaybackVideoFormat.swift`, `PlaybackAudioDelivery.swift`, `PlaybackVideoRoute.swift`
- `PlaybackAirPlayState.swift`, `PlaybackNativeRendition.swift`
- `PlaybackPictureSource.swift`, `PlaybackPictureSourceTracker.swift`
- `PlaybackSessionPolicy.swift`, `PlaybackEngineConfiguration.swift`
- `PlaybackNowPlayingIdentity.swift`, `PlaybackNowPlayingInfo.swift`, `PlaybackDisplayText.swift`
- `PlaybackRemoteCommand.swift`, `PlaybackRemoteCommandMapping.swift`
- `PlaybackVideoGravity.swift`, `PlaybackSubtitleLine.swift`, `PlaybackSubtitleFrame.swift`, `PlaybackFactSanitizer.swift`
- Modify: `PlaybackEngineDriving.swift` (requirements + defaults in the same file), `PlaybackEngineEvent.swift`, `PlaybackLoadOptions.swift`, `AetherPlaybackEngine.swift`

**`SpotterKit/Sources/Playback/`**
- New: `PlaybackTrackLabel.swift`, `PlaybackCaptionMatching.swift`, `PlaybackSubtitleTimeline.swift`, `PlaybackTrackMemory.swift`, `PlaybackSubtitleOwnership.swift`, `PlaybackTransportReconciler.swift`
- Modify: `PlaybackController.swift`

**`Spotter/`**
- Modify: `App/Playback/PlaybackCoordinator.swift`, `App/SpotterApp.swift`, `Info.plist`, `App/PlaybackDemoScenario.swift`, `App/InitialPlaybackArgument.swift` (doc comment)
- Modify: `Features/Player/PlayerView.swift`, `PlayerControls.swift`, `StreamInfoRows.swift`, `StreamInfoView.swift`
- New in `Features/Player/`: `PlayerPiPController.swift`, `PlayerPiPSystemControlling.swift`, `AVPictureInPictureSystemController.swift`, `PlayerPiPButtonState.swift`, `AirPlayRoutePicker.swift`, `AirPlayNoticePresentation.swift`, `PlayerAirPlayNotice.swift`, `SceneCaptureProbe.swift`, `SceneCaptureMapping.swift`, `PlayerTrackPickerRow.swift`, `PlayerTrackPickerRows.swift`, `PlayerTrackPicker.swift`, `PlayerSubtitleOverlay.swift`, `PlayerControlLabels.swift`
- DEBUG: `Preview Content/PreviewPlaybackEngine.swift` (behaviors), `Preview Content/PreviewPlaybackRuntime.swift` (the exhaustive `switch scenario` in `PlaybackCoordinator.preview(scenario:)` gains the new cases), `Preview Content/PlaybackPreviewData.swift`

**Tests:** `SpotterKit/Tests/PlaybackTests/` (new suites; `FakePlaybackEngine.swift` and `ManualPlaybackClock.swift` extended), `SpotterTests/` (new suites; shared `FakePlaybackEngine.swift` extended), `SpotterTVTests/TVPlaybackPolicyTests.swift`.

**Public construction (finding 9).** Every new seam struct (`PlaybackTrack`, `PlaybackMediaFacts`, `PlaybackAirPlayState`, `PlaybackNativeRendition`, `PlaybackSubtitleLine`, `PlaybackSubtitleFrame`, `PlaybackNowPlayingIdentity`) has a `public` memberwise init and `public` stored properties, so hosted fixtures and `PreviewPlaybackEngine` can build them.

---

### Task 1: Media seam, positive sanitizers and per-policy engine/load configuration

**Files:** Create the `Engine/` files above. Modify `PlaybackEngineDriving.swift`, `PlaybackEngineEvent.swift`, `PlaybackLoadOptions.swift`, `AetherPlaybackEngine.swift`, `PlaybackController.swift`, `SpotterKit/Tests/PlaybackTests/FakePlaybackEngine.swift`. Test: `PlaybackFactSanitizerTests.swift`, `PlaybackDisplayTextTests.swift`, `PlaybackEngineConfigurationTests.swift`, `PlaybackLoadOptionsTests.swift` (extend), `PlaybackPictureSourceTrackerTests.swift`, `PlaybackRemoteCommandMappingTests.swift`, `AetherPlaybackEngineSeamTests.swift`, `PlaybackControllerMediaStateTests.swift`.

**Interfaces (produced; `public`, `Sendable` unless noted; `PlaybackPictureSourceTracker` and `PlaybackRemoteCommandMapping` are adapter-only, internal to the Playback module):**
- `struct PlaybackTrack: Equatable, Identifiable { let id: Int; let language: String?; let codec: String?; let channels: Int; let isDefault, isForced, isHearingImpaired, isNativelyRendered: Bool }`, plus `static func sanitized(id:rawLanguage:rawCodec:channels:isDefault:isForced:isHearingImpaired:isNativelyRendered:) -> PlaybackTrack`. Language passes `PlaybackFactSanitizer.languageTag`, codec passes `.codec`, and a negative `channels` becomes 0.
- `enum PlaybackTrackKind { case audio, subtitle }`
- `enum PlaybackVideoFormat { sdr, hdr10, hdr10Plus, dolbyVision, hlg }`; `enum PlaybackAudioDelivery { none, noAudioInSource, streamCopy, bridged, decoded, droppedNoPipeline, playerManaged }`; `enum PlaybackVideoRoute { none, remoteBypass, loopback, software, audio }`
- `struct PlaybackMediaFacts: Equatable { videoCodec: String?; codedWidth, codedHeight: Int?; pixelAspectRatio: Double; presentedFormat, sourceFormat: PlaybackVideoFormat?; audioDecoderLabel: String?; audioDelivery; route; static let unknown }`. A dimension of 0 becomes nil. A PAR that is ≤ 0 or non-finite becomes 1.
- `struct PlaybackAirPlayState: Equatable { pictureStaysLocal, pictureCanMoveToReceiver: Bool; static let none }`
- `struct PlaybackNativeRendition: Equatable { ordinal: Int; language: String? }`. The language is sanitized; `displayName` is never carried.
- `enum PlaybackPictureSource` (not Sendable): `.playerLayer(AVPlayerLayer)` / `.sampleBuffer(SoftwarePiPSource)`, with `var identity: ObjectIdentifier`.
- `struct PlaybackPictureSourceTracker` (adapter-only, internal) `{ mutating func update(native: AnyObject?, software: AnyObject?) -> Bool }`. It prefers native and returns true only when the chosen object's identity (or nil-ness) changed.
- `enum PlaybackSessionPolicy: Equatable { case standard, pictureInPicture }`
- `struct PlaybackEngineConfiguration: Equatable { backgroundPlaybackEnabled: Bool; backgroundTeardownGraceSeconds: Double; ownsNowPlaying: Bool; rendererAudioSessionActivationEnabled, deactivatesAudioSessionOnStop: Bool; maximumSubtitleOffsetSeconds: Double; static func make(for: PlaybackSessionPolicy) -> Self }`
- `PlaybackLoadOptions.live(policy: PlaybackSessionPolicy) -> PlaybackLoadOptions`. `.live` stays, equal to `.live(policy: .standard)`. Only `.pictureInPicture` sets `prepareNativeSubtitles = true`, and `eagerNativeSubtitleReaders` stays false.
- `enum PlaybackDisplayText { static func safe(_ raw: String?) -> String? }`. It trims, then rejects empty, > 120 characters, control characters and any of `://`, `@`, `?`, `=`, `%`, `\`, `www.`, plus any token that parses as `URL` with a scheme or host.
- `struct PlaybackNowPlayingIdentity: Equatable { title: String; subtitle: String?; static func make(for: PlaybackRequest) -> Self }`. The title is the safe game name, else the safe channel name, else `"Live stream"`. The subtitle is the safe channel name only when a game title was used, else nil.
- `enum PlaybackNowPlayingInfo { static func dictionary(for: PlaybackNowPlayingIdentity) -> [String: String] }`. Its keys are `"title"` and `"artist"` (artist = subtitle ?? `"Spotter"`). The hosted test pins them to `MPMediaItemPropertyTitle`/`Artist` (Task 3).
- `enum PlaybackRemoteCommand: Equatable { case play, pause, togglePlayPause, unsupported }`; `enum PlaybackRemoteCommandMapping { static func map(_ command: NowPlayingRemoteCommand) -> PlaybackRemoteCommand }` (adapter-only, internal; lives in the adapter module, imports AetherEngine)
- `enum PlaybackVideoGravity: Equatable { case fit, fill }`
- `struct PlaybackSubtitleLine: Identifiable { id: Int; start, end: Double; content: Content; enum Content { case text(String); case image(CGImage, position: CGRect) } }` (not Sendable)
- `struct PlaybackSubtitleFrame { lines: [PlaybackSubtitleLine]; sourceTime: Double?; followsPicture: Bool; static let empty }`
- `enum PlaybackFactSanitizer`:
  - `codec(_:) -> String?`: lowercase, `^[a-z0-9_]{1,16}$`.
  - `languageTag(_:) -> String?`: `^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8}){0,2}$`, else nil.
  - `decoderLabel(_:) -> String?`, the **positive grammar**. After trimming, the label must be 1–64 characters drawn only from `[A-Za-z0-9 +().→-]`. Every word, split on whitespace, `→`, `+`, `(` and `)`, must be in `decoderVocabulary` or in the known-codec set (case-insensitive). No shape-based allowance exists, so a token like `s3cret` is rejected. `decoderVocabulary` = `stream-copy, stream, copy, bridge, bridged, decoded, decoder, libavcodec, coreaudio, audiotoolbox, passthrough, atmos, joc, avplayer, native, software, hardware`. Known codecs = `aac, ac3, eac3, truehd, mlp, flac, opus, mp2, mp3, dts, dtshd, pcm, alac, vorbis`. Adding a word is a reviewed code change.
  - `audioFallback(_ delivery: PlaybackAudioDelivery) -> String`: `.streamCopy` "Stream copy", `.bridged` "Bridged", `.decoded` "Decoded", `.playerManaged` "Player managed", otherwise "Unknown".
- New `PlaybackEngineEvent` cases:
  - `.subtitleTracks([PlaybackTrack], selectedID: Int?)`
  - `.audioTracks([PlaybackTrack], selectedID: Int?)`
  - `.mediaFacts(PlaybackMediaFacts)`
  - `.airPlay(PlaybackAirPlayState)`
  - `.externalVideo(Bool)`
  - `.pictureSourceChanged`
  - `.nativeSubtitles(renditions: [PlaybackNativeRendition], defaultOrdinal: Int?, ready: Bool)`
  - `.systemCaptionRequest(language: String?)`
  - `.remoteCommand(PlaybackRemoteCommand)`
- New `PlaybackEngineDriving` requirements (defaults are no-op/neutral):
  - `applySessionPolicy(_:identity:)`
  - `pictureSource: PlaybackPictureSource? { get }` (nil)
  - `setPictureInPictureActive(_:)`
  - `needsForegroundVideoRestore: Bool { get }` (false)
  - `claimNowPlaying()`
  - `selectSubtitleTrack(id: Int?)` (nil → `clearSubtitle()`)
  - `selectAudioTrack(id:)`
  - `setNativeSubtitleRendering(_:)`
  - `setAirPlayReceiverShowsVideo(_:)`
  - `setScreenMirrored(_:)`
  - `setVideoGravity(_:)`
  - `currentSubtitleFrame() -> PlaybackSubtitleFrame` (`.empty`)
- `PlaybackController` state (`public private(set)`, guarded):
  - `subtitleTracks`, `audioTracks`, `selectedSubtitleID`, `selectedAudioID`
  - `mediaFacts`, `airPlay`, `isExternalVideoActive`
  - `nativeRenditions`, `nativeDefaultOrdinal`, `isNativeSubtitleReady`
  - `pictureSourceRevision: Int`
- `PlaybackController` inputs:
  - `public var pictureSource: PlaybackPictureSource? { get }`
  - `@ObservationIgnored public var sessionPolicy: PlaybackSessionPolicy = .standard`

**Adapter rules (Step 4):**
- `configure(_:)` applies `PlaybackEngineConfiguration.make(for: policy)`, with all four `owns…NowPlaying…` flags taken from `ownsNowPlaying`. Only when `ownsNowPlaying` is true does it also call `setNowPlayingInfo(PlaybackNowPlayingInfo.dictionary(for: identity))` and install the interceptor.
- The interceptor is `{ cmd in emit(.remoteCommand(PlaybackRemoteCommandMapping.map(cmd))); return true }`. Every command is consumed, and skip/seek/next/previous map to `.unsupported`.
- `load` uses `PlaybackLoadOptions.live(policy:)`.
- `systemCaptionRequest` is subscribed once per engine lifetime before `load` (engine contract), but the event is emitted only under `.pictureInPicture`.
- Sinks run through `bridge.handle(engineEvent:epoch:)` with `.removeDuplicates()`:
  - `$subtitleTracks`+`$activeSubtitleTrackIndex` → `.subtitleTracks`
  - `$audioTracks`+`$activeAudioTrackIndex` → `.audioTracks`
  - `$sourceVideoCodecName`/`$videoFormat`/`$sourceVideoFormat`/`$activeAudioDecoder`/`$audioDelivery`/`$videoRoute` plus the one-shot `sourceVideoWidth/Height/PixelAspectRatio` → `.mediaFacts`
  - `$airPlayPictureStaysLocal`+`$airPlayPictureCanMoveToReceiver` → `.airPlay`
  - `$currentAVPlayer` → KVO on `isExternalPlaybackActive` (re-bound per player, invalidated on stop) → `.externalVideo`
  - `$nativeSubtitleTracks`+`$nativeSubtitleDefaultOrdinal`+`$nativeSubtitleRenditionAvailable` → `.nativeSubtitles`
  - `$softwarePiPSource`, `$currentAVPlayer`, `$videoRoute` and the state sink each call `tracker.update(native: nativePlayerLayer, software: softwarePiPSource)` and emit `.pictureSourceChanged` when it returns true. `nativePlayerLayer` is not published, so it is re-read on each of these.
- Every `TrackInfo` becomes `PlaybackTrack.sanitized(...)`, and `name` is dropped. `currentSubtitleFrame()` maps `subtitleCues` (rich text flattened) together with `clock.sourceTime` and `clock.sourceTimeFollowsPicture`.

- [x] **Step 1: Write the failing tests**

```swift
// PlaybackFactSanitizerTests
@Test func codecKeepsLibavcodecSpelling()            // "h264", "HEVC"→"hevc", "pcm_s16le"
@Test(arguments: ["", "h264?token=x", "http://a", "a b", String(repeating: "a", count: 17), nil as String?])
func codecRejectsAnythingElse(raw: String?)
@Test(arguments: ["Stream-copy (EAC3+JOC Atmos)", "TrueHD → FLAC bridge", "libavcodec AC3 → CoreAudio"])
func decoderLabelKeepsVocabulary(raw: String)        // == raw
@Test(arguments: ["Authorization: Bearer secret", "Bearer abc123", "libavcodec s3cret", "AAC abc123", "token abc", "http://h/x", "user@host", "a?b", "k=v",
                  "a%20b", "a/b", "line\nbreak", "  ", "libavcodec " + String(repeating: "a", count: 60), "secret"])
func decoderLabelRejectsAnythingOutsideGrammar(raw: String)   // == nil
@Test func audioFallbackNamesDeliveryOnly()          // .decoded → "Decoded", .none → "Unknown"
@Test(arguments: ["eng", "en", "pt-BR", "zh-Hant"]) func languageTagKeepsBCP47(raw: String)
@Test(arguments: ["http://x", "eng\nx", "e@g", "english language", "123", ""]) func languageTagRejects(raw: String)
@Test func sanitizedTrackDropsHostileFields()        // rawLanguage "eng\nhttp://u:p@h", rawCodec "Authorization: Bearer x", channels -2
                                                     // → language nil, codec nil, channels 0

// PlaybackDisplayTextTests
@Test(arguments: ["Lakers @ Celtics", "http://u:p@h/live/1.ts", "ESPN?token=1", "rtmp://x", "www.x.tv", "a\u{0}b",
                  String(repeating: "a", count: 121)]) func unsafeNamesAreRejected(raw: String)   // "Lakers @ Celtics" too: `@` is never safe
@Test func ordinaryNamesPass()                       // "ESPN FHD", "Lakers vs Celtics", "TSN 1" unchanged
@Test func identityFallsBackWhenChannelNameIsACredentialURL() // channel.name "http://user:s3cret@h/1.ts", game nil → title "Live stream", subtitle nil;
                                                     // game "Lakers vs Celtics" → title game, subtitle nil
@Test func nowPlayingDictionaryHasOnlySafeValues()   // dictionary(for:) values never contain "://", "@", "s3cret"; keys == ["artist","title"]

// PlaybackEngineConfigurationTests
@Test func standardPolicyKeepsTodaysForegroundOnlySettings()  // false, 0, !ownsNowPlaying, false, false, 0
@Test func pictureInPicturePolicyEnablesBackgroundAndNowPlaying() // true, 15, ownsNowPlaying, false, false, 0

// PlaybackLoadOptionsTests (extend; existing liveOptionsPolicy is UNCHANGED: prepareNativeSubtitles stays false)
@Test func standardLoadOptionsMatchToday()           // .live(policy: .standard) == .live
@Test func pictureInPictureLoadOptionsPrepareNativeSubtitlesLazily() // prepareNativeSubtitles, !eagerNativeSubtitleReaders, both language lists empty,
                                                     // isLive, dvrWindowSeconds nil, .fastZap

// PlaybackPictureSourceTrackerTests
@Test func nilToNativeIsAChange()                    // update(nil,nil)==false; update(layerA,nil)==true
@Test func sameNativeObjectIsNotAChange()            // update(layerA,nil) twice → second false
@Test func replacementAndRouteSwitchAreChanges()     // layerA→layerB true; layerB→(nil, swA) true; (nil, swA)→(nil,nil) true

// PlaybackRemoteCommandMappingTests (every documented NowPlayingRemoteCommand case)
@Test func playPauseToggleMap()                      // .play/.pause/.toggle → .play/.pause/.togglePlayPause
@Test func everythingElseIsUnsupported()             // skip, change position, next, previous → .unsupported

// AetherPlaybackEngineSeamTests (@testable; real adapter, no load)
@Test func standardConfigureLeavesEngineAsToday()    // applySessionPolicy(.standard); configure → surfaceEngine flags as today,
                                                     // nowPlayingCommandInterceptor == nil, loadOptions() == .live
@Test func pictureInPictureConfigureOwnsNowPlaying() // applySessionPolicy(.pictureInPicture); configure → backgroundPlaybackEnabled, grace 15,
                                                     // four owns flags true, interceptor installed, loadOptions().prepareNativeSubtitles
@Test func interceptorMapsEveryCommandAndConsumes()  // for each documented command: interceptor returns true; emitted .remoteCommand == mapping
@Test func systemCaptionRequestIsDroppedUnderStandard() // send through engine.systemCaptionRequest under .standard → no event; under .pip → one event

// PlaybackControllerMediaStateTests (@MainActor; FakeEngineFactory + settle())
@Test func trackEventsPublishListsAndSelection()
@Test func staleAttemptEventsAreDropped()
@Test func fullLoadResetsTrackFactsAirPlayAndNativeState()
@Test func equalEventsDoNotRepublish()
@Test func pictureSourceChangedBumpsRevision()
@Test func sessionPolicyIsAppliedBeforeEveryLoad()   // "policy=pictureInPicture" before "load-enter" on start and on a recovery rung's engine
@Test func defaultPolicyIsStandard()                 // new controller → "policy=standard"
```

The Kit `FakePlaybackEngine` logs `"policy=…"`, `"pip=Bool"`, `"claim"`, `"subtitle=id|off"`, `"audio=id"`, `"nativeRendering=Bool"`, `"receiverVideo=Bool"`, `"mirrored=Bool"`, `"gravity=fit|fill"`, `"play"`, `"pause"`. It exposes `var needsForegroundVideoRestore`, `var pictureSource` and `var subtitleFrame`. The adapter gets `internal func loadOptions() -> PlaybackLoadOptions` for the seam tests.

- [x] **Step 2: Run and confirm failure**

Run: `swift test --package-path SpotterKit --filter 'PlaybackFactSanitizerTests|PlaybackDisplayTextTests|PlaybackEngineConfigurationTests|PlaybackLoadOptionsTests|PlaybackPictureSourceTrackerTests|PlaybackRemoteCommandMappingTests|AetherPlaybackEngineSeamTests|PlaybackControllerMediaStateTests'`
Expected: compile failure (types missing).

- [x] **Step 3: Implement seam types, sanitizers, display text, tracker, mapping, configuration and load options**

- [x] **Step 4: Wire the adapter** per the adapter rules above.

- [x] **Step 5: Reduce the events in `PlaybackController`.** `installEngine` calls `applySessionPolicy(sessionPolicy, identity: .make(for: request))` before `load`. `releaseEngine()` clears all media state. `.remoteCommand` and the PiP/track reactions are added in Tasks 2–5. For now `.remoteCommand` is dropped.

- [x] **Step 6: Confirm pass, no regressions**

Run: `swift test --package-path SpotterKit` → all PASS (count = previous + new; record both).
Run: `scripts/rules-check.sh` → 18 PASS + 1 INFO.

- [x] **Step 7: Commit**: `git add SpotterKit AGENTS.md && git commit -m "feat: add player media seam, positive sanitizers and per-policy engine configuration"`

---

### Task 2: PiP lifecycle gate (controller + coordinator, fakes only)

This task proves the background/recovery contract without any AVKit or transport code. It has its own failing → passing integration suite.

**Files:** Modify `PlaybackController.swift`, `Spotter/App/Playback/PlaybackCoordinator.swift`, `Spotter/App/SpotterApp.swift`, `SpotterTests/FakePlaybackEngine.swift`, `SpotterTests/PlaybackAppFixtures.swift` (env option `singlePolicy`, `clock: ManualPlaybackClock`). Test: `SpotterKit/Tests/PlaybackTests/PlaybackControllerPiPTests.swift`, `SpotterTests/PlayerPiPLifecycleTests.swift`, `SpotterTVTests/TVPlaybackPolicyTests.swift`.

**Interfaces:**
- `PlaybackController`:
  - `isPictureInPictureActive: Bool` (`public private(set)`)
  - `public func setPictureInPictureActive(_:)`. It is forwarded to the driver and re-applied at install.
  - `@ObservationIgnored public var onPictureInPictureSourceLost: (@MainActor () -> Void)?`
  - `@ObservationIgnored public var replacementGate: (@MainActor () -> Bool)?`
  - `public func restoreAfterBackgroundIfNeeded() -> Bool`
- **Source-loss rule:** `releaseEngine()` first detaches and stops the old engine as today (`observedDriver = nil`, `onEvent = nil`, `stop()`). Then, if `isPictureInPictureActive` is set, it clears the flag and calls `onPictureInPictureSourceLost` **synchronously, still inside `releaseEngine()` and before any await**. Detaching first makes a re-entrant `suspend()` from the callback safe. `.pictureSourceChanged` (or a nil `pictureSource`) on the *same* engine does the same. A retained retry calls neither.
- **No recovery after an owner suspension:** if the callback suspended the controller (`sessionInvalidated && status == .paused`), `handleTransient()` returns without `startRecovery`. The replacement fence below is the backstop for any rung already sleeping.
- **Replacement fence:** `installEngine` consults `replacementGate?() ?? true` *before* `engineFactory`. On false it runs the `ownerSuspend` path (cancel recovery, `sessionInvalidated = true`, `status = .paused`) and returns nil, so no engine is created. `freshLoadRung` treats nil as `.cancelled`.
- `PlaybackCoordinator`:
  - `init(runtime:multiview:controllerFactory:requiresValidation:singlePolicy: PlaybackSessionPolicy = .standard)`
  - `setPictureInPictureActive(singleID:active:)`. A stale ID is ignored.
  - `private var singleEligible: Bool { isForegroundEligible || (backgrounded && interruption == .none && singlePlayer?.isPictureInPictureActive == true) }`. It replaces `isForegroundEligible` only in the single branch of `syncEngines`, the single clause of `wantsPlayback`, `finishUserStart` and the single's `replacementGate`, which is `{ [weak self] in self?.isForegroundEligible ?? false }`: only a *foreground* single may build a replacement engine. Multiview, transfers and reservations keep `isForegroundEligible`.
  - Source lost → `syncEngines()` synchronously (inside the callback). A backgrounded single is now ineligible and is suspended before the recovery task's next await resumes.
  - Demand: `runtime.setDemand(keepsScreenAwake: !backgrounded, needsAudio: true)`. When `audioReady` and only `keepsScreenAwake` changed, re-issue it under the existing generation guard.
  - `applyContext(.active)` after a background calls `singlePlayer?.restoreAfterBackgroundIfNeeded()` before the resume branch.
  - `play` sets `controller.sessionPolicy = singlePolicy`, `onPictureInPictureSourceLost` and `replacementGate`. Transfer origins are stopped as today. Tile controllers never pass this path.
- `SpotterApp` passes `singlePolicy: .pictureInPicture` in both production constructions. `SpotterTVApp` is unchanged, and `tv-app-wiring` stays PASS.

- [x] **Step 1: Write the failing tests**

```swift
// PlaybackControllerPiPTests (package; ManualPlaybackClock)
@Test func pictureInPictureFlagReachesDriverAndIsReappliedAtInstall()
@Test func releaseReportsSourceLossSynchronously()     // pip true; emit transient; assert with NO settle: callback count == 1, fake.stopCount == 1,
                                                       // isPictureInPictureActive false
@Test func ownerSuspendInCallbackStartsNoRecovery()    // callback calls controller.suspend() → clock.pendingSleeps == 0, status .paused, factory count 1
@Test func replacementGateFalseCreatesNoEngine()       // gate false; transient; clock.advance through 1+2+4+8+45 s → factory.engines.count == 1,
                                                       // status .paused, wantsToPlay true (session invalidated), no "load-enter" after the first
@Test func retainedRetryKeepsPictureInPicture()        // pip true; emit .liveSourceReset; fake.retryAccepts = true; advance 1 s; emit .status(.playing)
                                                       // → same engine, loadCount 1, isPictureInPictureActive true, no source-loss callback
@Test func restoreAfterBackgroundReleasesEngineAndRequiresExplicitPlay()
@Test func restoreIsNoOpWhenVideoRetained()

// PlayerPiPLifecycleTests (hosted; PlaybackEnv(singlePolicy: .pictureInPicture, clock:))
@Test func pipActiveKeepsSingleEngineAndAudioAcrossBackground()   // stopCount 0, clearCount unchanged, demands.last == (false, true)
@Test func withoutPiPBackgroundStillSuspendsAndClears()
@Test func pipEndingInBackgroundFallsBackToSuspend()
@Test func pausedInPiPDropsAudioDemandButKeepsEngineForGrace()     // stopCount 0, calls.last == "clear"
@Test func interruptionDuringPiPStillSuspends()
@Test func backgroundRecoveryNeverBuildsAReplacementEngine()       // background + PiP; emit transient; clock.advance(by: 60) in steps →
                                                                   // hub.engines.count == 1, every engine loadCount == 1, hub.liveCount == 0,
                                                                   // runtime.calls.last == "clear", single.isPictureInPictureActive == false,
                                                                   // single.wantsToPlay == true; context(.active) → no load until setPlaying(true)
@Test func retainedRetryKeepsPictureInPictureOnSameEngine()        // background + PiP; .liveSourceReset; retry accepted; advance → same engine,
                                                                   // demand held (no "clear"), isPictureInPictureActive true
@Test func nextDuringActivePictureInPictureEndsItAndLoadsInForeground() // foreground + PiP; tryNext(singleID:) → old engine stopped,
                                                                   // isPictureInPictureActive false, exactly one new engine loaded, demands.last == (true, true)
@Test func addToMultiviewDuringPictureInPictureEndsIt()            // foreground + PiP; addToMultiview(fromSingleID:) → single nil, tile policy "policy=standard"
@Test func foregroundReturnWithReleasedVideoShowsPlayAndDoesNotReload()
@Test func closingPlayerDuringPiPClearsDemandAndStopsEngine()
@Test func terminalFailureDuringBackgroundPiPClearsDemand()
@Test func pipFlagFromStaleSingleIDIsIgnored()
@Test func policyScopeAcrossSingleTilesAndTransfer()               // single: policies == ["policy=pictureInPicture"]; two tiles: "policy=standard";
                                                                   // a single transferred to a tile: the tile's engine "policy=standard";
                                                                   // no tile engine logs "claim", "nativeRendering=", "subtitle=", "pip="
@Test func defaultCoordinatorKeepsStandardSinglePolicy()

// SpotterTVTests/TVPlaybackPolicyTests (hosted tvOS; shared fakes)
@Test func tvSingleUsesStandardPolicyAndTodaysCalls()              // TV-constructed coordinator: single "policy=standard", no "claim"/"pip="/"nativeRendering="
```

The shared `FakePlaybackEngine` gains `lastAttemptID`, `emit(_:)`, `retryAccepts`, `pauseCount`, `playCount`, `claimCount`, `policies`, `pipLog` and `needsForegroundVideoRestore`. `FakeEngineHub` exposes `engines`. All of this is platform-neutral, so `shared-os-branches` stays PASS.

- [x] **Step 2: Run and confirm failure**

Run: `swift test --package-path SpotterKit --filter PlaybackControllerPiPTests`
Run: `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -resultBundlePath "$(mktemp -d)/t2.xcresult" -only-testing:SpotterTests/PlayerPiPLifecycleTests`
Expected: compile failure.

- [x] **Step 3: Implement the controller PiP flag, source-loss callback, replacement fence and restore**

- [x] **Step 4: Implement the coordinator's `singleEligible` split, source-loss reaction, demand split, policy injection and restore call**

- [x] **Step 5: Confirm pass**

Run: `swift test --package-path SpotterKit --filter PlaybackControllerPiPTests` → 7 executed, PASS.
Run: `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -resultBundlePath "$(mktemp -d)/t2.xcresult" -only-testing:SpotterTests/PlayerPiPLifecycleTests -only-testing:SpotterTests/PlaybackCoordinatorTests` → PlayerPiPLifecycleTests 15 executed, PASS, and PlaybackCoordinatorTests unchanged count, PASS.
Run: `swift test --package-path SpotterKit`, then `scripts/test.sh`. If the owner mirror reports exit 149, the counts must still show 0 failures.
Run: `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` → exit 0; TV unit = `main` + 1 function (`TVPlaybackPolicyTests`), UI unchanged.

- [x] **Step 6: Commit**: `git add SpotterKit Spotter SpotterTests SpotterTVTests AGENTS.md && git commit -m "feat: keep the single player eligible in background PiP and fence background recovery"`

---

### Task 3: Transport routes, Now Playing and the PiP system binding

**Files:** Modify `PlaybackController.swift`, `PlaybackCoordinator.swift`, `Info.plist`, `PlayerView.swift`, `PlayerControls.swift`. Create `Kit PlaybackTransportReconciler.swift`, `PlayerPiPController.swift`, `PlayerPiPSystemControlling.swift`, `AVPictureInPictureSystemController.swift`, `PlayerPiPButtonState.swift`. Test: `SpotterKit/Tests/PlaybackTests/PlaybackTransportReconcilerTests.swift`, `SpotterTests/PlayerTransportRouteTests.swift`, `SpotterTests/PlayerPiPControllerTests.swift`, `SpotterTests/PlayerPiPButtonStateTests.swift`, `SpotterTests/InfoPlistBackgroundModeTests.swift`.

**Route table (finding 3).** Every route ends in `PlaybackCoordinator.handleRemote(singleID:command:)`, which maps `.play` → `setPlaying(true)`, `.pause` → `setPlaying(false)`, `.togglePlayPause` → `setPlaying(!wantsToPlay)` and `.unsupported` → nothing.

| Route | Engine entry | Spotter path |
|---|---|---|
| Lock screen / Control Center | `nowPlayingCommandInterceptor` (consumes all) | adapter → `.remoteCommand` → controller `onRemoteCommand` → `handleRemote` |
| Native PiP window (AVKit sets the player's rate) | none (AVPlayer transport) | engine status → `PlaybackTransportReconciler` → `onRemoteCommand` → `handleRemote` |
| Software PiP window (`SoftwarePiPPlaybackDelegate`) | engine transport | same reconciler path |
| In-app Play/Pause button | none | `setPlaying(singleID:playing:)` directly (today) |

- `struct PlaybackTransportReconciler { mutating func expect(_ playing: Bool); mutating func observe(_ status: PlaybackStatus, wantsToPlay: Bool, pipActive: Bool) -> PlaybackRemoteCommand? }`. Before every driver `play()`/`pause()`, the controller records an expectation. While `pipActive`, an observed `.paused` when `wantsToPlay` and no pause was expected becomes `.pause`, and an observed `.playing` when `!wantsToPlay` and no play was expected becomes `.play`. Loading, buffering and reconnecting are never transport. An expectation is consumed by the first matching status. Outside PiP it returns nil, which is today's behavior.
- `PlaybackController`:
  - `@ObservationIgnored public var onRemoteCommand: (@MainActor (PlaybackRemoteCommand) -> Void)?`. It receives interceptor events and reconciler output. The controller itself never acts on them.
  - `public func claimNowPlaying()`. It is a no-op under `.standard`.
  - **PiP play without audio:** when `audioGate` says no and `isPictureInPictureActive` with an attached engine, `play()` records intent and keeps the engine (no `deferLoad`). `public func resumeTransport()` then calls `driver.play()` once the owner has audio.
- `PlaybackCoordinator.handleRemote(singleID:command:)`. `setPlaying(true)` for a PiP single runs `waitForAudio()` and then `single.resumeTransport()`, under `singleEligible`. It calls `claimNowPlaying()` when the single reaches `.playing` and on every return to `.active`, under `.pictureInPicture` only.
- `protocol PlayerPiPSystemControlling: AnyObject { var isPictureInPicturePossible: Bool { get }; var isPictureInPictureActive: Bool { get }; func start(); func stop(); var events: (@MainActor (PlayerPiPSystemEvent) -> Void)? { get set } }` with `enum PlayerPiPSystemEvent { possibleChanged(Bool), willStart, didStart, didStop, failedToStart, restoreUI(completion: @MainActor (Bool) -> Void) }`.
- `AVPictureInPictureSystemController`: real implementation. Its `init?(source: PlaybackPictureSource)` builds `AVPictureInPictureController(contentSource: .init(playerLayer:))` or calls `source.makePictureInPictureController()`. It holds an `NSKeyValueObservation` on `isPictureInPicturePossible` (`[.initial, .new]`) for its whole lifetime and sets `canStartPictureInPictureAutomaticallyFromInline = true`. It is its controller's delegate and forwards events. `invalidate()` drops the KVO and the delegate.
- `@MainActor @Observable final class PlayerPiPController` with `init(controller:coordinator:makeSystem: @escaping (PlaybackPictureSource) -> (any PlayerPiPSystemControlling)?)`, plus `isPossible`, `isActive`, `func sync()` (call on every `pictureSourceRevision` change), `toggle()` and `stop()`:
  - `sync()` compares `controller.pictureSource?.identity` with the built one. On change it stops and invalidates the old system controller (if active, it first reports inactive to the coordinator), then builds the new one.
  - **Identity fence:** each event closure captures the system controller's `ObjectIdentifier`, and events from a non-current controller are dropped.
  - `willStart` → `coordinator.setPictureInPictureActive(singleID:active: true)` (before the transition, per `docs/api.md`). `didStop` and `failedToStart` → false. `restoreUI` → completion(true).
- `PlayerPiPButtonState.make(isPossible:isActive:)`. Active → "Exit", `pip.exit`, **enabled regardless of `isPossible`**. Possible → "Enter", `pip.enter`, enabled. Otherwise "Unavailable", disabled. The title is always "Picture in Picture".
- `PlayerView` owns `@State var pip: PlayerPiPController`. `PlayerControls` places the PiP button after the AirPlay slot (Task 4). `Info.plist` gains `UIBackgroundModes = [audio]`.

- [x] **Step 1: Write the failing tests**

```swift
// PlaybackTransportReconcilerTests
@Test func expectedTransitionsAreNotCommands()        // expect(false); observe(.paused, wants: false, pip: true) == nil
@Test func unexpectedPauseInPiPIsPause()              // observe(.paused, wants: true, pip: true) == .pause
@Test func unexpectedPlayInPiPIsPlay()                // observe(.playing, wants: false, pip: true) == .play
@Test func bufferingIsNeverTransport()                // .loading/.buffering/.reconnecting → nil
@Test func outsidePiPNothingIsReconciled()            // pip false → nil

// PlayerTransportRouteTests (hosted, .pictureInPicture env)
@Test func lockScreenPauseRoutesThroughCoordinatorIntent()   // emit .remoteCommand(.pause) → wantsToPlay false, pauseCount 1, demand cleared
@Test func toggleUsesCurrentIntent()                         // .togglePlayPause twice → false then true
@Test func unsupportedCommandsAreConsumedAndInert()
@Test func pipWindowPauseViaEngineStatusRoutesThroughCoordinator() // PiP; emit .status(.paused) without a Spotter pause → wantsToPlay false,
                                                             // calls.last == "clear", button state shows Play
@Test func pipWindowPlayViaEngineStatusRoutesThroughCoordinator()
@Test func pauseThenPlayWhileBackgroundedReusesEngineAfterAudio() // background + PiP; .remoteCommand(.pause) → "clear"; runtime.gateActivation();
                                                             // .remoteCommand(.play) → no engine "play" yet; openGate; settle → same engine,
                                                             // loadCount 1, runtime "setDemand" precedes engine "play", wantsToPlay true
@Test func singleClaimsNowPlayingTilesAndStandardNever()     // pip single → claimCount ≥ 1; tiles and a .standard single → 0
@Test func claimOnReturnToActive()

// PlayerPiPControllerTests (hosted; FakePiPSystem)
@Test func nilToNativeSourceBecomesPossibleWithoutStatusChange() // fake.pictureSource nil → sync: no system; set .playerLayer, emit .pictureSourceChanged
                                                             // only; sync → built; fake system fires possibleChanged(true) → isPossible true
@Test func sameIdentityDoesNotRebuild()
@Test func replacementStopsOldFirstAndReportsInactive()      // active on A; source → B; sync → A.stop called, coordinator inactive, B built
@Test func staleDidStopFromReplacedControllerIsIgnored()     // build A, rebuild B, start B (willStart) → A fires didStop → single still PiP active
@Test func willStartSetsActiveBeforeTransition()             // coordinator flag true at willStart, before didStart
@Test func failedStartClearsActive()
@Test func exitStaysEnabledWhileActiveEvenIfNotPossible()    // active; possibleChanged(false) → button "Exit", enabled

// PlayerPiPButtonStateTests
@Test func unavailableIsDisabled(); @Test func inactiveOffersEnter(); @Test func activeOffersExitEvenWhenNotPossible()

// InfoPlistBackgroundModeTests
@Test func declaresAudioBackgroundModeOnly()
@Test func nowPlayingKeysMatchMediaPlayer()                  // MPMediaItemPropertyTitle == "title", MPMediaItemPropertyArtist == "artist"
```

- [x] **Step 2: Run and confirm failure**

Run: `swift test --package-path SpotterKit --filter PlaybackTransportReconcilerTests`
Run: `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -resultBundlePath "$(mktemp -d)/t3.xcresult" -only-testing:SpotterTests/PlayerTransportRouteTests -only-testing:SpotterTests/PlayerPiPControllerTests -only-testing:SpotterTests/PlayerPiPButtonStateTests -only-testing:SpotterTests/InfoPlistBackgroundModeTests`
Expected: compile failure.

- [x] **Step 3: Implement the reconciler, remote routing, PiP play-without-reload, `handleRemote` and claims**

- [x] **Step 4: Implement the system-controller protocol, the AVKit wrapper, `PlayerPiPController`, the button and the plist**

- [x] **Step 5: Confirm pass**

Run the Step 2 package command → 7 executed, PASS (actual). Run the Step 2 `xcodebuild` command → 23 executed (actual: transport 9 [plan 8 + the `ownPauseIsNotReportedBackAsAWindowCommand` echo test] + controller 9 [7 + 2 delivery tests from fix round 1] + button 3 + plist 2), PASS. Then run `swift test --package-path SpotterKit`, `scripts/test.sh` and `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` (TV counts as after Task 2).

- [x] **Step 6: Commit**: `git add SpotterKit Spotter SpotterTests AGENTS.md && git commit -m "feat: route PiP and lock-screen transport through the coordinator and bind PiP to both engine routes"`

---

### Task 4: AirPlay entry/exit and scene capture

**Files:** Modify `PlaybackController.swift`, `PlayerView.swift`, `PlayerControls.swift`. Create `AirPlayRoutePicker.swift`, `AirPlayNoticePresentation.swift`, `PlayerAirPlayNotice.swift`, `SceneCaptureProbe.swift`, `SceneCaptureMapping.swift`. Test: `SpotterKit/Tests/PlaybackTests/PlaybackControllerAirPlayTests.swift`, `SpotterTests/AirPlayNoticePresentationTests.swift`, `SpotterTests/SceneCaptureMappingTests.swift`.

**Interfaces:**
- `PlaybackController.showVideoOnReceiver()`. It calls the driver only while `airPlay.pictureCanMoveToReceiver`.
- `PlaybackController.setScreenMirrored(_:)`. The value is stored, applied immediately and re-applied before each `load`.
- `struct AirPlayNoticePresentation: Equatable { message: String; actionTitle: String?; static func make(_ state: PlaybackAirPlayState) -> Self? }`
- `enum SceneCaptureMapping { static func isMirrored(_ state: UISceneCaptureState) -> Bool }` (`.active` → true, per OD3).
- `SceneCaptureProbe: UIViewRepresentable { let onChange: (Bool) -> Void }`. It reports the **initial** state in `makeUIView`/`didMoveToWindow` and every transition via `registerForTraitChanges([UITraitSceneCaptureState.self])`. The record documents that a recording also reads as captured (OD3).
- `AirPlayRoutePicker` wraps `AVRoutePickerView` (`prioritizesVideoDevices = true`, white tint, system label). It is placed first in the top-row trailing group, followed by PiP, Stream information and Add to Multiview.
- `PlayerAirPlayNotice` is an inline capsule above the bottom row. It is visible regardless of chrome and posts `AccessibilityNotification.Announcement` on appear. "Show on TV" is a bordered button that calls `controller.showVideoOnReceiver()`.

- [x] **Step 1: Write the failing tests**

```swift
// PlaybackControllerAirPlayTests
@Test func airPlayStateFollowsEvents()
@Test func showOnTVCallsReceiverOnlyWhileMovable()
@Test func screenMirroredIsAppliedImmediatelyAndReappliedOnNewEngine() // setScreenMirrored(true) → "mirrored=true" on engine 1; stop; start → engine 2
                                                                       // "mirrored=true" before "load-enter"
@Test func initialMirroredStateBeforeFirstLoadIsApplied()              // setScreenMirrored(true) before start → first engine "mirrored=true" before "load-enter"
@Test func showOnTVKeepsGravityAndEngine()                             // .fill; showVideoOnReceiver() → same engine, no "gravity=fit" (engine-internal reload)

// AirPlayNoticePresentationTests
@Test func noNoticeWhilePictureMoves(); @Test func noticeWithoutActionWhenCodecCannotMove(); @Test func noticeWithShowOnTVWhileMovable()

// SceneCaptureMappingTests
@Test func activeReadsMirrored(); @Test func inactiveReadsNotMirrored()
```

- [ ] **Step 2: Run and confirm failure** _(NOT marked complete: the red step was skipped/not observed; see the verification record.)_

Run: `swift test --package-path SpotterKit --filter PlaybackControllerAirPlayTests`
Run: `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -resultBundlePath "$(mktemp -d)/t4.xcresult" -only-testing:SpotterTests/AirPlayNoticePresentationTests -only-testing:SpotterTests/SceneCaptureMappingTests`
Expected: FAIL / compile failure.

- [x] **Step 3: Implement the controller commands, presentation, mapping and views.** Add no custom AirPlay toggle and no route logic. (`showOnTVKeepsGravityAndEngine` needs Task 6's gravity. Until Task 6, write it against `"receiverVideo=true"` with the same engine and extend it there.)

- [x] **Step 4: Confirm pass**

Run the Step 2 package command → 5 executed, PASS. Run the Step 2 `xcodebuild` command → 5 executed, PASS. Then run `swift test --package-path SpotterKit` and `scripts/test.sh`.

- [x] **Step 5: Commit**: `git add SpotterKit Spotter SpotterTests AGENTS.md && git commit -m "feat: add the AirPlay route picker and the picture-stays-local notice with Show on TV"`

---

### Task 5: Track pickers, track memory, subtitle ownership and system caption requests

**Files:** Create Kit `PlaybackTrackLabel.swift`, `PlaybackCaptionMatching.swift`, `PlaybackSubtitleTimeline.swift`, `PlaybackTrackMemory.swift`, `PlaybackSubtitleOwnership.swift`, and app `PlayerTrackPickerRow.swift`, `PlayerTrackPickerRows.swift`, `PlayerTrackPicker.swift`, `PlayerSubtitleOverlay.swift`. Modify `PlaybackController.swift`, `PlayerView.swift`, `PlayerControls.swift`. Test: `PlaybackTrackLabelTests`, `PlaybackCaptionMatchingTests`, `PlaybackSubtitleTimelineTests`, `PlaybackTrackMemoryTests`, `PlaybackSubtitleOwnershipTests`, `PlaybackControllerTrackSelectionTests` (package), and `SpotterTests/PlayerTrackPickerRowsTests`.

**Interfaces:**
- `PlaybackTrackLabel.text(for:kind:position:locale:) -> String`. The rule: parts are joined by `" · "`. Language is `Locale.LanguageCode(tag).identifier(.alpha2)` → `locale.localizedString(forLanguageCode:)`, omitted when unresolvable. Audio = language, channels (1 Mono, 2 Stereo, 6 5.1, 8 7.1, 0 omitted, else "n channels"), codec. Subtitle = language, Forced, SDH, then the codec only when there is no language. An untagged subtitle is `"Track N · codec"`, and an empty result is `"Track N"`.
- `PlaybackCaptionMatching.subtitleID(for:in:) -> Int?`. It folds the language identity, prefers unforced, and takes the first unforced when the language is nil.
- `PlaybackSubtitleTimeline.visible(_ frame: PlaybackSubtitleFrame) -> [PlaybackSubtitleLine]` (finding 9). It returns `[]` when `sourceTime == nil` or `!followsPicture`. Otherwise it returns the lines with `start ≤ t < end`, sorted by `(start, id)`.
- `struct PlaybackTrackMemory` (pure, finding 7):
  - `enum Choice: Equatable { case off; case track(id: Int, language: String?, codec: String?, channels: Int) }`
  - `enum Resolution: Equatable { case waiting, applied(Int?), rejected, superseded }`
  - `mutating func remember(_ choice: Choice, kind: PlaybackTrackKind, candidate: ChannelID)`
  - `mutating func candidateChanged(to: ChannelID)`, which clears both kinds
  - `mutating func resolve(kind: PlaybackTrackKind, tracks: [PlaybackTrack], authoritative: Bool, candidate: ChannelID) -> (resolution: Resolution, apply: Choice?)`
  - A list is **authoritative** when it is non-empty, or when the attempt has reached `.playing` (an empty list after joining means "no tracks").
  - Resolution is `.waiting` until the list is authoritative. A match needs the same candidate, the same id **and** the same language. Audio also needs the same channels and codec. A match resolves to `.applied` with the matching id (or `.off`). Otherwise it is `.rejected`: memory is cleared and the engine's own selection is shown truthfully.
  - A new user pick resolves an unresolved memory as `.superseded`.
- **Pending picks:** `PlaybackController` keeps `pendingPick[kind] = (token, id?)`. Engine events whose `selectedID` ≠ pending are ignored. Pending is acknowledged when the engine reports the same `selectedID`, and it expires after `PlaybackTrackMemory.ackTimeout = .seconds(3)` (via `timing.sleep`) or on a new attempt. On expiry the controller adopts the engine's reported selection. Each new pick replaces the token.
- `enum PlaybackSubtitleOwnership: Equatable { case overlay, native, unavailableOffDevice, none }` with `static func resolve(selected: PlaybackTrack?, pipActive: Bool, externalVideo: Bool, route: PlaybackVideoRoute, renditions: [PlaybackNativeRendition], defaultOrdinal: Int?, ready: Bool) -> Self` (finding 4):
  - No selection → `.none`.
  - Not off-device (`!pipActive && !externalVideo`) → `.overlay`, unless the route is `.remoteBypass` or the track `isNativelyRendered`, which is `.none` (AVPlayer draws it).
  - Off-device, with a rendition at `defaultOrdinal` whose language equals the pick's (folded), and `ready` → `.native`.
  - Off-device otherwise → `.unavailableOffDevice` (OD1-A). An unready rendition stays `.unavailableOffDevice` until `ready`.
- `PlaybackController`:
  - `selectSubtitle(id: Int?)` / `selectAudio(id:)`. Unknown ids are ignored. The pick is published immediately and remembered for the current candidate.
  - `subtitleOwnership: PlaybackSubtitleOwnership` (derived).
  - `canSelectAudio: Bool` (`route != .remoteBypass`).
  - `subtitleFrame() -> PlaybackSubtitleFrame` (driver passthrough).
  - **Native request rule:** `hostNativeRequest = (ownership == .native)`. Send `setNativeSubtitleRendering(_:)` only when it changes, so it is held while PiP **or** external video holds. Leaving PiP while AirPlay external video is still on keeps it true, and handback (`false`) happens when both have ended or the pick becomes Off. Off while off-device sends `false` explicitly (a host call takes over the engine's own wireless request).
  - **Policy gate:** under `.standard` none of this runs. There are no `nativeRendering` calls, and `.systemCaptionRequest` never arrives (adapter gate).
  - `.systemCaptionRequest(language:)` → `PlaybackCaptionMatching` → `selectSubtitle(id:)`. This is the only automatic pick.
- `PlayerTrackPickerRow { id: Int?; title: String; isSelected: Bool; isEnabled: Bool }`, and `PlayerTrackPickerRows.subtitles(_:selected:locale:)` / `.audio(_:selected:canSelect:locale:)`. Subtitle rows start with Off. Audio has no Off row, and when `!canSelect` every row has `isEnabled == false` and the section footer reads "This stream's player chooses the audio track." (read-only list, as the spec says the list stays informational).
- Views: the bottom row gets Subtitles (`captions.bubble`) and Audio tracks (`waveform`). A button is hidden only when its list is empty. `PlayerTrackPicker` is a `NavigationStack { List }` with a medium detent. The selected row shows a checkmark and `.isSelected`. A disabled row is not a button. Selecting dismisses the picker. While `.unavailableOffDevice` the subtitle picker shows the OD1-A line as a footer. `PlayerSubtitleOverlay` runs `TimelineView(.periodic(from: .now, by: 0.1))` only while ownership is `.overlay`. It reads `controller.subtitleFrame()` through `PlaybackSubtitleTimeline.visible`, places image cues with `containerRelativeFrame` + `.position`, and sets `.allowsHitTesting(false)` and `.accessibilityHidden(true)`.

- [x] **Step 1: Write the failing tests**

```swift
// PlaybackTrackLabelTests (en_US): taggedAudio..., untaggedAudio..., untaggedSubtitle..., flagsAppendForcedAndSDH, unusableCodecIsOmitted,
//                                  threeAndTwoLetterCodesAgree, hostileSanitizedTrackLabelsAsUntagged (track from .sanitized with hostile raw fields → "Track 1")
// PlaybackCaptionMatchingTests: matchesAcrossCodeLengths, prefersUnforced, nilPicksFirstUnforced, noMatchSelectsNothing
// PlaybackSubtitleTimelineTests:
@Test func showsCuesCoveringSourceTime(); @Test func endIsExclusive(); @Test func ordersByStartThenID()
@Test func unknownSourceTimeShowsNothing(); @Test func timeNotFollowingPictureHolds()

// PlaybackTrackMemoryTests
@Test func emptyListWaitsThenPopulatedListApplies()       // remember eng id 3; resolve([], authoritative: false) == .waiting; resolve([3 eng], true) → .applied(3)
@Test func emptyListAfterPlayingIsAuthoritativeRejection() // resolve([], authoritative: true) == .rejected, memory cleared
@Test func subtitleMismatchRejects()                       // [3 fra] → .rejected
@Test func audioMatchNeedsLanguageChannelsAndCodec()       // [1 eng 6 eac3] applies; [1 eng 2 aac] rejects
@Test func rememberedOffAppliesOff()                       // remember .off → .applied(nil)
@Test func newPickSupersedesUnresolvedMemory()
@Test func candidateChangeClearsMemory()                   // candidateChanged(other) → resolve on same ids → nothing to apply

// PlaybackSubtitleOwnershipTests
@Test func localPickIsOverlay(); @Test func nativelyRenderedOrBypassIsNone()
@Test func pipWithMatchingDefaultReadyRenditionIsNative()
@Test func renditionNotReadyIsUnavailableUntilReady()
@Test func defaultOrdinalOtherLanguageIsUnavailableOffDevice()    // pick fra, default eng → .unavailableOffDevice
@Test func noRenditionsIsUnavailableOffDevice()                    // live source case
@Test func externalVideoAloneIsOffDevice()
@Test func offIsNone()

// PlaybackControllerTrackSelectionTests (.pictureInPicture unless noted; ManualPlaybackClock)
@Test func selectSubtitleCallsDriverAndOffClears(); @Test func unknownTrackIDIsIgnored()
@Test func audioSelectionKeepsVolumeAndEngine()
@Test func remoteBypassMakesAudioReadOnly()                        // canSelectAudio false; selectAudio → no "audio="
@Test func onlySystemCaptionRequestAutoSelects()
@Test func nativeHandoffWaitsForRenditionReadiness()               // pick eng; renditions [0 eng], default 0, ready false; PiP on → no "nativeRendering=true";
                                                                   // emit ready true → exactly one "nativeRendering=true"; PiP off → "nativeRendering=false"
@Test func nonDefaultPickNeverHandsOff()                           // pick fra; default eng; PiP → no "nativeRendering=true", ownership .unavailableOffDevice
@Test func pipToAirPlayOverlapKeepsNativeUntilBothEnd()            // PiP on → true; externalVideo true; PiP off → no "false"; externalVideo false → one "false"
@Test func offWhileOffDeviceSendsFalse()
@Test func standardPolicyNeverTouchesNativeRendering()             // .standard controller: PiP flag + external video + ready rendition → no "nativeRendering="
@Test func recoveryReloadReappliesSubtitlePickOnAuthoritativeList() // pick 3 eng; transient → engine 2 emits [] then [3 eng] → engine 2 "subtitle=3" exactly once, after the populated list
@Test func recoveryReloadRejectsMismatch()                         // engine 2 [5 fra] → no call, selectedSubtitleID == engine's selectedID (nil)
@Test func recoveryReloadReappliesAudioPick()                      // pick audio 2 (nil-lang 2ch ac3) → engine 2 [1 eng 6, 2 nil 2 ac3] → "audio=2"
@Test func rapidPicksWithLateEventsKeepLastPick()                  // select 3, 4, nil; engine emits selectedID 3 then 4 → selectedSubtitleID stays nil,
                                                                   // last driver call "subtitle=off"; engine emits nil → pending acked
@Test func rapidAudioPicksWithLateEventsKeepLastPick()
@Test func unacknowledgedPickExpiresToEngineTruth()                // pick 4; engine keeps reporting 3; advance 3 s → selectedSubtitleID == 3
@Test func nextToUnrelatedChannelReusingIDNeverRestores()          // pick 3 eng; tryNextStream → new candidate lists [3 eng] → no "subtitle=3", selection = engine's

// PlayerTrackPickerRowsTests (hosted)
@Test func subtitleRowsStartWithOff(); @Test func audioRowsHaveNoOff(); @Test func selectedRowIsMarked()
@Test func readOnlyAudioRowsAreDisabled()                          // canSelect false → every isEnabled false, rows still listed
@Test func rowTitlesNeverCarryHostileText()                        // tracks built with .sanitized from hostile raw fields → titles "Track 1", "Track 2"; no "://", "@", "Bearer"
```

- [x] **Step 2: Run and confirm failure**

Run: `swift test --package-path SpotterKit --filter 'PlaybackTrackLabelTests|PlaybackCaptionMatchingTests|PlaybackSubtitleTimelineTests|PlaybackTrackMemoryTests|PlaybackSubtitleOwnershipTests|PlaybackControllerTrackSelectionTests'`
Run: `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -resultBundlePath "$(mktemp -d)/t5.xcresult" -only-testing:SpotterTests/PlayerTrackPickerRowsTests`
Expected: compile failure.

- [x] **Step 3: Implement labels, matching, timeline, memory, pending picks and selection.**

- [x] **Step 4: Implement ownership and the native request rule.** This step requires OD1 to be answered: build A unless the owner chose B, and record the choice in AGENTS.md.

- [x] **Step 5: Implement the views.**

- [x] **Step 6: Confirm pass**

Run the Step 2 package command → every listed function executed, PASS. Run the Step 2 `xcodebuild` command → 5 executed, PASS. Then run `swift test --package-path SpotterKit`, `scripts/test.sh` and `xcodebuild -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' build`.

- [x] **Step 7: Commit**: `git add SpotterKit Spotter SpotterTests AGENTS.md && git commit -m "feat: add subtitle and audio pickers with scoped track memory and truthful off-device captions"`

---

### Task 6: Media info, Fit/Fill, accessibility, demos and evidence

**Files:** Modify `PlaybackController.swift`, `StreamInfoRows.swift`, `StreamInfoView.swift`, `PlayerControls.swift`, `PlayerView.swift`, `App/PlaybackDemoScenario.swift`, `App/InitialPlaybackArgument.swift` (doc comment), `Preview Content/PreviewPlaybackEngine.swift`, `Preview Content/PreviewPlaybackRuntime.swift` (the `switch scenario` in `preview(scenario:)`), `Preview Content/PlaybackPreviewData.swift`, `App/SpotterApp.swift` (demo seeding), `AGENTS.md`. Create `PlayerControlLabels.swift`, `docs/superpowers/verification/2026-11-28-player-essentials.md`, `docs/screenshots/player-essentials/*`. Test: `SpotterKit/Tests/PlaybackTests/PlaybackControllerGravityTests.swift`, `SpotterTests/StreamInfoRowsTests.swift` (extend), `SpotterTests/PlayerControlLabelsTests.swift`, `SpotterTests/InitialPlaybackArgumentTests.swift` (extend), `SpotterTests/PlayerPrivacySurfaceTests.swift`.

**Interfaces:**
- `PlaybackController.videoGravity` (default `.fit`) and `setVideoGravity(_:)`. It is applied live with no reload, and reset to `.fit` by **every full load** (`beginLoad` and `freshLoadRung` alike, so also Play after invalidation, a background resume, Retry and Next) (OD2). It is preserved across a retained retry and across engine-internal reloads (Show on TV, track switches).
- `StreamInfoRows.values(for candidate: PlaybackCandidate, facts: PlaybackMediaFacts, locale: Locale) -> [(label: String, value: String)]`. The existing `values(for:)` stays for tvOS.
- `PlayerControlLabels.gravity(_:) -> (title: String, value: String, systemImage: String)`
- `PlaybackDemoScenario`: new cases `tracks` and `airplayLocal = "airplay-local"`. `PreviewPlaybackRuntime.swift`'s exhaustive switch maps them to the new behaviors. On TV the same scenarios simply emit events the TV player ignores (shared file, no `#if os(`). `TVLaunchArgumentTests` must stay green: if it iterates `allCases`, extend its expectation in this task.

Row rules (exact):
- **Video:** `codec · W × H`, plus `" · PAR \(ratio.formatted(.number.precision(.fractionLength(2)).locale(locale)))"` when the PAR ≠ 1. Codec missing → `W × H`. Size missing → codec. Both missing → "Unknown".
- **Format:** both nil → "Unknown". Presented only, or equal → the presented name. Source known and presented unknown → `"Unknown ← \(source)"`. Different → `"\(presented) ← \(source)"`. Names: SDR, HDR10, HDR10+, Dolby Vision, HLG.
- **Audio:** `.droppedNoPipeline` → "Video only (audio couldn't play)". `.noAudioInSource` → "No audio". Otherwise the sanitized label, else `PlaybackFactSanitizer.audioFallback(delivery)`.

- [x] **Step 1: Write the failing tests**

```swift
// PlaybackControllerGravityTests
@Test func gravityAppliesLiveWithoutReload()
@Test func userLoadsResetToFit()                        // .fill; tryNextStream() → .fit, engine 2 "gravity=fit" before "load-enter"
@Test func recoveryFreshLoadResetsToFit()               // .fill; transient → engine 2 "gravity=fit" before "load-enter", videoGravity == .fit (OD2)
@Test func retainedRetryKeepsFill()                     // .fill; .liveSourceReset; retry accepted → same engine, videoGravity == .fill, no "gravity=fit"
@Test func backgroundResumeLoadResetsToFit()

// StreamInfoRowsTests (extend; locale en_US unless stated)
@Test func mediaRowsUseOnlyEngineFacts(); @Test func unknownFactsReadUnknown()
@Test func formatShowsPresentedFromSource()             // "HDR10 ← Dolby Vision"
@Test func partialFormatKnownSourceUnknownPresented()   // presented nil, source .dolbyVision → "Unknown ← Dolby Vision"
@Test func partialVideoFacts()                          // codec only → "h264"; size only → "1920 × 1080"
@Test func nonSquarePixelsShowRatioPerLocale()          // en_US "h264 · 1440 × 1080 · PAR 1.33"; de_DE "… PAR 1,33"
@Test func droppedAudioReadsVideoOnly(); @Test func noAudioInSourceReadsNoAudio()
@Test func rejectedDecoderLabelFallsBackToDelivery()    // label nil, .decoded → "Decoded"
@Test func tvRowsUnchanged()

// PlayerPrivacySurfaceTests (hosted)
@Test func hostileMetadataNeverReachesAnySurface()      // channel.name "http://user:s3cret@h/live/user/s3cret/1.ts", streamURL with credentials;
   // adapter-shaped inputs: PlaybackTrack.sanitized(rawLanguage: "eng\nhttp://u:s3cret@h", rawCodec: "Authorization: Bearer s3cret"),
   // decoderLabel("Authorization: Bearer s3cret") → facts; then assert none of "://", "s3cret", "@", "Bearer" appear in:
   // PlaybackNowPlayingInfo.dictionary(for: .make(for: request)) values, PlayerTrackPickerRows titles (both kinds),
   // PlayerPiPButtonState/PlayerControlLabels values, picker button values, StreamInfoRows.values(for:facts:locale:) values

// PlayerControlLabelsTests: fitOffersFill, fillOffersFit
// InitialPlaybackArgumentTests (extend): parsesNewDemoScenarios
```

- [ ] **Step 2: Run and confirm failure** _(NOT marked complete: the red step was skipped/not observed; see the verification record.)_

Run: `swift test --package-path SpotterKit --filter PlaybackControllerGravityTests`
Run: `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -resultBundlePath "$(mktemp -d)/t6.xcresult" -only-testing:SpotterTests/StreamInfoRowsTests -only-testing:SpotterTests/PlayerControlLabelsTests -only-testing:SpotterTests/InitialPlaybackArgumentTests -only-testing:SpotterTests/PlayerPrivacySurfaceTests`
Expected: FAIL / compile failure.

- [x] **Step 3: Implement gravity, rows, the Fit/Fill button and the accessibility caps.** `StreamInfoView` passes `controller.mediaFacts` and `.current` locale, so it updates live. Fit/Fill goes last in the bottom row. The control rows get `.dynamicTypeSize(...DynamicTypeSize.accessibility2)`. The title keeps `lineLimit(1)` + `.layoutPriority(-1)`. VoiceOver keeps the chrome visible (existing).

- [x] **Step 4: Implement the demo scenarios (DEBUG).** `PreviewPlaybackEngine.Behavior`:
  - `.withTracks` emits subtitles `[eng subrip 3, fra subrip 4]` (nil selected), audio `[eng 6ch eac3 1, nil 2ch ac3 2]` (selected 1), and facts h264 1920×1080 sdr/sdr, "libavcodec AC3 → CoreAudio", `.decoded`, `.loopback`. It answers `selectSubtitleTrack`/`selectAudioTrack` by re-emitting the list with the new `selectedID`, so pickers round-trip in demos.
  - `.airPlayLocal` emits `.airPlay(.init(pictureStaysLocal: true, pictureCanMoveToReceiver: true))`.

- [ ] **Step 5: Confirm pass and run the full gates** _(NOT marked complete: the TV unit leg exited 65 on the parked `TVRowEndFixtureTests` when first run; later runs passed.)_
1. The Step 2 package command → 5 executed, PASS. The Step 2 `xcodebuild` command → every listed function executed (StreamInfoRowsTests total = previous + 10), PASS.
2. `swift test --package-path SpotterKit`: PASS, count recorded.
3. `scripts/test.sh`: package + hosted PASS, counts recorded.
4. `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh`: exit 0. TV unit = `main` + 1 (Task 2), UI unchanged.
5. `scripts/release-check.sh "$(mktemp -d)"`: 9 iOS + 6 tv PASS, new scenario strings absent from Release.
6. `scripts/rules-check.sh`: 18 PASS + 1 INFO.

- [x] **Step 6: Capture UI evidence (agent simulator only, Debug build)** (finding 10). Base command: `SPOTTER_APP=<Debug Spotter.app> scripts/agent-capture.sh docs/screenshots/player-essentials/<name>.png --wait 2 --describe <name>.json -- -SpotterDemoContent -SpotterPlaybackDemo <scenario>`. For every interactive step below, first `idb ui describe-all --udid 0F9489BB-B851-4084-BD4B-AD441DFB84C5`, then **assert the expected controls exist before auditing**, then tap by AX label, then re-describe and verify:
  1. `single`: the controls row contains AirPlay (system label), "Picture in Picture", "Stream information", "Add to Multiview", "Play"/"Pause", "Mute", "Subtitles", "Audio tracks", "Fill screen".
  2. `tracks` subtitles: tap "Subtitles" → the rows are Off / English / French with Off selected → `ax-audit --bounds --strict` → tap "French" → the sheet dismisses → the "Subtitles" value is "French". Capture `subtitles-picker.png` and `subtitles-after.png`.
  3. `tracks` audio: tap "Audio tracks" → the rows are "English · 5.1 · eac3" (selected) and "Stereo · ac3" → audit → tap "Stereo · ac3" → the value is "Stereo · ac3". Capture `audio-picker.png` and `audio-after.png`.
  4. `tracks` info sheet: tap "Stream information" → rows Channel/Source/Quality/Video/Format/Audio with "h264 · 1920 × 1080", "SDR", "libavcodec AC3 → CoreAudio". Capture `info-sheet.png`.
  5. `airplay-local`: the notice text and the "Show on TV" button are present. Capture `airplay-local.png`.
  6. `tracks` with `--content-size accessibility-extra-extra-extra-large`: the control rows, both pickers and the info sheet each pass `ax-audit --bounds --strict`. Capture `controls-ax.png`, `subtitles-picker-ax.png`, `info-sheet-ax.png`.
  Grep every `.json` for `://`, `@`, `Bearer`: no match outside system elements. Restore the agent simulator (dark, `content_size large`, portrait).

- [x] **Step 7: Write the verification record and update AGENTS.md.** The record has three columns:
  - **Automated:** suites and executed counts, gate outputs, the captures above.
  - **Owner:** real PiP background playback on a device; the lock-screen card and its buttons; PiP-window play/pause on both routes; AirPlay to a real Apple TV plus the "Show on TV" rejoin; captions off-device on a real stream (expected per OD1: none for live); rotation (no `Simulator.app` here); a real receiver; the App Review audio-mode justification.
  - **Gap/limitation:** OD1 answer, OD2 reading, OD3 recording false negative (not counted as pass), no rotation capture, no real receiver.

  AGENTS.md gets a Status row "Player essentials (Scope A)". Decision log: policy scope, `singleEligible` + replacement fence, route table, track memory, subtitle ownership, OD1–OD3 answers, positive sanitizer grammar. Gotchas: `nativePlayerLayer` unpublished (source tracker), Now Playing string keys pinned, `canStartPictureInPictureAutomaticallyFromInline`, capture reads recording as mirrored, live sources have no native renditions.

- [x] **Step 8: Commit**: `git add SpotterKit Spotter SpotterTests docs AGENTS.md && git commit -m "feat: add media info rows, Fit/Fill, accessible player controls and player-essentials evidence"`

---

## Spec gaps (recorded for the owner)

1. **PiP across a fresh engine.** A full reload cannot carry a PiP window. A backgrounded single never builds a replacement (Review Focus 1). In the foreground, the replacement loads and PiP ends. A retained retry keeps it.
2. **Captions off-device**: OD1.
3. **Fit/Fill per load**: OD2 (the plan follows the spec; recovery resets).
4. **Recording vs mirroring**: OD3.
5. **Track selection across a full reload.** The spec is silent. The plan scopes it to the same candidate, an authoritative list and an id + language (+ audio shape) match, and otherwise shows the engine's selection truthfully (Review Focus 5).
6. **PiP-window transport.** The spec does not name the PiP window's own play/pause as a path. The plan reconciles it through engine status (Review Focus 3).
