# AirPlay follow-up: centered on-receiver message + no auto-AirPlay (plan)

Status: **plan only — no product code changed.** Static investigation only (no simulator builds; a TV
gate is active). Worktree `.worktrees/airplay-followup` off `main` at `8922c88`. Plan review
(`openai/gpt-6.2-astra`) + owner sign-off required before implementation, per standing workflow.

Context: `8922c88` (local, on `main`) added the on-receiver notice — when the AirPlay receiver shows
the video, the single player shows "This video is playing on AirPlay." via `PlayerAirPlayNotice` (a
bottom capsule between the control rows, always visible, VoiceOver-announced). The owner verified it
on device: the message sits low above the bottom controls.

## Findings (systematic debugging for Issue 2)

All references are to `main` @ `8922c88` unless noted.

- **F1 — fresh controllers start armed.** `PlaybackController.receiverConfirmationArmed = true` at
  init (`SpotterKit/Sources/Playback/PlaybackController.swift:110`).
- **F2 — confirmed external video auto-moves with no tap.**
  `PlaybackController.swift:764-773` (`case .externalVideo(let active)`): on `active == true` under
  `.pictureInPicture` while armed → `receiverVideoIntent = true` + `sendReceiverVideoIfNeeded()` →
  `driver.setAirPlayReceiverShowsVideo(true)` (line 298). This is the AM2 "confirmed external video
  counts as consent" rule (AGENTS.md decision log 2026-11-29).
- **F3 — a pre-existing route arrives as confirmation at birth.** `AetherPlaybackEngine` observes
  `$currentAVPlayer.isExternalPlaybackActive` with `options: [.initial, .new]`
  (`SpotterKit/Sources/Playback/Engine/AetherPlaybackEngine.swift:398`), so the CURRENT value is
  delivered on every new player binding. iPhone already routed to the Apple TV (e.g. after using the
  Remote app — iOS keeps the route) → first delivery is `.externalVideo(true)` on a fresh,
  still-armed controller → F2 fires with no tap. **This is the automatic move.**
- **F4 — the round-3 fence cannot save this case.** The fence (disarm on route loss, re-arm on next
  observed `externalVideo(false)`, lines 766-769) only helps for transitions observed DURING the
  controller's lifetime. A pre-existing route produces no route-change event, and
  `receiverRouteLost()` is only called from the coordinator on `.airPlayReceiverChanged`
  (`Spotter/App/Playback/PlaybackCoordinator.swift:201-202`), which requires a previously-present,
  now-different AirPlay output set (`Spotter/App/Playback/PlaybackRuntime.swift:51-54`). So a
  fresh controller on a pre-existing route stays armed.
- **F5 — no Spotter-side external-playback override.** Grep-verified: nothing in `SpotterKit`
  sets `allowsExternalPlayback` / `usesExternalPlaybackWhileExternalScreenIsActive` (only hits are
  `.agents/skills` docs). The engine player's platform default therefore applies: with a
  video-capable AirPlay route active, `isExternalPlaybackActive` is true on its own. The coder
  confirms the exact default in `AetherEngine` `docs/api.md` (docs only — no `Examples/` copy, hard
  rule 2). Nothing in this plan changes engine behavior, only Spotter's consent logic.
- **F6 — an existing test encodes the bug.** `PlaybackControllerAirPlayTests.confirmedExternalVideoSendsOnce`
  (`SpotterKit/Tests/PlaybackTests/PlaybackControllerAirPlayTests.swift:130-142`): fresh controller
  + `emit(.externalVideo(true))` → expects 1 `receiverVideo=true` call. The fresh-controller half
  must change (TDD red case for Task 2).

**Root cause (Issue 2):** initial `receiverConfirmationArmed = true` (F1) + bind-time initial KVO
`externalVideo(true)` (F3) with no lifetime route transition to disarm it (F4) = a pre-existing
route is indistinguishable from viewer consent, so the picture moves with no tap.

## Owner decisions

- **OD1 — copy.** Proposed exact strings (receiver-neutral, no "TV"): on-receiver message stays
  `"This video is playing on AirPlay."`, no hint, no action — byte-identical to `8922c88`
  (already owner copy-reviewed) so only placement re-review is needed. No alternative proposed;
  say the word if you want one.
