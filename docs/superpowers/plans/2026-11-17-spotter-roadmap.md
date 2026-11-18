# Spotter Roadmap

**Spec:** `docs/superpowers/specs/2026-11-17-spotter-design.md`

The spec spans several subsystems, so it is built in phases. Each phase ends with software that builds, passes its tests, and can be run on the iOS simulator. **Only Phase 1 has a detailed plan now.** Each later phase gets its own detailed plan, written when the phase starts, from the code earlier phases actually produced (exact type names, verified API shapes). This avoids planning against guesses.

## Order and why

| # | Phase | Delivers (runnable result) | Depends on |
|---|---|---|---|
| 1 | **Foundation + Schedule** | Repo scaffolding (LICENSE, README, scripts), Xcode project + `SpotterKit` package, AetherEngine linked, models, ESPN client with fixtures, preferences (favorites / hidden leagues / league order), tab shell (Games / Multiview / Sources / Settings + Search, minimizing glass tab bar), **Games home** with Today/Tomorrow, Live + sport filters, Featured hero row, league rows, league full list, hide league, favorite team. | — |
| 2 | **IPTV Sources** | `IPTVKit` (M3U parser, Xtream client, streaming gzip XMLTV parser), Keychain storage, channel + guide caches, `SourcesStore` with refresh policy, **Sources tab** (add/validate/edit/refresh/delete M3U and Xtream, status). Home shows "Add an IPTV source" banner until one exists. | 1 |
| 3 | **Matching + Game page** | `Matching` (network alias table, Broadcast / Guide / Name matchers, ranking, "also in" tags, user overrides), `MatchStore` running off-main, **Game page** (header, ★ per team, Watch button, Broadcast · Guide · Name tabs, National/Local, empty state), stream counts on cards. Playback stub: tapping a stream shows "playback in Phase 4". | 1, 2 |
| 4 | **Playback + Multiview** | `Playback` (`@Observable` wrapper over AetherEngine, live recovery, "Try next stream"), full-screen player, **Multiview** tab (up to 4 tiles, one audible, Grid/Focus, iPhone portrait 2, swap/remove, score overlay, Xtream connection-cap messaging). | 3 |
| 5 | **Search, Settings, About** | Search tab (teams, games, channels), Settings (favorites, hidden leagues, league order, appearance, refresh intervals), **About** with GPL notice + exception, ESPN attribution, full AetherEngine/FFmpeg/dav1d/zimg/libzvbi/libdovi/Anime4K disclosures with bundled license texts and exact tag links, skills credits. | 1–4 |
| 6 | **Hardening + release readiness** | Privacy manifest check, accessibility pass (VoiceOver, Dynamic Type), performance with large playlists (100k+ channels, 50 MB+ XMLTV), error/empty-state pass, App Store eligibility audit (`app-store-review` skill), whole-branch review. | 1–5 |
| 7 | **tvOS** | Separate brainstorm/design pass, then plan. Reuses `SpotterKit`. | 6 |

Why this order: the schedule is useful alone and exercises the whole stack (package, networking, stores, UI shell) first. Sources come before matching because matching needs real channel/guide data. Playback comes after matching so the player is driven by real match lists ("Watch" / "Try next stream"). Search and Settings polish come once every data source they search or configure exists.

## Later list (not scheduled)

Game-start notifications · Live Activities · Home Screen widget · Picture in Picture · Siri / Shortcuts · iCloud sync of settings · AirPlay video · racing & golf (many-competitor events).

## Per-phase workflow

1. Write `docs/superpowers/plans/<date>-phase-N-<name>.md` with `writing-plans` (from the spec + the code as it is).
2. Execute with `subagent-driven-development`: a Sonnet 5.5 coder per task, a GPT-6 Luna (max) reviewer per task, whole-phase review at the end.
3. Run on the simulator (`ios-simulator-skill`), take screenshots of new screens, update `AGENTS.md` Status / Decision log / Gotchas, commit.
