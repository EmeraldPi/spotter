# Player essentials — Design (Scope A: iOS single-player)

Date: 2026-11-28 · Status: Draft (this doc) · Base: `main` @4413a41 · Branch: `player-improvements`

## Size

This is a project, not a task: it needs this full design doc, then a plan, then sequenced build
slices (seam → engine policy → controls → pickers → media info → lifecycle/AT → evidence). Nothing
here is product code or scaffolding; this doc is the only artifact of this step.

## Intent + why

The single-player is the end of every Spotter flow (game page → Watch, Search → channel row,
Streams rows), but today it is play/pause + mute + info + add-to-multiview. The owner picked
Scope A essentials for iOS single-player first: a **PiP button** (playing video MUST keep playing
when the viewer leaves the app), an **AirPlay route picker**, a **subtitle picker**, an
**audio-track picker**, a **quality readout**, a **media-info row**, and **fullscreen handling**.
Live-only stays: no scrubber, no seek, no DVR window.

The interaction ideas come from the owner's screenshots of another app (top quality menu +
volume/cast/guide/overflow; bottom pause/fav/PiP/add/subs/audio/fullscreen; live edge times + next
show; program header + codec tags; Advanced sheet with aspect/history/search/lock/media info /
external ladder/deinterlace/AirPlay audio-video). Take the ideas, not the controls: half of that
sheet (DVR/history/seek, EPG "next show", external-player ladder, deinterlace switch) is either
inapplicable to a live-only player or forbidden by standing rules (see Non-goals). What survives is:
one-tap PiP, one-tap route picking, subtitle/audio pickers driven by the engine's own track lists,
a read-only quality + media-info surface, and an aspect/fill treatment for fullscreen — all through
AetherEngine's documented host contracts (docs/api.md, pin 7.70.0), never a second player.

## Goals / non-goals / anti-goals

Goals (Scope A, iOS single-player only):

- PiP button that keeps the stream playing when the app backgrounds (PiP window is the return path).
- AirPlay entry/exit: system route picker plus a truthful "picture stays on this device" state and a
  "Show on TV" action where the engine offers one.
- Subtitle picker (overlay) that survives PiP/AirPlay via native renditions; audio-track picker.
- Quality readout (playlist-derived, as today) + read-only media-info rows (codec, size, format,
  audio) under the existing allowlist discipline.
- Fullscreen handling: the cover stays the fullscreen; rotation works; a Fit/Fill aspect toggle.

Non-goals:

- Chromecast and any bundled second player (hard rule 5: no new third-party dependencies).
- External-app handoff ("open in …"): stream URLs routinely carry credentials; handing them to
  another app breaks the secrets model (rules 3–4). No `openURL` with a stream URL, no hooks for one.
- Scrubber/seek/DVR/live-edge UI, recording, speed, audio shaping/night-mode, secondary subtitles,
  sidecar downloads, teletext page control, prepared-external-subtitle flow (all real engine
  features, all outside Scope A; the seam must not preclude them).
- Deinterlace toggle: `deinterlaceMode = .auto` already handles it; not user-visible in A.
- Program header / "next show" / guide data in the player (rule 6: no EPG grid, no hooks for it).
- Multiview tiles: no PiP, no subtitle/audio pickers, no Fit/Fill there in Scope A.
- tvOS: untouched (see Constraints).

Anti-goals:

- A fake progress/quality claim (measured values only; "Unknown" where the engine answers nil).
- Any URL, header, credential, or raw error text reaching the screen, a log line beyond the
  existing redaction, or an accessibility value (the `StreamInfoRows` allowlist rule extends to
  every new row).
- A second FFmpeg or a second player beside the engine (installation constraint stays satisfied).

## Constraints

- Hard rules 1–6 hold. In particular: AetherEngine from docs/api.md only (no `Examples/` copy);
  product `AetherEngine` only; no new dependencies (Chromecast SDK et al. are out without asking);
  nothing leaves the device except the already-allowed traffic; secrets stay in Keychain and out of
  errors/logs; nothing in `SpotterKit` imports UIKit/AVKit (the PiP controller, `AVRoutePickerView`
  wrapper, and subtitle overlay stay in the app layer; the package seam carries data + callbacks).
- Live-only is load-bearing: `PlaybackLoadOptions.live` keeps `dvrWindowSeconds = nil`,
  `isLive = true`, fast-join profile. `canSeek` stays false; no seek UI is added.