- **OD2 — fix shape for Issue 2 (recommend B).**
  - *Option A (minimal):* fresh controllers start disarmed; keep re-arm-on-`false`. Closes the
    reported repro, but any later passive `false→true` with no observed transition (engine player
    rebind re-delivering initial `true`; `deliverExternal` change-gating is per `Lifetime`,
    `AetherPlaybackEngine.swift:417-421`) could still auto-move.
  - *Option B (recommended): positive arming signal.* Fresh controllers start disarmed AND
    confirmation additionally requires an in-lifetime arming event: either the viewer's tap
    (`showVideoOnReceiver`, as today) or a newly observed route-gain
    (new `PlaybackRuntimeEvent`, e.g. `.airPlayRouteGained`, emitted when previous is nil/empty
    and current is non-empty; coordinator → new `controller.receiverRouteGained()` that arms but
    sets no intent). The `startObserving()` baseline read must NOT arm. Post-loss re-arm on
    observed `false` (round-3 fence) is preserved for the native-receiver-B path.
- **OD3 — host for the centered message (recommend `PlayerStatusOverlay`).** It is already centered
  over the video, always visible independent of chrome fade, swallows its own taps (no chrome
  toggle), and is VoiceOver-contained (`PlayerView.swift:22-36`, `PlayerStatusOverlay.swift:6-40`).
  The stays-local variants (with the "Show on AirPlay" button) stay in `PlayerAirPlayNotice`
  between the rows — they are action-adjacent. Alternative (rejected): centering inside
  `PlayerControls`' bottom-anchored `VStack` fights the layout.
- **OD4 — demo.** Extend `PreviewPlaybackEngine.airPlayMovable` to emit `.externalVideo(true)`
  when the receiver choice is set (no new launch-arg value, so no release-check/parser churn), so
  the centered message is capturable without a real Apple TV. This intentionally changes
  `InitialPlaybackArgumentTests.airplayMovableDemoClearsOnTapUnderThePhonePolicyAndStaysInertOnTheDefault`
  (`SpotterTests/InitialPlaybackArgumentTests.swift:46-69`): after the tap the presentation becomes
  the on-receiver notice instead of nil — update it (pins Issue 1 at the hosted level).

## Task 1 — Vertically center the on-receiver message

Files: modify `Spotter/Features/Player/PlayerStatusOverlay.swift`,
`Spotter/Features/Player/PlayerAirPlayNotice.swift` (remove the `externalVideoActive` case; keep
stays-local variants), optionally `AirPlayNoticePresentation.swift` (only if the chosen structure
needs it — the pure `make(..., externalVideoActive:)` seam itself is unchanged and stays fully
tested). Test: `SpotterTests/AirPlayNoticePresentationTests.swift` (extend copy pins),
`SpotterTests/InitialPlaybackArgumentTests.swift` (OD4 update), plus a new hosted placement test
(see below).

Steps (TDD — red first):

1. Failing tests: (a) copy — `make(.none, externalVideoActive: true)` still returns the OD1
   message with nil hint/action and receiver-neutral text (extend the `8922c88` tests to also pin
   that this presentation is the OVERLAY's (centered) content, e.g. via the new view's
   accessibility identifier); (b) placement — new hosted test building a `PlaybackController`
   with `FakePlaybackEngine` (`SpotterTests/FakePlaybackEngine.swift:69`), emitting
   `.externalVideo(true)`, asserting the centered identifier is exposed by `PlayerStatusOverlay`
   and NOT by `PlayerControls`. Follow existing fake-engine/hosted patterns; no live network.
2. Move the `externalVideoActive` rendering into `PlayerStatusOverlay`'s centered `VStack`
   (alongside `AudioSessionNotice`/controller notice), carrying over: `onAppear` + `onChange`
   VoiceOver announcements, uncapped Dynamic Type with stacking at accessibility sizes, capsule
   styling. `PlayerAirPlayNotice` keeps only the stays-local (`pictureStaysLocal`) cases.
