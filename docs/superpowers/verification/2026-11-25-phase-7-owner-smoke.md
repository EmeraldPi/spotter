# Phase 7 — owner Apple TV smoke checklist (non-gating)

2026-11-25 · for the owner · **result cells are yours; they are intentionally empty.** This list covers what the agent cannot do on an
Apple TV simulator: real streams, real audio over HDMI, real hardware, the Siri Remote in your hand, VoiceOver speech. It does **not** block
integrating slice 7E; **you** decide whether the phase is accepted. Evidence for everything the agent *could* check is in
[`2026-11-25-phase-7-tvos.md`](2026-11-25-phase-7-tvos.md) (the per-screen audit, the focus-landing record and the assistive-settings matrix
that rows 5 and 7 refer to).

**Build and install (you do this; the agent never installs on your Apple TV).** Open `Spotter.xcodeproj`, choose the `SpotterTV` scheme and your
Apple TV as the run destination, Run. Please note your Apple TV model and tvOS version here: ______________ .

**Never run on your device:** loopback fixtures, `-SpotterSurfaceSpike*`, `-SpotterOfflineSchedule`, `TEST_RUNNER_SPOTTER_*`. They exist only for the agent's
simulator runs.

| # | Do | Expect | Result (owner) | Notes |
|---|---|---|---|---|
| 1 | **Fresh install + typing.** Add your own M3U or Xtream source with the TV keyboard, then once more with the iPhone Remote keyboard. In Search, type a channel name, play the result, press Menu. Force-quit the app and relaunch. | The source is listed after the relaunch (best-effort storage). Menu returns to the same Search result row. | | |
| 2 | **Restart.** Settings → System → Restart, then relaunch Spotter. | Sources, favorites, hidden leagues, league order and appearance survive (best effort: a lost file is *recorded*, it is not a failure of this checklist). | | |
| 3 | **Single player, real stream.** Play one real game for 15 minutes. | Video **and audible audio over HDMI** (the simulator only proved "no activation error"); Play/Pause toggles; Menu closes the player; the screen saver does not start (idle timer). If your provider drops, note whether the player shows "Reconnecting" and recovers (live recovery was never exercised on a real engine). | | |
| 4 | **Multiview 2 → 4 real streams, at least 10 minutes.** Add streams one by one to four tiles. | Smooth picture, no dropped frames or heat problem, the sound follows the tile you **click**, arrowing only highlights. If four strain the box, write "fallback: 2 tiles" (a one-constant follow-up; `setVisibleLimit` honours only 2 and 4). This is the first real-decode evidence on Apple TV hardware (the simulator only ran four engine instances on one synthetic feed; your iPhone result is separate). | | |
| 5 | **Siri Remote feel + assistive settings.** Swipe, click and long-press through Games, a game page, the player and Multiview; run to the end of the Featured row and a league row. Turn on **VoiceOver** and walk the *focus landings* list in the record (closing the player, Menu on the chooser, Stop All, deleting a source, removing a tile, editor Cancel, a click on a choice button, Wrong Game); read the *assistive-settings matrix* rows marked "owner". Then **Reduce Motion** (the system focus lift/parallax is drawn by tvOS; the app adds no motion of its own) and **Differentiate Without Color** (a checkmark marks the selected choice; the audible Multiview tile is named "Audio selected"). Pair a Bluetooth keyboard and use its arrows (tvOS has no Full Keyboard Access setting). | Every control is reachable and spoken sensibly; focus lands somewhere sensible after each action; nothing is colour-only; no screen traps you. Note anything that sounds wrong. | | |
| 6 | **Copy review.** Read: "Try next stream" (player control), "Move Up / Move Down / Remove" on Favorites and League Order, "Decrease / Increase channel|guide refresh interval", the ✓ on selected choices. | The wording is right, or tell the agent what to change. | | |
| 7 | **Cosmetic items — keep, fix later, or fix now?** (a) The large navigation title ghosts behind scrolled license text. (b) A focused license paragraph has no visible focus ring (the reading position is the scroll). (c) The stream-information sheet title is truncated ("Stream informa…"). (d) Search game rows sit flush against their card edge. (e) After clicking a choice button the focus jumps to another control (Watch on the game page, the first button in Settings → Appearance). (f) The disclosure screens show URLs as text (the audit calls a bare URL "not human-readable"). | Your decision for each; none is a crash or a lost control. | | |
| 8 | **Bundle ID.** The TV app uses `com.emeraldpi.spotter`. | Confirm, or give the identifier you want. | | |
| 9 | **Anything odd.** HDR, Atmos and Top Shelf are out of scope; note them anyway. | | | |

Not verified by the agent and not claimed anywhere: audible sound, HDMI output, real live-recovery, hardware decode and heat, the OS purging app
storage, VoiceOver speech and the feel of the Siri Remote.
