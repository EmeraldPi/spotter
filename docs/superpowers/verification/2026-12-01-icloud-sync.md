# iCloud sync — verification record (Tasks 0–10)

Status: implementation complete through Task 10 on branch `icloud-sync` (not merged); Tasks 11–12 (Settings UI) and the final-review fix wave pending. **Verification pending owner checks.** Gate run on base `726516b` + the Task 10 working tree (committed as `chore(sync): iCloud KVS and CloudKit entitlements, privacy policy, gate checks`).

## Gate results (automated)

| Gate | Result |
|---|---|
| `swift test --package-path SpotterKit` | exit 0; 11 runs, **1260** tests (95+28+14+49+27+11+323+83+158+105+367) |
| `scripts/test.sh` | hosted **671 tests / 88 suites** passed (`TEST SUCCEEDED`); exit **148** = tests passed, mirroring to the owner iPhone failed ("Invalid device", documented environment limit) |
| `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh` | exit **0**; tv-unit 71 functions / 92 executions; tv-ui 78 / 78; spike, loopback, assistive NOT RUN (gated) |
| `scripts/release-check.sh "$(mktemp -d)"` | exit 0; **17 PASS** (9 iOS + 6 tv + `entitlements-files` + `entitlements-build-settings`) |
| `scripts/rules-check.sh` | exit 0; **22 PASS + 1 INFO** (+ `kvs-single-adapter`, `ck-single-adapter`, `keychain-sync-scope`, `no-userdefaults`) |

Task 10 test evidence: `PrivacyManifestTests` 5 tests (3 new). RED: with the KVS identifier mutated to `$(CFBundleIdentifier)` the pin test failed; GREEN with the real file. Gate negative controls (disposable tree copy, one injected line each): `NSUbiquitousKeyValueStore` → only `kvs-single-adapter` fails; `CKRecord` and `CKDatabase` → only `ck-single-adapter`; `kSecAttrSynchronizable` → only `keychain-sync-scope`; `UserDefaults` → only `no-userdefaults`; the clean copy 0 FAIL. `release-check` probes: an extra `CloudDocuments` service fails `entitlements-files`; `-SpotterSyncDemo` in a binary fails `demo-strings`.

Deviation: `keychain-sync-scope` also allowlists `SecurityKeychainBackend.swift` and `InMemoryKeychainBackend.swift` (they only read the attribute back / interpret it for the fake; every query is BUILT in `KeychainQuery.swift`).

## Claims: automated / owner / gap

| Claim | Automated | Owner | Gap |
|---|---|---|---|
| Both app targets carry exactly the four entitlement keys (KVS id `$(TeamIdentifierPrefix)com.emeraldpi.spotter`, container `iCloud.com.emeraldpi.spotter`, CloudKit only, default keychain group) | `PrivacyManifestTests` + `entitlements-files` | — | — |
| Debug and Release `CODE_SIGN_ENTITLEMENTS` set on Spotter and SpotterTV; files not treated as resources | `entitlements-build-settings`, Release builds green | — | — |
| Effective entitlements on a signed build, matching profiles | — | Owner check 7 (Xcode Cloud archive) | Simulator builds carry entitlements as simulated only |
| `PrivacyInfo.xcprivacy` unchanged; no `UserDefaults` | manifest tests, `no-userdefaults`, grep of `@AppStorage`/`@SceneStorage` empty | — | — |
| KVS / CloudKit / Keychain-sync confined to their adapters | `kvs-single-adapter`, `ck-single-adapter`, `keychain-sync-scope` | — | — |
| No demo flag leaks into Release | `demo-strings`, `tv-demo-strings` (`-SpotterSyncDemo` in pattern; the flag itself arrives with Tasks 11–12) | — | — |
| `PRIVACY.md` D2 text (what syncs incl. credentials in the user's own iCloud, ADP caveat, off per device, local vs already-synced copies), Effective 2026-12-02 | review of text | Owner accepts text + App Store privacy disclosure | — |
| Merge, clock, engine, secrets, store hooks, coordinator behavior | package + hosted suites above | Items 1–6 below | Real KVS latency/throttling, real quota, real account switch, clock skew (D6/R1), blind-blind silent convergence (pinned as deterministic LWW), legitimate cross-account tombstone propagation (accepted LWW), keyless-initial-sync posting behavior on a real device |

## Owner device checklist (non-gating; real devices, same Apple ID)

0. **Before any merged build:** enable the iCloud capability (KVS + CloudKit container `iCloud.com.emeraldpi.spotter`) on `com.emeraldpi.spotter` in the Developer portal; Xcode Cloud's managed profiles then regenerate.
1. iPhone adds a source → iPad AND Apple TV show it playable with no manual entry (CloudKit secret arrival; the TV writes its local Keychain). Manual TV entry stays as fallback and must not duplicate the row.
2. Offline rename on both sides → one conflict row; resolution converges.
3. Delete with sync ON removes everywhere including secrets; with sync OFF removes locally only.
4. Sign out works locally; sign-in resumes pull-only then edit (D4).
5. Upgrade keeps every source playable (migration report).
6. TV purge/reinstall restores list + secrets and re-downloads.
7. Xcode Cloud TestFlight build signs with KVS + CloudKit entitlements (re-check on the signed archive).
8. **Before release:** deploy the CloudKit schema Development → Production in the CloudKit Dashboard — record type `SpotterSourceSecret`, encrypted `payload` field, queryable index on `sourceID` — then verify iPhone → TV secret delivery on a production-signed (TestFlight) build. The Development schema is not what TestFlight/App Store builds use.

No archive, export or upload was run; no Developer-portal change was made.