3. Keep: chrome-fade independence (overlay is outside `rowVisibility`), tap-swallowing
   (`.onTapGesture {}` stays — a tap on the message must not toggle chrome), receiver-neutral
   copy, Dynamic Type behavior.
4. Evidence: agent-capture still of the OD4 demo + `ax-audit` bounds check; light/dark + AX sizes
   are owner checks (follows Phase 6 T2 precedent).

## Task 2 — No auto-AirPlay — SUPERSEDED (owner correction 2026-12-01)

The owner wants the pre-existing behavior: starting playback while already connected to the Apple TV
auto-moves video + sound there (no tap). The 11-hour coder run implemented disarmed-start + route-gain
arming per this section, but it was reverted uncommitted-work-preserving (`revert(airplay)` commit) before
any merge: **auto-move on a pre-existing route is the desired UX, not a bug.** The real bug is Task 3.
`receiverConfirmationArmed` starts `true` again; no `.airPlayRouteGained` event exists. The Task-1
centering work is unaffected.

## Task 3 — Lock keeps an AirPlayed single alive (the actual bug)

Root cause: locking the phone backgrounds the app → `syncEngines()` finds the single ineligible
(`singleEligible` = foreground, or backgrounded + PiP-active) → `controller.suspend()` →
`releaseEngine()` tears the engine down → the TV goes dark. Unlock re-arms through the foreground
restore path, which reads as "auto resume". PiP sessions already survive this; external-video sessions
did not.

