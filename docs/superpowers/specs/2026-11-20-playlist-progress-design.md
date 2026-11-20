# Playlist loading progress — Design

Date: 2026-11-20 · Status: draft for owner approval · Extends spec §6.2 / §7.5

## Why

Adding (or refreshing) a large source shows only "Checking…" with a spinner for minutes, so the app looks frozen. The owner's real Xtream provider (measured 2026-11-20, credentials never stored): `get_live_streams` = **55,299 channels, 19 MB, ~130 s**, first byte after ~1 s, then ~150 KB/s; **no `Content-Length`** (chunked), no compression. Parsing afterwards takes a second or two — the wait is the download.

## Goals / non-goals

- Goal: during a channel load, show a live, exact count of channels received, so progress is visible from the first seconds.
- Goal: when a previous count exists (refreshes), show a determinate bar against it.
- Non-goal: a true percentage on first add (the server doesn't say how big the list is).
- Non-goal: progress for guide (XMLTV) downloads — they run after the sheet closes; separate change if wanted.
- Anti-goal: a fake or guessed total; a bar that stalls at 99 % or jumps backwards.

## Approaches (owner picked the first)

1. **Live channel count** — count channels as bytes arrive; refreshes get a bar against last time's count. *Picked.*
2. Megabytes only — simplest, but the number means little.
3. Count only, never a bar.

Scope picked: the add/edit sheet's Checking row **and** the source's row in the Sources tab while it refreshes.

## Design

- **Phases shown:** "Connecting…" (until the first channel bytes) → "Downloading channels… 27,412" with "9.4 MB" secondary text → "Saving 55,299 channels…" (parse + encrypted cache write) → done.
- **With a previous count** (refresh, or editing an existing source): a determinate bar `received / previousCount`, capped at 99 % until the download finishes, labeled "27,412 of about 55,300". If the count passes the previous total, the bar switches to indeterminate (no stall, no going backwards).
- **Xtream:** `get_live_streams` is read through the existing pull-driven `HTTPDataLoading.bytes(for:)` stream instead of `data(for:)`. A small counter tracks JSON depth outside strings and counts each object that starts at depth 1 — exact, cheap, no second parse. The bytes are still collected and decoded in one go at the end (memory as today).
- **M3U:** the streaming parser reports its running channel count (after VOD/section filtering) every chunk.
- **Plumbing:** `SourceLoader.loadChannels` gains a progress callback (`@Sendable (LoadProgress) -> Void`, throttled to ≤ 10 updates/s). `SourcesStore` exposes per-source progress (`[SourceID: LoadProgress]`) for refreshes and the add/edit check; views read it. Progress is in-memory only; nothing new is persisted.
- **Copy:** "Connecting…", "Downloading channels… N" (N formatted with grouping), "N of about M", "Saving N channels…". Accessibility: the progress row reads the same text; updates are not announced more than every few seconds.
- **Cancel** keeps working as today (cancels the stream).

## Also found (separate, owner to decide)

- Back-to-back requests to this panel sometimes got a tiny (483-byte) reply instead of the data — likely throttling. The app sends `get_live_categories` then `get_live_streams` immediately; if the second is throttled the add fails. A short pause and one retry on an implausibly small reply would harden it.
- This panel blocks the M3U export (`get.php` returns non-standard status codes), so M3U progress is tested with fixtures only unless the owner supplies an M3U URL.

## Left to the builder

Exact throttle interval, the progress type's shape, row layout details within the Sources list, test fixtures (synthetic chunked JSON and M3U streams).
