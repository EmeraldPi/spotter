# Phase 6 Hardening — Design

Date: 2026-11-22
Status: Draft (owner approval pending)
Roadmap: `docs/superpowers/plans/2026-11-17-spotter-roadmap.md` Phase 6

## 1. Intent and why

Phase 6 hardens `main` for sustained use with no store action. No TestFlight, no App Store Connect work, no submission. The app already does the whole job (schedule → match → play → multiview → search → settings → about); what remains is proving it is private, accessible, robust on huge playlists, and clean under review.

Why now: Phase 5 was marked Done 2026-11-22 with an explicit deferred-to-Phase-6 list, plus ghost-guard preview/real-world leftovers and a known Release-bundling wart (Preview Content JSON fixtures ship in Release). Doing this on hardened `main` keeps tvOS (Phase 7) on a trustworthy base.

## 2. Goals, non-goals, anti-goals

**Goals (hardened main)**
- Privacy: manifest check passes; no data leaves the device except ESPN, user IPTV/EPG servers, ESPN logos, playlist-listed channel logos (memory-only private loader). No analytics/crash/backend. Secrets stay in Keychain.
- Correctness: Preview Content fixtures excluded from Release; error/empty states coherent; source-disabled-mid-search race closed; search no-streams prefill edges beyond the happy path; discovery-fallback banner + Diagnostics behavior confirmed for a real outage as far as offline testing allows.
- Accessibility + adaptation: VoiceOver / Dynamic Type / large-text audit; nil-logo contrast; dark-over-light-system proof; iPad + landscape; About external-link taps + long-license scrolling.
- Performance confidence: 100k-channel library stays bounded (50-row cap) with no keystroke lag claim beyond the existing 50k-channel field report unless the owner orders a formal Instruments run.
- Eligibility audit only: `app-store-review` skill audit runs, findings recorded; no submission work.
- Whole-branch review of the Phase 1–5 + ghost-guard tree.

**Non-goals**
- No TestFlight setup, no App Store submission, no Connect metadata/screenshots/review notes.
- No formal Instruments profiling unless the owner orders it (the 50k-channel field report stands in).
- No live-network unit tests; no real 3rd/4th concurrent decodes beyond existing fake-driver coverage.
- No tvOS work (Phase 7, separate design pass).

**Anti-goal**
- Chasing store approval or changing product behavior to please review. If the audit finds an eligibility blocker, we record it and fix only what keeps `main` honest.

## 3. Constraints

- Branch `openchamber/phase-6-hardening` from `main`; file-system-synchronized groups (add files on disk, not in pbxproj); one type per file; small structs, no computed-property sub-views.
- Swift 6.4 strict concurrency, `@Observable` + `@MainActor` stores, async/await, FormatStyle, Dynamic Type, no GCD, `Task.sleep(for:)`, `localizedStandardContains` for filtering.
- Hard rules unchanged: no Rivulet code, AetherEngine from `docs/api.md` only (product `AetherEngine` only, dynamic FFmpeg), no data leaves device, secrets in Keychain, no new third-party deps without asking, no VOD/DVR/guide-grid hooks, `SpotterKit` stays UIKit-free.
- Simulator discipline unchanged: clean installs + screenshots only on agent simulator `0F9489BB-B851-4084-BD4B-AD441DFB84C5`; in-place `simctl install` mirror to owner iPhone `E4622C39-E9F0-40EE-A185-74893B668F50`; never uninstall/erase owner sims.
- Release recipe must stay green: Release build + `strings` demo-flag check + 9 license hashes + lockfile tuples + one dynamic FFmpeg set + engine manifest (Phase 5 / ghost-guard verification pattern).
- DEBUG launch flags stay compiled out of Release (`swiftc` no-DEBUG check pattern).

## 4. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **Chosen** | **Two tranches: Tranche 1 correctness, then Tranche 2 UX/perf/audit** | Each tranche is plannable, reviewable and committable on its own; correctness lands first and UX builds on it. Costs two plan + adversarial-review cycles. |
| Rejected | Single hardening pass (all items in one plan) | One cycle and fastest on paper, but the batch is too big to review well (privacy + races + a11y + iPad + perf + audit + whole-branch). Rejected for reviewability. |
| Rejected | Audit-first, then fix | Evidence-driven, but the audit itself needs the Release/privacy/perf facts Tranche 1 produces; it delays fixes and still misses interaction bugs. Rejected as the opener (audit still runs inside Tranche 2). |

Picked two tranches because the owner chose it on 2026-11-22 and because it matches the risk order: prove the app is private and correct before polishing how it reads and adapts.

Planner: `anthropic/opus` per owner instruction (overrides standing `openai/gpt-6.2-sol#max` for Phase 6 only). Adversarial gate stays `opencode-go/gemini-4-argon` unless the owner says otherwise. Coders/reviewers per standing assignments (Sonnet 5.5 / GPT-6 Luna max).

## 5. The parts as decided

