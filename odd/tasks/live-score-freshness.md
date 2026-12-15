# Live score freshness

Objective: keep visible live scores and hero cards current on iPhone, iPad and Apple TV without changing the ESPN provider route or adding a backend.
Branch: `fix/live-score-freshness` · Delivery: ask-on-risk; reviewable work-unit commits (~400 authored lines/slice) · Test runner: `swift test --package-path SpotterKit`, `scripts/test.sh`, `scripts/test-tv.sh`, `scripts/rules-check.sh`.

## Specs

- S1: User report verbatim: “It seems like refreshes of the live scores are often very slow. Stale games will often be there for a few hours in the hero cards.”
- S2: “On iPhone, iPad and Apple TV, a visible game should start getting updates without a relaunch, reflect a received score/final promptly, and stop claiming an unverified result is live indefinitely.”
- S3: “Keep the last known score available. A final can still be a favorite; losing the live badge and live ranking does not mean deleting its card.”
- S4: “Default route: fix the existing refresh path, not the provider.” No backend, dependency, per-card polling, shorter-than-30s polling, or production endpoint switch in this ticket.
- S5: Acceptance: deterministic RED→GREEN scenarios for update tracing, TV kickoff lease, immediate/due polling cadence, incremental publication, and bounded stale-live presentation.
- S6: Preserve discovery, retry rules (one retry after 2 s for 5xx/timeouts only), personalized discovery fallback, redacted memory-only diagnostics, and no polling without demand.
- S7: Verification: package tests, affected hosted suites, full iOS/TV/rules gates per `AGENTS.md`, plus gentle-ai native review when assessment says review is due or user explicitly requested it.

- S8: “Okay why don’t you re-open it and tackle them yourself” — review follow-up: protect finals and fallback precedence, recalculate deadlines, retain delayed favorites, expose verbose diagnostics and strengthen deterministic evidence.

## Tasks

- T1 (S1–S6): Trace one update through store/feed/diagnostics with before/after evidence. Route: delegated core writer. Status: done in `ab926d7` (TraceLoader scenario: update → omit → fail → omit → stale → final; report kind/target counts/discard reasons).
- T2 (S2, S5): Make TV Games lease time-aware at kickoff/expiry. Route: delegated TV writer, parallel with T1/T3–T5 core. Status: done in `6ba9a12` (minute TimelineView + feedNow + visible-games seam, 10 TV tests).
- T3 (S2, S4–S6): Remove avoidable polling waits while preserving one owner-counted, non-overlapping 30 s loop. Route: delegated core writer. Status: done in `ab926d7` (monotonic start deadlines, immediate first/foreground poll when due).
- T4 (S2, S5–S6): Publish completed live-poll query results incrementally with generation/cancellation fencing. Route: delegated core writer. Status: done in `ab926d7` (per-query publication while slower queries held; full discovery atomic).
- T5 (S2–S6): Bound misleading live treatment after confirmed coverage misses, showing “Update delayed” without losing the game. Route: delegated core writer after coverage model in T3/T4. Status: done in `ab926d7`, Live-only recovery-loop correction in `e3d6752`.

- T6 (S1–S8): Review corrections implemented inline in `044fa1d`; partial (S7). Risk: item 4 (poll scheduling). Native assessment: high/unassessable, unsupported immutable review transport; no receipt.

## Log

- L1: “So, I need your help with the network calls in this apps. Get familiar with the codebase. It seems like refreshes of the live scores are often very slow. Stale games will often be there for a few hours in the hero cards. I’m not sure if it’s just limits of the ESPN API or not. See if there’s room for optimization or to go a different route. We currently call apis that return whole sports, but I guess theoretically there’s other more limited api calls too. I’d like you to create a kanban ticket with a fleshed out plan so that a cheaper programmer can do the work.”
- L2: User authorized implementation and requested a gentle-ai reviewer code review: “Please go ahead and start on the kanban ticket from above. You should have a gentle ai reviewer code review it too.”
- L3: Baseline `0473c35` on branch `fix/live-score-freshness`. Kanban ticket claimed: `.scratch/live-score-freshness/issues/01-fix-stale-live-scores-and-hero-cards.md`. Writer trigger: two independent units launched together (core freshness and TV lease) with disjoint edit surfaces; core unit owns the sequential store/client/presentation work.
- L4: Gates (parent): package 429 passed; rules 22 PASS + 1 INFO; full `scripts/test.sh` tests passed (429 package + 765 hosted + 6 iOS UI) with exit 148 only because mirroring to the owner iPhone simulator failed (`Invalid device: E4622C39-…`, treated by counts per AGENTS.md; agents never boot owner simulators); cold `scripts/test-tv.sh` exit 0 (unit 107, UI 85). Parent-first full iOS run exposed 7 lease tests assuming the old sleep-first loop; fixed by waiting for the parked-loop state, then green. Commits: core `ab926d7`, tvOS `6ba9a12`.
- L5: Independent verifier found B1: under Live-only, a stale game leaves the presentation feed, demand went false and recovery polling stopped. Correction `e3d6752` derives lease demand from a stale-agnostic feed in both Games views (presentation unchanged) with regression tests on both platforms (green); verifier recheck passed B1 with no new blocker. Remaining advisories (non-blocking): view wiring duplicated rather than a shared helper; hero “Update delayed” branch unreachable because Featured demotes stale games (rows show it). Upstream ESPN latency still unverified live (fixtures only).
- L6: Native gentle-ai receipt review: assess returned high risk/review due for both commits, but selectorless STATUS returned typed `immutable_review_transport_unsupported` (`mutation_outcome: not_started`) — this OpenCode runtime cannot provide immutable review transport. No PASS invented, RDD mode left unchanged (user-owned switch). Next step: owner review of branch `fix/live-score-freshness`; push/merge remain owner decisions.
- L7: 2026-12-14 “Okay why don’t you re-open it and tackle them yourself” — reopened and claimed at `46701b5` after source review. Keep the existing provider and separate cold gates from simulated timings.
- L8: RED at review baseline: stale non-final replaced a final, personalized tennis callback repeated a primary ID, delayed favorite disappeared, full refresh spanning t=1…31 left the timer parked, verbose details absent, TV presentation alone lost recovery. GREEN: 69 iOS, 10 TV focused tests; after expanding fixture/clock checks 40 iOS store, diagnostics and lease tests passed. Rules 22 PASS + 1 INFO.
- L9: Offline comparison to original `0473c35`: for two NBA targets + one held soccer league, one request per league. Updated fixture totals: live 35,838 bytes; final 35,841 bytes. Both transitions published before soccer was released. The original batch waits for the last query. In a simulated 12 s slow-league cycle, old starts were 42 s apart (12 + 30); the manual-clock test checks no second start at 29 s and a second start at 30 s. These are scheduling and ordering results, not measured ESPN latency.
- L10: Baseline replay confirmed identical bytes and requests. Independent static verification found no polling blocker. Added TV verbose parity and regression probes. Final cold runs: package 1332, hosted 771, iOS UI 6 passed; mirror exit 148 (invalid owner device). Release 17/17, TV unit 108/108, TV UI 84/85 twice. TVSourcesUITests.swift:98 failed to focus Cancel in the Xtream editor. The six Sources tests passed separately on both 46701b5 and the candidate. Full-suite cause unresolved. Keep #01 open.
