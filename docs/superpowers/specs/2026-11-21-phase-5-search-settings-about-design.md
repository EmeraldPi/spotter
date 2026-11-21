# Phase 5 — Search, Settings, About (short design)

Date: 2026-11-21
Status: Approved 2026-11-21 (owner sign-off; appearance default system)
Approach: A — testable core in SpotterKit, thin SwiftUI (picked 2026-11-21)

## Intent and why

Finish the tab shell: every tab does something real. Search closes the
"no streams found → search channels" loop the game page already starts
(`StreamsStatusView` calls `openSearch` today into a placeholder).
Settings makes the preferences the app already stores visible and
editable, plus the appearance and refresh-interval controls the roadmap
promises. About carries the license/attribution obligations (GPL +
exception, ESPN, AetherEngine/FFmpeg chain, skills credits).

## Goals

- Search tab (`.search` role, as today): one field, three sections —
  teams (★ toggle + open next game), games (today/tomorrow, opens game
  page), channels (all enabled sources, tap to play). Accepts the
  prefilled `"AwayShort HomeShort"` query from the game page.
  Channel matching reuses the same token rules as Matching where cheap;
  plain `localizedStandardContains` fallback otherwise.
- Settings: Favorites (reorder/remove), Hidden leagues (unhide),
  League order (reorder), Appearance (system/dark/light, applied at the
  root), Refresh intervals (user-editable, sensible defaults), About row.
- About: app version, GPL-3.0 + App Store/DRM exception notice, source
  repo link, ESPN attribution + non-affiliation, open-source disclosures
  with bundled license texts and exact tag links (AetherEngine 7.70.0,
  FFmpegBuild 3.15.0, LibDovi 2.2.0, plus dav1d/zimg/libzvbi/Anime4K as
  `docs/licensing.md` requires), skills credits with links.
- Performance: channel search over 100k+ channels stays off the main
  actor; results debounced/capped like the rest of the app.

## Non-goals / anti-goals

- No new search backends, no EPG grid, no VOD/series (forever out of
  scope). No notifications/widgets/PiP/Siri/iCloud (later list).
- No analytics/crash SDKs, no data leaving the device beyond the
  existing ESPN/IPTV/logo traffic. No new third-party dependencies.
- Failure mode: search that blocks first paint, or settings that lose
  stored favorites/hidden/order on migrate.

## Constraints

- `SpotterKit` stays UIKit-free; heavy filtering `@concurrent`, never
  plain `nonisolated async` on the caller's actor.
- `Preferences` is Codable JSON via `JSONFileStore`; new fields need a
  tolerant migration (missing = defaults), pre-release, no versioned
  schema work.
- Release builds contain no demo strings; unit tests use fixtures, no
  live network; hosted `SpotterTests` links nothing new.

## Approaches

- **A — testable core (picked):** pure search/filter + preferences
  fields in `SpotterKit`, thin views. More files, testable, smooth.
- **B — app-only (rejected):** filtering in views. Faster to write,
  but 100k-channel scans risk main-actor hitches and can't run under
  `swift test`.
- **Split phase, intervals later (dropped):** against the owner's
  2026-11-21 call for full appearance + editable intervals now.

## Owner decisions in this design

- Full appearance switching (system/dark/light), applied at app root.
- Refresh intervals user-editable: channel refresh + guide refresh
  (defaults 24 h / 4 h, matching current behavior). Schedule/match
  polling stays fixed this phase unless the plan finds it trivially
  shares the same control.
- Default appearance: system (proposal — correct me if you want dark
  kept as default).

## Left to the builder (the plan)

- Exact new types/files, search ranking + caps, interval ranges/steps
  and how stores re-read them, migration tests, About resource bundle
  layout and link verification, simulator captures for all three tabs.