- Coordinator stays the single authority (foreground/tab/interruption/source gating, ID-scoped
  dismissal, epoch bridge, bounded recovery). New controls send coordinator/controller actions; no
  view touches an engine.
- PiP needs `UIBackgroundModes = audio` in `Spotter/Info.plist` (iOS requires the audio background
  mode for background PiP). No new privacy-API reason is needed (`PrivacyInfo.xcprivacy`
  unchanged); the audio-mode justification is an App Review upload step, recorded for the owner.
- VoiceOver forces chrome visible (existing rule extends to every new control); all new controls
  are labeled with values; Dynamic Type must not break the control rows (existing AX discipline).
- Release hygiene from Phase 6/7 holds: new DEBUG launch flags (if any) compile out and stay out of
  `strings` per `release-check.sh`; hosted `SpotterTests` touch no real services.

## Approaches (A picked, B rejected)

**A — native system surfaces + engine-owned tracks (picked).** PiP via a host-built
`AVPictureInPictureController` (native route: around `nativePlayerLayer`; software route: via
`$softwarePiPSource.makePictureInPictureController()`, rebuilt on change). AirPlay via the system
`AVRoutePickerView`. Subtitle/audio pickers list `$subtitleTracks`/`$audioTracks` (`TrackInfo`) and
drive `selectSubtitleTrack`/`selectAudioTrack`; native WebVTT renditions
(`prepareNativeSubtitles`, `setNativeSubtitleRendering`, default-ordinal selection) carry captions
through PiP/AirPlay. Quality + media info read the engine's published facts
(`$videoFormat`/`$sourceVideoFormat`, `$sourceVideoCodecName`, `$sourceVideoBitrate`,
`$sourceVideoWidth/Height/PixelAspectRatio`, `$sourceVideoScan`, `$activeVideoDecoder`,
`$activeAudioDecoder` + `$audioDelivery`, `$videoRoute`). Aspect is `videoGravity`, set live.

**B — parity with the reference app's sheet (rejected).** Control-for-control copy of the Advanced
sheet (aspect + history + search + lock + media info + external ladder + deinterlace + AirPlay
audio/video toggle) plus live-edge/next-show rows. Rejected: it needs a seekable/DVR pipeline the
live-only player deliberately has no `dvrWindowSeconds` for; the "external ladder" hands
credential-bearing URLs out of the process (rules 3–4); the "next show" row is an EPG hook
(rule 6); deinterlace/history/search/lock add UI over engine automatics with no viewer win; and
feature parity invites copying structure from a screen the owner supplied only as interaction
reference (rule 1 stays clean-room: ideas in, code never).

Why A wins: every Scope A ask maps to exactly one documented engine contract; no new dependency;
the subtitle/audio authority stays the overlay pick (the engine's rule: overlay is authority,
native rendition mirrors it); credential URLs never leave; live-only semantics are unchanged.

## Decided parts

**Controls layout.** Top row keeps Close | channel name | … and gains, in order: AirPlay route
picker (system `AVRoutePickerView`, no custom cast glyph), PiP button, Stream information, Add to
Multiview. Bottom row keeps Play/Pause + Mute and gains Subtitles, Audio tracks, Fit/Fill. No
dedicated "fullscreen" button: the `fullScreenCover` IS fullscreen; rotation fills naturally. The
4 s autohide, tap-to-toggle, and VoiceOver-forces-visible rules cover the new buttons unchanged.
`PlayerControls` keeps taking coordinator actions keyed by controller ID (stale-view rule holds).

**PiP lifecycle (vs existing background-suspend + idle timer + audio session).** Today
`applyContext(.background)` suspends engines and `wantsPlayback` drops, clearing audio demand.
Decided: PiP-active counts as demand. While the single player's PiP is active,
`wantsPlayback` stays true for the single player only (tiles unaffected), so audio activation and
the engine survive backgrounding; the idle-timer half of demand splits — screen may sleep
(`keepsScreenAwake` follows foreground) while audio stays (`needsAudio` follows foreground OR
PiP-active). The app sets `pictureInPictureActive` from the PiP controller callbacks (both
routes), `backgroundPlaybackEnabled = true` + `backgroundTeardownGraceSeconds = 15` for the
single-player engine only (tile engines keep today's `false`/0; pass as a role/single-vs-tile
policy input, not a global flip). Paused + backgrounded still tears down after the grace window
(a pause is a pause, engine contract); PiP close while backgrounded falls back to today's suspend
path. If the policy releases the video item, `needsForegroundVideoRestore` drives the restore
through the controller's existing invalidated-session path (explicit Play reloads; never silent).
`rendererAudioSessionActivationEnabled = false` stays (coordinator owns the session);
route-sharing policy stays engine-declared per platform (`.default` on iOS is what keeps PiP
possible). `prepareForItemReplacement` is not needed (active PiP forces the handover).

