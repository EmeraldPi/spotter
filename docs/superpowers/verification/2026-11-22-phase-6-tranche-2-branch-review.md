# Phase 6 Tranche 2: whole-branch review (Phases 1–6)

Base: empty tree `4b825dc…`, HEAD `719155c`. Reviewer: `openai/gpt-6-luna#max` (as assigned, no substitution needed), read-only, session `ses_dfa02e583ffegz9Bs33OpCArtm`. Reviewer verdict: **Request changes** (five P2, no P0/P1). The reviewer ran nothing (read-only); no build/test evidence is claimed here.

## rules-check (`scripts/rules-check.sh`)

12 PASS + 1 INFO, exit 0. INFO: 14 `URL(string:)!` / `try!` sites in production code (not triaged individually; reviewer found no crash-risk finding).

## Findings

| Finding | Area | file:line | Severity | Fix-class (fix boundary) | Disposition |
|---|---|---|---|---|---|
| XMLTV written/inflated as plaintext in the work dir; channel icon URLs may carry credentials; a crash skips the cleanup defer until the next `SourceLoader.init` sweep | IPTVKit | `SourceLoader.swift:130-171`, `XMLTVParser.swift:63-66` | P2 | No: the guide body is documented as credential-free by decision (2026-11-19) and the sweep already bounds exposure; encrypting temp XMLTV is a design change | Recorded; owner decision needed |
| Rollback failures are reported but not recoverable: failed add can orphan secrets/cache with no `pendingDeletions` record; failed update rollback may restore old metadata with new secrets | Stores | `SourcesStore.swift:193-200, 231-251, 336-340` | P2 | No: needs a pending-cleanup design across add/update, larger than one task | Recorded; owner decision needed |
| `ChannelLogoCache`: 1 MiB per image but only an entry-count cap; no downsampling, so decoded memory can balloon | Features | `ChannelLogoCache.swift:8-9, 40-68` | P2 | No: needs a decode/downsample approach and a measured budget | Recorded; owner decision needed |
| `SPOTTER_TEST_DESTINATION` unvalidated, so it could run tests on an owner simulator | scripts | `scripts/test.sh:7, 26-29` | P2 | **Yes**: small, local, verifiable | **Fixed** (round 1 was a denylist; fix round 1 made it an allowlist: the destination must contain `id=0F9489BB-B851-4084-BD4B-AD441DFB84C5` exactly, so owner UDIDs in any case, `name=iPhone 18 Pro` and `booted` all exit 2 before any work; verified by direct runs, see task-10 report; not added to rules-check.sh to keep its 12 PASS + 1 INFO contract) |
| Legacy plaintext `guide.json` removed only when that source's cache is read; disabled sources never read it | Storage | `SourceLibrary.swift:137-143`, `SourcesStore.swift:366-389` | P2 conditional | No: probably unreachable after the bundle-ID change (fresh container) | Recorded |

No hard-rule, concurrency, Swift Testing hygiene or Decision-log contradiction findings were raised.

**Follow-up (final fix wave):** the Keychain legacy-migration concern (cross-service copy/delete in `KeychainSecretStore`) is **resolved by removal**: the owner removed the migration entirely, keeping only the `com.emeraldpi.spotter.secrets` default.
