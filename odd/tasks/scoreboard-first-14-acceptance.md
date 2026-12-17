# Live Score Freshness #14 — Independent Acceptance (Summary)

Full record: `docs/superpowers/verification/2026-12-17-scoreboard-first-acceptance.md`.
Ticket: `.scratch/live-score-freshness/issues/14-compare-end-to-end-freshness-network-cost-and-rollback-befor.md` (main checkout only).
Worktree `feat/scoreboard-first` @ `458e945`. Acceptance only — no production/test
changes, no new tests, no live runs, no git writes. #15 remains conditional/untouched.

## Headlines (all observed, exact counts in the verification record)

- **4-config replay:** A (archived `b6005a3` = `2497bd2`+#03 tests) reproduces the #03
  baseline exactly ×3 (package 5 tests/2 known issues; hosted 14 tests/6 known issues).
  D (HEAD defaults): package focused 142/8 suites; hosted baseline+reconciliation
  61 tests ×3 (2 known issues = D1 pins only); screenproof 8/8 ×1. B (hero off) and
  C (eligible=[]) exercised through the designed injection seams in named tests,
  passing ×3 embedded. Held-peer independence and final-treatment earliest-accept
  hold per config; stale-rollback (final→live) count: A = 1 (D2), B/C/D = 0.
- **Source lead rerun:** `analyze.py` on retained captures reproduces #02 exactly —
  NCAAM site earlier than header 143/143 (73+70, median 2 ticks, 0 reversals, 0 missing;
  site vs summary 17/124/2). Soccer milestone / baseball lead: not re-runnable from
  retained data (no soccer bodies, no baseball captures) — cited #02 provenance + holds.
- **Network cost:** discovery retained everywhere (13 URLs/11 queries). D adds ≤1 site
  request per hero (league, date), coalesced; steady poll 1 (league,date), miss = +1
  bounded fallback (CFB 3 total). No routine summaries (none constructed in prod paths),
  no background calls (owner-gated), no duplicates (coalescer), no overlapping polls.
  Decoded bytes labeled decoded; wire never measured; no universal saving claimed.
- **Rollback:** per-key removal tests pass for the 10-league loop + eng.1/esp.copa_del_rey
  + NCAAM (peer stays site; fallback query exact); hero-off tests pass (== pre-#12).
  Gap: no dedicated per-key test for `eng.league_cup`/`col.copa` (generic path + set pin only).
- **Correctness sweep:** offline retention, broadcast preservation after targeted merges,
  team-ID merge (no swaps), no final reversion — existing suites cited/run, no new tests.
- **Cold gates (fresh derived data each, heavy-gated, sequential):** `test.sh` exit 148
  = mirror leg only (owner sim absent; package 1,456 + hosted 851 + ios-ui 6 all green
  by count); `test-tv.sh` exit 0 (tv-unit 116, tv-ui 85; spike/loopback/assistive NOT RUN
  gated); `release-check.sh` 17/17 PASS (no DEBUG/demo leakage); `rules-check.sh` 22 PASS + 1 INFO.
  Toolchain Xcode 27.3 / Swift 6.4.4; agent iPhone only; host EST (America/New_York).

## Go / hold (detail + exact blocked scopes in the verification record)

- Mechanics GO for all league groups × all refresh paths (cold launch, foreground
  <300 s / ≥300 s, manual, steady poll), incl. tennis/MMA on their unchanged header paths.
- HOLD (proof gaps, routes unaffected): source-lead claims for baseball (never sampled),
  soccer same-milestone claim (data not retained), and non-NCAAM basketball/football/
  hockey (no per-league windows retained); iPad rendering; TV same-process focus return;
  dedicated per-key rollback tests for `eng.league_cup`/`col.copa`.
- D1 residual by design: full discovery stays atomic for non-hero games (2 known-issue pins).

Scratch: one `mktemp -d` dir outside the worktree (archived A copy, derived data, logs);
removed after this record — paths in the parent handoff.