**AirPlay entry/exit.** The picker is the system view (no custom route logic). Native route: the
receiver gets the stream; nothing else to do. Software route: while `$airPlayPictureStaysLocal`
is true the player shows an inline notice (copy for builder; states the picture stays on the
device) and offers "Show on TV" exactly while `$airPlayPictureCanMoveToReceiver` is true, calling
`setAirPlayReceiverShowsVideo(true)` (engine reloads at the playhead onto the native route —
Codecs without a native route, e.g. VP9 / AV1-without-hardware / MPEG-2 / VC-1 / forced-software,
keep the notice with no action). `setScreenMirrored(_:)` is fed from `sceneCaptureState` so a
mirror clears the stays-local flag. Interlaced H.264 re-routes by itself on receiver change; the
host does not preempt it. No custom AirPlay audio/video toggle (the reference app's switch is the
B-parity item; the engine's two flags already answer it truthfully).

**Subtitle/audio pickers: data source + native-rendition handoff.** Pickers list the engine's
`$subtitleTracks` / `$audioTracks` (`TrackInfo.id` is the selection key; display name falls back
through language → codec/channels, never raw bytes). Selection calls
`selectSubtitleTrack(index:)` / `selectAudioTrack(index:)` — both are session-preserving reloads
(native holds its last picture; elsewhere ~0.5–1 s; rapid picks merge) — and `clearSubtitle()`
for Off. Load options add `prepareNativeSubtitles = true` with `eagerNativeSubtitleReaders = false`
(renditions populate on first selection, not at load: no extra source readers on every live join).
While video leaves the host hierarchy (PiP active, AirPlay/external playback),
`setNativeSubtitleRendering(true)` holds (standing request; survives the engine's own AirPlay
reload); the overlay pick is mirrored to the native rendition by selecting the default ordinal
(`$nativeSubtitleDefaultOrdinal` — a programmatic legible selection only renders as default) once
`$nativeSubtitleRenditionAvailable` gates it; bitmap tracks get the engine's OCR-fed rendition
automatically. The mandatory `systemCaptionRequest` contract is subscribed once per engine
lifetime (before first load) and answered by selecting the matching listed track — the ONLY
automatic subtitle selection; `preferredSubtitleLanguages` stays empty and no other auto-pick is
added. `maximumSubtitleOffsetSeconds` stays 0 (no offset control exists; per the engine docs a
host without one sets 0). A `selectAudioTrack` on `.remoteBypass` is AVPlayer-owned (list stays
informational there); `isNativelyRenderedSubtitle` tracks expose no overlay controls.

**Quality + media-info content allowlist.** `StreamInfoRows` keeps Channel/Source/Quality
(playlist-derived `StreamQuality`, unchanged) and gains read-only rows sourced ONLY from the
engine's published facts: Video = codec (`$sourceVideoCodecName`, libavcodec spelling) + coded
size (`width × height × pixelAspectRatio`); Format = presented ← source
(`$videoFormat`/`$sourceVideoFormat`, e.g. "HDR10 ← Dolby Vision" wording for builder); Audio =
`$activeAudioDecoder` label (classify never on the label — `$audioDelivery` decides, and
`.droppedNoPipeline` reads as an honest "video-only" note, never an error). `$videoRoute` decides
who draws subtitles, never shown. Nil facts render "Unknown", never a probe or a second open.
The rows live in the existing Stream information sheet (medium detent), extended under the same
(channel, source, quality) allowlist law: no URL/header/credential/raw-error string on screen.

**Fullscreen behavior.** Keep the `fullScreenCover(item:)` + ID-captured `PlayerPresentation`
binding (stale-dismissal rule holds). Rotation is free (cover + surface already ignore safe area);
Fit/Fill toggles `videoGravity` `.resizeAspect` ↔ `.resizeAspectFill` live (no reload; software-PiP
geometry follows gravity by engine contract). The toggle is session-only and resets to Fit on each
load. No `AVPlayerViewController` (its card/commands would fight the custom transport and cost
AVKit's Now Playing ownership; all `owns*NowPlaying*` flags stay off in Scope A).

**VoiceOver / Dynamic Type.** New buttons get `title` + `value` (PiP "Picture in Picture",
"Enter/Exit"; route picker keeps the system label; pickers announce selection state; Fit/Fill
announces the mode). Sheets are lists like `StreamInfoView` (focus starts on first row, Escape/Menu
dismisses). The stays-local notice is a live-region label, not an alert. No control may overflow
the bar at AX sizes (existing `ax-audit --bounds` discipline).

**Untouched.** Multiview (tiles, chooser, swap, stable-primary/volume-only audio, admission), tvOS
target (no PiP/route/picker/Fit-Fill UI; shared-code neutrality holds), schedule/matching/sources/
search/settings/about, recovery policy (1/2/4/8 s, retained retry, 45 s motion budget), epoch
bridge, log-redaction gate, demo-flag/`release-check.sh` gates.

## What's left to the builder

Shape of the seam additions (`PlaybackEngineDriving` track selection + observation, controller
`@Observable` track/PiP state, `PlaybackLoadOptions` background-policy input, app-layer
`PlayerPiPController` owning the `AVPictureInPictureController` for both routes), exact
`wantsPlayback`/demand-split edits in `PlaybackCoordinator`/`PlaybackRuntime`, the
`needsForegroundVideoRestore` restore path through the controller, notice copy for
`airPlayPictureStaysLocal`, the DEBUG demo scenario extension for the new controls
(`-SpotterPlaybackDemo` family, Release-clean per the existing `release-check.sh` demo-strings gate),
fixtures/fakes for track lists and PiP callbacks, and UI-test coverage for: PiP start keeps the
engine across background (fake), subtitles survive a PiP handoff (native rendition selected),
audio switch is volume-preserving, AirPlay notice shows only while `$airPlayPictureStaysLocal`,
allowlist holds (no URL/credential/error string on screen or in AX values).

## Self-review as builder

Answered-already (in this doc, no owner question needed):

- Live-only stays: no scrubber/seek/DVR/edge UI; `dvrWindowSeconds` remains nil.
- No Chromecast, no bundled second player (hard rule 5).
- No external-app handoff: credential-bearing URLs must not leave the process (rules 3–4).
- No deinterlace toggle (`.auto` already handles it), no recording/speed/shaping/secondary/sidecar
  subtitles, no program header or next-show (rule 6 kills the grid it would need).
- `prepareNativeSubtitles = true`, `eagerNativeSubtitleReaders = false` (selection-populated).
- No subtitle/audio auto-pick; only the mandatory `systemCaptionRequest` contract auto-selects.
- Fit/Fill is session-only, resets to `.resizeAspect` per load; no `AVPlayerViewController`.
- Multiview tiles and tvOS unchanged; tile engines keep `false`/0 background policy.

Minor — builder's call, no owner input needed:

- Exact picker sheet style (mirror `StreamInfoView`'s medium-detent list) and glyph choices.
- Whether Scan/container become extra media-info rows under the allowlist rule.
- `PlayerPiPController` naming/placement and the `keepsBackgroundAudio` options-field shape.
- Demo-scenario and fixture design within the existing DEBUG/`release-check.sh` gates.

Theirs — owner must answer (most important first):

1. **Now Playing / lock-screen card: in or out?** The bare-layer player publishes nothing to the
   lock screen or Control Center today, and Scope A leaves all `owns*NowPlaying*` flags off — so a
   background-PiP stream has no lock-screen transport and Audio background mode needs a review
   justification anyway. If the owner wants the card + remote commands, that is a real sub-scope
   (identity via `setNowPlayingInfo`, command ownership, single-vs-tile arbitration through
   `claimNowPlaying()`), not a drive-by. Call made for Scope A: OFF; owner confirms or expands.
2. **PiP enablement vs App Store review risk:** `UIBackgroundModes = audio` is required for
   leave-the-app PiP and invites a background-audio justification at submission. Owner confirms the
   plist capability is acceptable (code defaults to no background audio until PiP is actually used).
3. **Autoplay-audio UX on the "Show on TV" reload:** `setAirPlayReceiverShowsVideo(true)` reloads
   at the playhead (brief rejoin). Owner confirms the inline-notice action (vs a confirm sheet).
4. **"Unknown" track languages:** engine lists tracks whose language is untagged. Owner confirms the
   fallback row label (proposed: codec/channels, e.g. "English" → "Stereo · ac3" when untagged).