Order: Tranche 1, then Tranche 2. Each tranche gets its own plan file written at its start from the code as it is, executed with `subagent-driven-development`, adversarial-reviewed before owner sign-off. Cadence (builder call): this design is approved once; then Tranche 1 plan (draft → adversarial review → owner sign-off → implement) lands first; Tranche 2 planning starts from the landed Tranche 1 code. No parallel planning.

### Tranche 1 — Correctness (private + correct)

1. Privacy manifest check: verify app + engine manifests present, required-reason APIs declared, no tracking; confirm no URLCache/cookies for source traffic, channel logos memory-only, credentialed bodies never via `download(for:)`.
2. Release hygiene: exclude Phase-1 Preview Content JSON fixtures (`header-nba.json`, `header-soccer-discovery.json`) from Release `Spotter.app`; keep Debug previews working; re-prove Release recipe (build, no demo strings, 9 license hashes, lockfile tuples, one FFmpeg set + manifest).
3. Source-disabled-mid-search race (Phase 5 item 5): the spec is Phase 5 Task 6 behavior — a changed enabled set synchronously filters the published ≤50 rows, drops both channel caches (query cache + source-only snapshot), re-filters loaded content by enabled IDs, and reuses same-key in-flight work. Pushed detail/playback from a now-disabled source is refused by coordinator validation (`.sourceUnavailable`, no engine). Tranche 1 verifies and fixes to that spec; no new product behavior.
4. Search prefill edges (Phase 5 item 2 beyond happy path): no-streams → prefill and same-query reopen after a pushed detail, including plain demo mode. Copy/flows authority (builder call): the planner defines minimal copy and flows consistent with existing strings and tone; the owner reviews them at plan sign-off. No new copy families without need.
5. Error/empty-state pass: schedule failures, empty schedule, no-source banner, no-match game page, empty search, disabled-source playback refusal (`.sourceUnavailable`, no engine), connection-cap messaging. Same copy authority as item 4.
6. Discovery-fallback real-outage behavior as far as offline testing allows: banner stays, Diagnostics shows both legs, report rows + redacted labels. Proof standard (builder call): offline scripted-loader failure injection plus bounded-rows tests suffice; what only a real outage can prove is recorded and does not gate Done unless the owner orders a live check.
7. Ghost-guard leftovers that are code, not previews: confirm `Game.isLive(at:)` choke-point discipline in any touched code; lightning-delay and stale-render tolerances recorded as accepted risks.

### Tranche 2 — UX, perf confidence, audit

1. Accessibility audit: VoiceOver labels/traits/actions, focus restoration, Dynamic Type + large text (incl. ghost/diagnostics previews at accessibility sizes), no `GeometryReader`-where-avoidable regressions.
2. Visual correctness: nil-logo light badges + dark-gradient logos; dark-over-light-system proof (light simulator or forced appearance capture — the gap Phase 5 left); active-Multiview dark chrome vs empty-state inheritance; player intentional `.dark` retained.
3. Adaptation: iPad + landscape for Games/Search/Settings/About/Multiview; toolbar pill + tab-bar behavior preserved.
4. About: external-link taps, long-license scrolling, large text; internal navigation already verified.
5. Perf confidence: 100k-channel scale reasoning + bounded-rows proof. Proof standard (builder call): offline scale tests suffice; no formal Instruments run unless the owner orders it (the 50k-channel field report stands in) and it does not gate Done unless ordered.
6. `app-store-review` eligibility audit (audit only) + whole-branch review across Phases 1–5 + ghost-guard; findings recorded, no submission work.

Evidence pattern (both tranches): `docs/superpowers/verification/2026-11-22-phase-6-tranche-N.md` with command table, screenshot table, and pending/owner-checks section; update `AGENTS.md` Status/Decision/Gotchas in the same commits.

**Done rule (owner-decided 2026-11-22):** a tranche is Done only when the owner accepts its evidence. Agent-landed code with recorded pendings is not Done. Real-outage and Instruments items never gate Done unless the owner orders them; otherwise they stay as recorded pendings.

**Fix-vs-record boundary (owner-decided 2026-11-22):** Phase 6 fixes crashes, data loss, privacy/secret leaks, and correctness bugs. Everything else the audits surface (store-pleasing changes, copy nits, non-blocking a11y polish beyond the tranche scope) is recorded and deferred.

**Verification matrix (owner-decided 2026-11-22):** the agent proves what the agent iPhone simulator can — dark/light appearance (forced appearance for dark-over-light), large text, iPhone landscape, plus code/tests. The owner covers iPad + VoiceOver + About external-link taps (and any real-device feel). No clean installs on owner sims; no new agent iPad sim.

## 6. Left to the builder (planner)

- Exact task split and file-level seams inside each tranche (from the code as it is at tranche start).
- Whether the Preview Content exclusion is a build-setting scoping fix, a target-membership fix, or a resource-copy fix — decide from the project as built.
- Screenshot capture list per tranche within the simulator discipline above.
- Any new DEBUG preview factories follow the existing `Preview Content` + `#if DEBUG` + standalone-`swiftc` pattern; no new launch-flag families without owner need.
