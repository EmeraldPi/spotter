# Sync diagnostics verification

Status: implementation complete on local `main`, not pushed. **Verification pending owner checks below.**
Provenance: the owner device showed `Syncing…` stuck for 2+ minutes (iCloud Drive on, schema deployed, toggle
retried). Tracing showed `Syncing…` is the engine's first-handshake gate (`initialSyncSeen == false`), and nothing
in the app could say which gate was stuck. This record covers the diagnostics screen built to expose it.

## What it is

- Settings gains a "Sync Diagnostics" row (after Diagnostics, iOS + tvOS) pushing a read-only, redacted snapshot:
  Status (toggle, footer, account, first-handshake seen/not, last synced), Local state (pending/deferred/awaiting/
  uploads/conflicts/restored/push-hold counts), Key-Value Store (which of the 3 fixed keys are present),
  Secrets transport (last fetch, last subscribe, container, production-vs-development note). A stuck first
  handshake shows the waiting-help footer naming the exact checks (Drive, network, relaunch).
- Recording is behavior-preserving: the two `try?` sites (`fetchAll`, `subscribe`) now classify the already-
  swallowed error into a reason class + timestamp. Nothing new is thrown, retried, or awaited.
- No secret, record, URL, or Error ever reaches the snapshot or any formatted string (pinned by test).

## Files

- `SpotterKit/Sources/CloudSync/SyncEngine.swift`: `hasSeenInitialSync`, `lastSyncedAt`, `accountState` accessors.
- `Spotter/Stores/SyncCoordinator.swift`: stored `now` clock; subscribe sites report via `subscribeForPush()`.
- `Spotter/Stores/SyncCoordinator+Secrets.swift`: `pullSecrets` records fetch outcome.
- `Spotter/Stores/SyncCoordinator+Diagnostics.swift` (new): recording helpers, reason mapping, `diagnosticsSnapshot()`.
- `Spotter/Features/Diagnostics/`: `SyncDiagnosticsSnapshot`, `SyncCloudCallReport`, `SyncDiagnosticsRow`,
  `SyncDiagnosticsSection`, `SyncDiagnosticsPresentation` (pure copy), `SyncDiagnosticsView` (iOS).
- `SpotterTV/Features/Diagnostics/TVSyncDiagnosticsView.swift` (new): focusable-row mirror, no text selection.
- `Spotter/Features/Settings/SettingsRoute.swift`, `SettingsView.swift`, `SpotterTV/.../TVSettingsView.swift`:
  `syncDiagnostics` route + rows (after Diagnostics, so existing focus paths hold).
- `Spotter.xcodeproj/project.pbxproj`: 6 shared files join the `…0104` TV exception set (the iOS view stays out,
  mirroring `ScheduleDiagnosticsView`).
- `Spotter/Preview Content/SyncPreviewData.swift` (DEBUG): 4 fixed diagnostics snapshots incl. the stuck state.
- `SpotterTests/SyncDiagnosticsTests.swift` (new, hosted): stuck-state pin, joined-state pin, offline fetch/subscribe
  failure capture, reason mapping, no-secret-in-strings with a real password + token on device.
- `SpotterTests/PrivacyManifestTests.swift`: entitlement pin learns the tvOS `aps-environment = development`
  allowance; iOS carrying it (or tvOS carrying any other value) still fails.
- `scripts/release-check.sh`: entitlements check encodes iOS-exactly-four vs tvOS-four-plus-push.

## Gates (final code SHA filled at commit)

- Package: `swift test --package-path SpotterKit` exit 0.
- Hosted: `scripts/test.sh` 694 tests / 92 suites pass (exit 148 = owner-simulator mirror only, as usual).
- tvOS: `scripts/test-tv.sh` exit 0 on units (98 functions / 98 executions pass), UI 84/85 with one
  environmental flake: `TVPlayerUITests/testMenuOnTheChooserReturnsToThePlayer` stalled 5m01s on "controls did not
  return with the playing control" (player chooser; untouched by this change). Isolated rerun of the class:
  9/9 pass, 0 failed. Gated classes NOT RUN (spike, loopback, assistive), as usual.
- `release-check.sh`: 17 PASS. `rules-check.sh`: 22 PASS + 1 INFO (unchanged).
- tvOS Release build (via release-check) succeeds with the new exception-set members.

## Owner checks (device)

1. On the stuck phone: Settings → Sync Diagnostics. Expected while stuck: Status `Syncing…`, account Signed in,
   handshake "Not seen yet", footer with the waiting help. Reboot the phone, relaunch, recheck: handshake Seen,
   keys present, Status "Up to date".
2. Copy review: every string in `SyncDiagnosticsPresentation` + the waiting footer is new and unreviewed.
3. VoiceOver pass over the new screen (iOS) and focus walk (tvOS): rows read as title + detail, in order.
