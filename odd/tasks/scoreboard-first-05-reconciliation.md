# Live Score Freshness #05 — Reconciliation After Targeted Acceptance (After)

Ticket: `.scratch/live-score-freshness/issues/05-prevent-late-schedule-refreshes-from-undoing-accepted-live-r.md`
(main checkout only). Worktree `feat/scoreboard-first` at `4b66132` before this change.
Baseline: `odd/tasks/scoreboard-first-baseline.md` (#03); merge primitive: `odd/tasks/scoreboard-first-04-merge.md` (#04).

## Change

A fast targeted (poll) update now survives atomic full discovery whether discovery returns
late, omits the game, or carries stale play — while a discovery that starts later remains the
correction path. Reconciliation is by request generation and accepted targeted coverage per
event (`ScheduleMerge.mergingDiscovery`, `ScheduleStore` request counter), never by completion
order, HTTP 200, highest score/clock, or source name. No new fetches; the lease scheduler still
coalesces its own ticks with full refreshes (existing #01 behavior), existing generation/diag‑
nostic fences are retained, and all new state is memory‑only (the saved snapshot format is
unchanged).

## Decision table

Per event, when full discovery publishes (`gF` = store request counter at discovery start;
`acceptedAfter` = counter at the poll acceptance that last validly merged the event):

| # | Situation | Winner | Why |
|---|---|---|---|
| 1 | Cached confirmed final; discovery copy is live/scheduled/unknown | Cached final play + discovery metadata | A final is terminal. Stale live/pre must not revive it (D2). Only a corrected final replaces it. |
| 2 | Targeted play accepted after discovery started (`acceptedAfter >= gF`); discovery play differs; event still active | Accepted play + discovery metadata (name, broadcasts, start date, logos) | The discovery request predates the acceptance; its play is older even though it returned later. Uncovered events in the same discovery still apply wholesale. The accepted play is carried explicitly even when the identity merge rejects the transition (e.g. accepted scheduled vs live discovery copy): status/scores map by team key onto discovery identity. Sub-case: if accepted and discovery genuinely describe different fixtures (league/team-key mismatch), there is no safe identity to carry onto, so discovery wholesale wins. |
| 3 | Discovery started after the targeted acceptance (`gF > acceptedAfter`) | Discovery wholesale | Later-started request is the authoritative correction path: reduced scores, rescheduling, postponement and cancellation apply. |
| 4 | Discovery copy is final; accepted copy is non-final | Discovery final | Final progression, not regression — even when the discovery started earlier (rule 2 exception). Accepted final vs discovery final is instead decided by generation (rule 2): the newer accepted final keeps its play + discovery metadata. |
| 5 | Poll completes after a discovery that started earlier (`poll generation > gF`) | Poll merge applies per event (existing fences otherwise) | Both completion orders handled; a poll superseded by a later-started discovery is still discarded whole (row 6). |
| 6 | Poll started before an intervening discovery start; or cancelled / last lease lost | Poll discarded whole: no publish, no miss, no reset | Retained #01 generation fences. Recovery is the next tick's poll, bounded by the 30 s cadence while leased. |
| 7 | Successful discovery omits a covered active game (targeted-accepted or poll-pending) | Retained in store; no miss counted | D3: broad omission must not delete a game a targeted update just proved live. Full refreshes never count stale misses — only completed polls do, once each. |
| 8 | Omitted game expired (live past sport ceiling; scheduled outside −6 h…+15 min), final, or uncovered | Dropped by the discovery | Bounded retention: genuine removals and expiry still land. Failed-query coverage keeps games as before. |
| 9 | Poll result present but merge uncovered (wrong league/teams, unknown state, reopened final) | Stored game untouched; one miss at poll end, stale after 3 | Coverage is acceptance, not presence. `mergingPollWithCoverage` surfaces uncovered ids; no revision churn on the stored game. |
| 10 | Incoming score nil/empty/whitespace/non-numeric junk ("N/A", "abc") | Cached score kept; clock/status adopt | Carried #04 advisory + verifier advisory 3: missing/junk-score representation must not erase accepted play. Valid scores are trimmed numeric forms (digits, optional leading minus/single decimal point). |

### Ambiguous cases (documented sacrifices)

- **Later-started discovery carrying truly stale server data.** Generation orders by request
  start; upstream read freshness is unobservable. Row 3 treats it as authoritative — the same
  ambiguity any client-side rule faces. Bounded by the next targeted poll.
- **Premature final later reopened by the provider** (e.g. play resumes after an erroneous FT):
  row 1 keeps the final until a corrected final arrives. Final is treated as terminal because
  stale-live-after-final is the observed failure (D2) and reopening is not.
- **Discovery live-clock/score regression of a targeted-accepted event** (row 2) is treated as
  stale while targeted coverage is generation-newer; a genuine downward correction arrives via
  the next poll or a final copy and applies then. No highest-score rule is used anywhere:
  downward corrections apply whenever the winning source legitimately carries them.
- **Tennis split supersession** (`eventID~competitionID`) still drops the pre-split entry
  immediately, targeted coverage or not.

## Tests

- Package (`ScheduleMergeTeamIDTests`, `ScheduleMergeTests`, `ScheduleBaselineTests`):
  empty/whitespace and non-numeric-junk score adoption (valid numeric/decimal still adopts);
  `mergingPollWithCoverage` covered/uncovered surfacing; accepted-scheduled carried on live
  discovery metadata (verifier blocker regression, equality boundary); accepted-final vs older
  discovery-final by generation; identity-mismatch wholesale sub-case;
  generation-protected play with discovery metadata; later-generation correction; final
  progression; final protection with metadata; D3 retention bounds (accepted, pending-only,
  expired, uncovered, final); wholesale corrections (reduced final score, reschedule,
  cancellation); D2 flip in `mergingPartialResult` and at the package baseline seam.
- Hosted (`SpotterTests/ScheduleReconciliationTests.swift`, real store + client + merge over
  the #03 gated harness): accepted 68′ survives late stale discovery while an unrelated
  second-game update applies (intermediate revision/feed/snapshot asserted); stale discovery
  first then correct final from the later poll; later-started discovery applies the reduced
  68→66-style correction; discovery final progresses over accepted live; omission retention
  with no full-refresh miss counting then poll recovery; eventual genuine removal after final;
  empty-string score through the store; accepted-scheduled vs live-discovery overlap and
  newer-accepted-final vs older discovery-final (correction-batch regressions); uncovered poll ×3 → stale with no revision churn;
  last-lease loss mid-overlap discards the poll on the epoch fence. D2/D3 `withKnownIssue`
  markers in `SpotterTests/ScheduleBaselineTests.swift` flipped to real assertions (D1 remains
  a known issue — atomic full publication is #12 territory, not this ticket).

## Verification (observed)

RED (before production change, same new tests):
`swift test --package-path SpotterKit --filter 'ScheduleMergeTeamIDTests|ScheduleMergeTests|ScheduleBaselineTests'`
failed to build — `mergingDiscovery`/`mergingPollWithCoverage` did not exist (the flipped D2
assertions share that target).

GREEN:
- Focused package suites above: 36 tests passed initially; 40 after the correction batch.
- Full package `swift test --package-path SpotterKit`: exit 0 (1361 tests initially; 1365 after
  the correction batch — counts in the handoff).
- Hosted iOS (heavy gate, agent iPhone `0F9489BB-…`): 102 tests in 11 suites passed initially,
  104 after the correction batch, exit 0, 2 known issues (D1 only). Suites: ScheduleStore,
  ScheduleBaseline, ScheduleLease, ScheduleDiagnostics, ScheduleDiagnosticLog,
  ScheduleDiagnosticsPresentation, ScheduleReconciliation (new), ScreenLiveLease,
  PlaybackScoreRefresh, PlaybackScoreDemand, GamesPollDemand.
- Hosted tvOS (heavy gate, agent TV `8D12AB7B-…`, scheme `SpotterTV`): TVGamesTimelineLeaseTests
  10 tests passed, exit 0. No other `SpotterTVTests` suite references `ScheduleStore` or poll
  coverage (checked by search); the shared store compiles into the TV target there.
- `git diff --check` clean; scoped `aft_inspect` in the handoff.

Correction batch (verifier blocker + 3 advisories):
- Blocker: accepted branch fell back to the stored copy when `mergingLiveUpdate` rejected the
  transition (accepted scheduled vs live discovery), dropping discovery status/metadata and
  publishing a no-op. Fixed by carrying accepted play explicitly onto discovery identity
  (`carryingAcceptedPlay`); genuine identity mismatch still lets discovery win (row 2 sub-case).
- Advisory 2: accepted final vs older discovery final now decided by generation (row 4).
- Advisory 3: `adoptableScore` rejects non-numeric junk (row 10).
RED (pre-fix, package seam): the 4 new `ScheduleMergeTeamIDTests` failed with 7 issues
(blocker metadata dropped ×3, accepted-final overwritten ×2, mismatch copy kept ×1, junk
score adopted ×1). GREEN after fix: focused 40 passed; full package/hosted/tvOS counts above.

## Acceptance mapping (#05)

- [x] Fast correct update survives late/omitting/stale atomic discovery in both completion
  orders (rows 2, 5); next full refresh after a poll reconciles by generation (row 3); a new
  valid final applies (row 4).
- [x] Stale live/pre never revives a confirmed final (row 1, D2 flipped at package + hosted seams).
- [x] Valid corrections remain possible: reduced scores (poll and later discovery), added
  time/clock, rescheduling, postponement, cancellation — wholesale when uncovered or
  later-started (rows 3, 10; wholesale pin test). Ambiguous cases documented above; no
  highest-score/clock or blind source preference.
- [x] Successful broad omission of a covered active game retains it, bounded to windows/status;
  genuine removal/expiry still drops it; no resurrection of cancelled/superseded work (rows 7–8).
- [x] Stale counters count eligible completed poll omissions/uncovered merges once, never full
  refreshes (rows 7, 9). Memory-only state; #01 snapshot, diagnostics and generation fences retained.
- [x] Sparse-score advisory (row 10) and uncovered-poll advisory (row 9) through real store + merge.
- [x] Concurrent supersession / last-lease-loss with held responses; deterministic gate
  continuations, no sleeps. No new fetches.
- [x] `odd/tasks/scoreboard-first-baseline.md` D2/D3 deviation text refreshed by parent to
  record the #05 fix.
