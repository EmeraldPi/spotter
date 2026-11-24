# Spotter — Post-tvOS roadmap

**Date:** 2026-11-23
**Status:** Proposed. Priority order and the sync direction below were chosen by the owner on 2026-11-23; nothing here has a design doc yet.

This covers the work after Phase 7 (tvOS) in `2026-11-17-spotter-roadmap.md`. Each item gets its own brainstorming pass, spec, and plan when it starts, following the normal repo workflow. This file records order and decisions, not implementation detail.

## Order

| # | Theme | Delivers (runnable result) | Depends on |
|---|---|---|---|
| 8 | **iCloud setup sync** | Preferences, source definitions and their secrets follow the user's Apple account across iPhone, iPad and tvOS. Changes appear automatically while another device is running; the app stays fully usable offline and signed out. | 7 |
| 9 | **Picture in Picture** | A playing stream continues in a PiP window when the player is dismissed or the app goes to the background, with subtitles carried into the window. | 7 |
| 10 | **AirPlay** | A route picker in the player lets a stream be sent to an AirPlay receiver using the engine's existing AirPlay path. | 9 (same player surface) |
| 11 | **Racing and golf** | Today/tomorrow coverage for many-competitor events: standings or leaderboards, matched streams, and favorite drivers/golfers. | 7 (independent, largest) |
| 12 | **Extras backlog** | The remaining parked list plus new candidates, promoted one at a time. | 11 |

Phases 8 and 9 were the owner's two highest priorities; 10 and 11 follow in that order. Phases 9–11 are independent of 8 technically, but the order above is the agreed working order.

---

## Phase 8 — iCloud setup sync

**Owner direction (2026-11-23)**

- Scope: **everything** — the five fields in `Preferences` (favorites, hidden leagues, league order, appearance, refresh intervals), the source list (names, URLs, guide overrides, enabled flags), and source secrets (Xtream passwords, playlist URLs, guide override URLs).
- Behaviour: **continuous and automatic** — changes propagate while the app is running, not just on a one-time transfer to a new device.
- Conflict rule: **split** — sources and secrets use newest-edit-wins with deletion tombstones; the five preference fields keep the existing identity-safe merges (favorites by team key, hidden IDs, league order, with scalars last-writer-wins).

**Constraints to carry into the design pass**

- This **overrides AGENTS.md hard rule 3** ("no data leaves the device" except ESPN, the user's IPTV/EPG servers and logo URLs) and the design spec's "no user data anywhere" anti-goal. The phase that implements it must amend both with explicit owner sign-off, not treat it as a silent change.
- The current Keychain service (`com.emeraldpi.spotter.secrets`) uses `AfterFirstUnlockThisDeviceOnly`, which cannot be synchronizable. Moving source secrets to iCloud Keychain needs a guarded migration: write and verify a new synchronizable item before deleting the old one, with a fallback if verification fails. The `CacheKeyProvider` key is per-install and must stay device-local even though it currently shares that secret store.
- CloudKit needs an iCloud container entitlement and a signed build. Simulator builds have no entitlements (Phase 6 T2 Task 9), so sync verification is a real-device, owner-side check.
- `SourceID` must remain stable across devices: it is already a key in preferences, search caches and the guide index. Source deletions need tombstones so they do not resurrect from another device. A remote deletion during playback should let the current stream finish but block new plays from that source.
- Live updates while the app runs need CloudKit change delivery (silent push / remote-notification background mode). The privacy manifest and About disclosures need a review when this lands.
- Verify synchronizable Keychain support on tvOS before committing the TV app to it as a sync consumer; iOS/iPadOS are the primary targets.

**Design questions (deferred):** record shape and zone layout, local journal and retry policy, how remote changes are applied into the running `@Observable` stores, signed-out/restricted/quota states, first-launch adoption on a new device, and whether source management moves to tvOS or stays iOS-only.

---

## Phase 9 — Picture in Picture

**Finding to carry forward:** AetherEngine's documentation says PiP works on both its native and software playback paths, with the host building the controller; on tvOS only the native path has PiP. This is app wiring, not an engine change. The engine also keeps the pipeline alive while PiP is active.

**Design questions:** whether PiP is offered from the single-player only or also from a Multiview tile; what happens to the other tile engines when one goes PiP; where the PiP controls live; and how the existing background/suspend rules interact with a PiP window.

---

## Phase 10 — AirPlay

**Finding to carry forward:** AetherEngine already supports AirPlay on its native path (and positional audio over AirPlay on OS 26). The scope is host UI — a route picker in the player — plus any About/disclosure updates, not a new playback path.

**Design questions:** AirPlay while Multiview is active, subtitle behaviour on a receiver, and whether the TV app needs a different control surface.

---

## Phase 11 — Racing and golf

The current `Game` model is built around two competitors. Many-competitor events need a new event/standings model, different ESPN endpoints and tolerant decoding, new feed cards and a game page, and a notion of "favorite" that is not a team. This is a data-model change, not a feature bolt-on.

**Design questions:** the first cut of series and tours (e.g. F1, NASCAR, IndyCar; PGA, LPGA, DP World Tour), how driver/golfer favorites work with the existing `TeamKey` model, how event-style channels are matched, and what counts as "live" for an event with many entrants under the existing ghost-guard rules.

---

## Phase 12 — Extras backlog

From the original design spec's parked list:

- Game-start notifications (favorites only, opt-in)
- Live Activities for a live favorite game
- Home Screen / Lock Screen widget
- Siri / Shortcuts via App Intents

New candidates raised on 2026-11-23:

- **Source export/import** — a portable setup file, which pairs with sync since secrets and sources are the sensitive part.
- **Subtitle track picker** — the engine already handles native WebVTT and bitmap OCR subtitles, including in PiP and AirPlay.
- **Listen-only / background-audio mode** — the engine exposes `LoadOptions.audioOnly`; useful for radio-style feeds and low bandwidth.
- **Redacted diagnostics share sheet** — the Settings diagnostics log already exists in memory; a sanitized export helps support without adding a backend.
- **User-editable network aliases** — today matching only supports pinning a channel and marking "wrong game"; editable alias patterns would make it far more controllable.
- **iPad two-window / Stage Manager layouts** — a game page beside Multiview or a second game page.
- **Localization** — the app currently has no string catalog; opening to more languages and leagues.

No ordering commitment beyond this list; each is promoted into its own design pass.

---

## Permanent exclusions

Unchanged from the design spec and AGENTS.md: Xtream VOD/series, DVR/recording/catch-up, and a full EPG grid guide. Also unchanged: no Rivulet code, no new third-party dependencies without asking, and no analytics or backend.

## Workflow note

When a phase starts, write its spec and plan under `docs/superpowers/specs/` and `docs/superpowers/plans/`, follow the repo's subagent-driven-development process, and update the Status table, Decision log and Gotchas in `AGENTS.md` as work lands.
