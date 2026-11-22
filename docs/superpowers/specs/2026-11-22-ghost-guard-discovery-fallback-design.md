# Ghost-game guard + discovery fallback (short design)

Date: 2026-11-22
Status: Approved 2026-11-22 (owner sign-off, both fallback iterations)
Approach: per-sport live-validity window + personalized-endpoint fallback (picked 2026-11-22)

## Intent and why

A Louisville City FC match froze mid-penalties as "live" for days (since self-healed). Root cause, verified live: ESPN sport-wide soccer discovery is flapping 502s (4 consecutive failures observed 2026-11-22); a failed query freezes that league's cached games (`ScheduleMerge` keeps failed-query coverage), and the feed carries any `isLive` game regardless of age. Nothing evicts stale live state. The retry shipped 2026-11-21 makes failures rarer but cannot unfreeze an already-stuck game, and cannot help while discovery stays down.

## Goals

- **Ghost guard:** a game still marked live long after kickoff stops receiving *live treatment* (feed carryover, live-poll eligibility, live badge). Stored games/scores/banner logic untouched; the next successful fetch still heals normally.
- **Schedule fallback:** when a sport-wide header discovery query fails, fall back to ESPN's personalized scoreboard (`https://site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=<sport>&dates=<range>&limit=500`) — one request per failed discovery. Verified 200 with exact league slugs AND names in-payload for all five discovery sports (soccer 423 events/31 leagues incl. `usa.usl.1` USL Championship, hockey 79, MMA 12, tennis 56 incl. multi-day ranges, baseball 0 in offseason). The no-sport variant returns a curated top-events mix — never use it. No mapping tables, no cache lookups, no invented identities. Fallback legs appear as ordinary entries in Diagnostics.

## Non-goals / anti-goals

- No rewriting stored game states, no banner-copy changes, no poll-cadence changes, no static league table, no new dependencies, no persisted state.
- Failure mode to avoid: hiding a genuinely live long event (UFC main event ~6h after card start; 5-set tennis) or blasting dozens of requests on every outage.

## Constraints

- Same hard rules: SpotterKit UIKit-free, no live network in unit tests (synthetic fixtures; no new payload shape is introduced, so no recorded fixtures needed), one type per file, commit per task.
- The fallback is the personalized endpoint (verified 200 for all five discovery sports; `limit=500` returned the full 423-event soccer slate 3/3 after one transient `2502 bad gateway`, which the existing retry absorbs — same range+limit shape as the primary). Its shape is header-like nesting (`sports[].leagues[].events[]` with exact slugs AND names) but flat competitors (no `team` nesting), a top-level status string plus `fullStatus`, and rich broadcasts — needs a small dedicated DTO reusing `ESPNGameBuilder` field mapping. Tennis accepts date ranges here (unlike header discovery). The no-sport variant is a curated mix and must never be used. `limit` caps server-side: request 500 like the primary.

## Approaches

- **Guard: per-sport window (picked)** — validity durations per sport (order: soccer ~4h, MMA ~8h for card-length rows, tennis ~6h, the rest 5–6h; plan pins exact values with tests). Single pure choke point (one helper, not three consumer edits) so feed, polling and badge can't drift apart.
- **Guard rejected:** global 8h (ghosts linger for soccer; still risks nothing for MMA but is sloppy); nothing (leaves multi-day ghosts during the ongoing outage).
- **Fallback: personalized endpoint (picked)** — one request per failed discovery, all five sports, exact slugs AND names in-payload (no mapping tables, no cache lookups, no invented identities), independent host from the flapping discovery backend. Covers uncached leagues and new seasons.
- **Fallback considered and rejected:** CDN core `league=all` (verified working, but soccer-only — every route returns the soccer slate; per-league CDN covers `nfl`/`nba`/`wnba`/`mlb` only) — viable but strictly narrower; keep as a documented deeper fallback, not the plan. `site …/soccer/all/scoreboard` (verified 200, 154 events) — events carry no machine league slugs while `ESPNScoreboardDecoder` pins every game to the response's *first* league; would need a persisted numeric-id→slug table plus decoder surgery. Per-league header fan-out (verified working) stays valid but loses on same-host correlation and uncached-league blindness.
- **Fallback rejected:** static full table (50+-request blast on every outage + slug maintenance); nothing (soccer stays frozen while discovery 502s, which is *right now*).

## Owner decisions in this design

- Per-sport live-validity window; personalized-endpoint fallback for failed discovery (all five sports, self-describing payloads).

## Left to the builder (the plan)

- Exact per-sport thresholds and the choke-point API name/signature.
- Fallback trigger scope (failed discovery only — explicit-league queries keep today's behavior), single-request shape, concurrency/budget accounting alongside the retry budget; fallback legs surface as ordinary per-query Diagnostics entries. No league-name resolution work: the payload carries slugs and names; redaction boundary extends to the validated personalized path.
- Ghost-guard regression tests (frozen-penalties game drops out of live treatment at the boundary) and fallback tests with synthetic personalized fixtures (header-like nesting, flat competitors; no recorded bodies).