Files: `Spotter/App/Playback/PlaybackCoordinator.swift` (`singleEligible` + an
`onExternalVideoChanged` owner hook wired/cleared beside the other controller callbacks so a receiver
lost in the background re-syncs at once), `SpotterKit/Sources/Playback/PlaybackController.swift`
(the hook declaration + firing it when `.externalVideo` changes the value). Tests (hosted, no
simulator): `SpotterTests/PlaybackCoordinatorTests.swift` — `backgroundedExternalVideoSingleKeepsItsEngine`
(red first, observed), `backgroundedLocalSingleStillSuspends` (contrast guard), 
`externalVideoLostWhileBackgroundedSuspends` (the hook's reason to exist: no stale background engine).

Preserved: local-background suspend, PiP behavior, route-loss withdrawal, foreground semantics,
`.standard` silence (hook fires, coordinator's single path is what reads it). No new user-facing
strings; the App Review audio-mode justification (owner check since Task 2, player essentials) now also
covers video-to-TV across lock — standard for AirPlay video apps, still the owner's call to justify.

Files: modify `SpotterKit/Sources/Playback/PlaybackController.swift`,
`Spotter/App/Playback/PlaybackRuntime.swift` (`PlaybackRuntimeEvent.swift` for the new case),
`Spotter/App/Playback/PlaybackCoordinator.swift`. Tests (Kit, no simulator):
`SpotterKit/Tests/PlaybackTests/PlaybackControllerAirPlayTests.swift`,
`SpotterKit/Tests/PlaybackTests/PlaybackControllerMediaStateTests.swift` (isExternalVideoActive
pins), `SpotterTests/PlaybackRuntimeTests.swift` (gain detection), `SpotterTests/PlaybackCoordinatorTests.swift`
(event wiring). Docs: AGENTS.md gotcha + decision-log entry in the same commit(s).

Steps (TDD — red first):

1. Failing tests first:
   - Update `confirmedExternalVideoSendsOnce`: fresh controller + `externalVideo(true)` with NO
     prior tap/transition → **0** `receiverVideo=true` calls, `receiverVideoIntent == false`,
     `isExternalVideoActive == true` (ground truth still recorded). Split the old test: the
     stop→start intent-survival half moves to a tap-driven test (tap → stop → start → new engine
     gets exactly 1 call via staged re-application, `PlaybackController.swift:691-694`, unchanged).
   - New: `passiveRouteNeverArmsWithoutTransition` (fresh controller, `externalVideo(true)` →
     nothing; then `showVideoOnReceiver()` while movable → 1 call).
   - New: `routeGainArmsConfirmation` (`receiverRouteGained()` → `externalVideo(true)` → 1 call;
     gain sets NO intent by itself — assert 0 calls before the confirmation).
   - New: `gainIsPerRoute` (gain → route lost → stale queued `externalVideo(true)` stays dropped
     per the round-3 fence; next `false` → `true` re-arms — extends
     `staleMovableReportThenStaleConfirmationStaysDropped` /
     `freshNativeConfirmationWithoutMovableReportRestoresIntent`, which otherwise stay green).
   - Runtime: gain detection (`previous: nil/[] → current: non-empty` emits; baseline snapshot in
     `startObserving()` emits nothing; `previous: ["a"] → ["a"]` and `[] → []` emit nothing).
   - Coordinator: `.airPlayRouteGained` → `singlePlayer?.receiverRouteGained()`; `.standard`
     controllers never send (extend `standardPolicyNeverCallsTheSetter` with a gain + confirmation).
2. Product change:
   - `receiverConfirmationArmed` initial value `true` → `false`. Re-arm on observed `false`
     (line 769) unchanged. `showVideoOnReceiver`, `withdrawReceiverVideo`,
     `sendReceiverVideoIfNeeded` (incl. its `.pictureInPicture` gate), staged re-application in
     `installEngine` (lines 691-694), and `setScreenMirrored` never touching consent — all unchanged.
   - New `receiverRouteGained()` (arms only; no intent, no engine call) + new runtime event
     wired through the coordinator. `airPlayReceiverChanged` / `privateRouteLost` paths unchanged.
3. Preserve explicitly (each covered by the tests above or existing green tests): explicit-tap
   path; PiP-only gating (tiles/TV `.standard` never send); receiver-change + route-loss
   withdrawal with the re-arm fence; HomePod/sound-only case (`movable == false` → tap inert via
   the existing `pictureCanMoveToReceiver` guard, notice copy unchanged); mirroring/OD3 semantics
   (`setScreenMirrored` never touches consent — `captureIsReported…` stays green); stale
   round-3 handling; intent survival across stop/start (staged, still tap-or-armed-originated only).
4. State in code comments + the record: **passive external video shows picture-local + the
   existing "Sound is playing through AirPlay… / Show on AirPlay" notice** (movable) or the
   sound-only notice (stuck). **A real rejoin differs from a passive route by a lifetime
   transition**: rejoin = route-change/gain observed while up → withdrawal/disarm → `false` →
   `true` confirms and moves; passive = no lifetime transition (pre-existing route, fresh
   controller) → stays local until the viewer taps "Show on AirPlay" or picks the receiver in
   the route picker (a pick IS a lifetime route change → gain → armed → confirmation moves it,
   matching the desired UX).

## Gates, conventions, verification split

- TDD: failing test first for every behavior change (Tasks 1–2 step 1 are the red cases).
- Gates (coder runs; planner ran none — TV gate active, avoid contention):
  `swift test --package-path SpotterKit` (every Kit-touching commit),
  `scripts/test.sh` (app + Kit, then the owner/agent mirror rule),
  `scripts/release-check.sh` (9 iOS + 6 tv PASS; no new demo strings expected — OD4 reuses the
  existing `airplay-movable` value),
  `scripts/rules-check.sh` (18 PASS + 1 INFO).
- Conventional commits per task (`fix:`), AGENTS.md Decision log + Gotchas updated in the same
  commit(s). No Rivulet code, AetherEngine from `docs/api.md` only, no new dependencies, no
  secrets involved (nothing credential-bearing in these paths).
- Verifiable without a real Apple TV (seams + demos): consent matrix (all Task 2 Kit tests),
  stale/fence behavior, PiP gating, copy + placement pins, OD4 demo capture of the centered
  message, `ax-audit` bounds.
- Owner-device checks (explicit gap): a real Apple TV rejoin (gain → auto-move), a direct
  receiver switch (A→B with no `false` between — positional, not identity-based, per the Nov-28
  record), the passive-route stay-local + tap-to-move on a real route, HomePod/sound-only route
  behavior, centered-message look (light/dark, AX sizes), VoiceOver announcement speech,
  copy review (OD1).
