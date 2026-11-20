# Playlist Loading Progress — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While a source's channels load (adding, editing or refreshing), show live progress — an exact running channel count, a real percentage when the size is known, a bar against last time's count on refreshes, and a visible wait while the provider prepares the playlist — plus a one-retry guard against panel throttling and a suggestion to use Xtream when an M3U address is really an Xtream export.

**Architecture:** `IPTVKit` gains a `LoadProgress` value and an optional progress callback on `SourceLoader.loadChannels`. Xtream's `get_live_streams` moves from `data(for:)` to the pull-driven `bytes(for:)` stream with a small JSON object counter; the M3U parser reports its running count and bytes. `SourcesStore` publishes the progress of the current add/edit check and of each refresh; one `LoadProgressView` renders it in the add/edit sheet and in the Sources list.

**Tech Stack:** Swift 6.4 / Swift 6 mode, SwiftUI iOS 26, Swift Testing, Foundation. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-11-20-playlist-progress-design.md` (approved 2026-11-20; it extends `docs/superpowers/specs/2026-11-17-spotter-design.md` §6.2 / §7.5) · **Rules:** `AGENTS.md` (hard rules, Gotchas — especially the simulator rules)

## Global Constraints

- Swift 6 mode, strict concurrency, no new warnings; one type per file; nothing in `SpotterKit` imports UIKit.
- Secrets: progress values never carry URLs, names or credentials (counts and byte totals only). Nothing new is persisted; progress is in memory only.
- Heavy work stays off the main actor (`@concurrent`); progress callbacks are `@Sendable` and are delivered to the main actor by the store.
- Progress updates reach the UI at most **10 per second** per load, plus one final update per phase change.
- Exact counts only: no estimated or guessed totals. The only "about" number is last time's real count.
- Tests: Swift Testing, synthetic chunked streams and stubs only, no live network. Use suite-level `-only-testing:` filters and check counts.
- Simulators (AGENTS.md): clean installs and screenshots only on "Spotter Agent (iPhone 18 Pro)" `0F9489BB-B851-4084-BD4B-AD441DFB84C5`; every installed build also goes in place to the owner's iPhone 18 Pro `E4622C39-E9F0-40EE-A185-74893B668F50` via `xcrun simctl install` only — never uninstall or erase there.
- User-facing copy exactly as written here. Commit after each task with a conventional message; never `git stash`.

## Review Focus

1. **Bytes split anywhere.** The Xtream counter must give the exact object count when chunk boundaries fall inside strings, inside escapes (`\"`, `\\`, `é`), between `{` and its contents, or inside numbers; braces inside string values (`"name":"{Live}"`) never count. → Task 1 tests.
2. **Throttled panel.** A tiny 2xx non-array reply to `get_live_streams` (e.g. 483 bytes of `{"user_info":…}`) triggers exactly one retry after the pause; a second bad reply gives today's error; cancellation during the pause stops at once. → Task 1 tests.
3. **No size, then size.** Xtream (chunked, no `Content-Length`) never shows a percentage; M3U with `Content-Length` shows bytes-based percent that never exceeds 100 % even if the server sends more than it announced. → Tasks 1 and 3 tests.
4. **Last time's count is wrong.** Refreshing a source whose previous count was 1,000 that now returns 55,000: the bar holds at 99 % until it passes 1,000, then turns indeterminate — never stalls, never goes backwards. → Task 3 tests.
5. **Leaving mid-load.** Cancelling the sheet, disabling or deleting a source mid-refresh clears its progress immediately and never leaves a stale bar on the row. → Task 3 tests.

---

## File Structure

```
SpotterKit/Sources/IPTVKit/LoadProgress.swift               progress value (Task 1)
SpotterKit/Sources/IPTVKit/ProgressThrottle.swift           ≤ 10 updates/s gate (Task 1)
SpotterKit/Sources/IPTVKit/XtreamJSONCounter.swift          streaming depth-1 object counter (Task 1)
SpotterKit/Sources/IPTVKit/XtreamClient.swift               streams via bytes(for:), retry once, progress (Task 1)
SpotterKit/Sources/IPTVKit/M3UParser.swift, M3ULineSplitter.swift   running count + bytes (Task 1)
SpotterKit/Sources/IPTVKit/SourceLoader.swift               progress parameter; playlist timeout 300 s (Task 1)
SpotterKit/Tests/SpotterNetworkingTests/HangingProtocol.swift   synchronize `stopped` (Task 1, carry-over)
SpotterKit/Sources/IPTVKit/XtreamExportURL.swift            Xtream-shaped M3U detection (Task 2)
Spotter/Features/Sources/XtreamSuggestion.swift, SourceEditorModel.swift, SourceEditorView.swift (Task 2)
SpotterKit/Tests/IPTVKitTests/StubLoader.swift               bytes(for:) + reply queues (Task 1)
Spotter/Stores/SourceLoading.swift, LiveSourceLoading.swift, SourcesStore.swift (Task 3)
Spotter/Preview Content/PreviewData.swift (PreviewSourceLoading), SpotterTests/StubSourceLoading.swift (Task 3)
Spotter/Features/Sources/LoadProgressView.swift, LoadProgressText.swift, SourceRow.swift, SourceStatusLine.swift,
  SourceEditorView.swift, SourceEditorModel.swift (Task 3)
SpotterTests/…, SpotterKit/Tests/IPTVKitTests/…           tests per task
```

---

### Task 1: Progress in the loaders, Xtream streaming count, throttle retry

**Interfaces:**
```swift
public struct LoadProgress: Sendable, Hashable {
  public enum Phase: Sendable, Hashable { case connecting, downloading, saving }
  public var phase: Phase
  public var kind: SourceKind
  public var channels: Int            // exact count received so far (M3U: after VOD/section filtering; Xtream: JSON objects)
  public var bytesReceived: Int64
  public var bytesExpected: Int64?    // Content-Length when > 0 AND the response is not compressed, else nil
  public var startedAt: ContinuousClock.Instant   // set once at .connecting and carried through every later update
  public init(phase:kind:channels:bytesReceived:bytesExpected:startedAt:)
  public static func connecting(_ kind: SourceKind, startedAt: ContinuousClock.Instant) -> LoadProgress   // channels 0, bytes 0, expected nil
}
public struct ProgressThrottle: Sendable {   // pure; owner passes `now`
  public init(minimumInterval: Duration = .milliseconds(100))
  public mutating func shouldEmit(at now: ContinuousClock.Instant, force: Bool = false) -> Bool
}
public struct XtreamJSONCounter: Sendable {
  /// Objects that open directly inside the top-level array. Counts only when the first non-whitespace byte
  /// (after an optional UTF-8 BOM) is `[`; for a top-level object (e.g. a throttled `{"user_info":…}` reply) it stays 0.
  public private(set) var objects: Int
  public init()
  public mutating func feed(_ chunk: Data)  // O(n), string- and escape-aware, any chunk boundary
}
// SourceLoader
public func loadChannels(_ configuration: SourceConfiguration, sourceID: SourceID,
                         progress: (@Sendable (LoadProgress) -> Void)? = nil) async throws -> ChannelLoad
// XtreamClient
public init(loader: any HTTPDataLoading, retryDelay: Duration = .seconds(2))
public func liveChannels(_:sourceID:account:progress:) // progress: (@Sendable (LoadProgress) -> Void)? = nil
// M3UParser
public static func parse(bytes: HTTPByteStream, sourceID: SourceID, expectedBytes: Int64?,
                         progress: (@Sendable (LoadProgress) -> Void)?) async throws -> M3UPlaylist
```
Rules:
- `loadChannels` emits `.connecting` (channels 0, `startedAt` = now) before the first request; every later update keeps that `startedAt`. M3U: once `bytes(for:)` returns, `.downloading` per chunk (throttled). `bytesExpected = response.expectedContentLength` when it is > 0 **and** the response's `Content-Encoding` header is absent or `identity` (URLSession decompresses transparently, so a compressed `Content-Length` is the wrong unit); otherwise nil. Xtream: auth and categories stay on `data(for:)`; `get_live_streams` uses `bytes(for:)`, accumulating `Data` and feeding the counter; `.downloading` per chunk (throttled). On success every load ends with one forced `.downloading` update whose count is the number of channels **returned** (`ChannelLoad.channels.count`, after section-header/VOD/invalid filtering) — never more than the last streamed count, so the number never jumps up; the app's `.saving` uses the same number. No final update is emitted for a reply that will be retried.
- Retry, `get_live_streams`: a 2xx reply that doesn't decode as a JSON array waits `retryDelay` (`Task.sleep(for:)`, cancellable) and retries once; the second attempt starts a fresh counter and its first update resets the count; a second bad reply maps as today (`nonJSONProblem`).
- Retry, `get_live_categories`: same single retry, but categories stay optional — a second bad reply or any failure still means "no groups" (`[:]`), never an error (today's behavior).
- The auth call is never retried. A non-2xx reply is not retried.
- Test stubs: `SpotterKit/Tests/IPTVKitTests/StubLoader.swift` currently throws from `bytes(for:)`; implement it (serve the matched rule's body in configurable chunks, default 4 KB) and let a rule hold a queue of replies consumed in order (for retry tests). Tests construct `XtreamClient(loader:retryDelay: .zero)` so existing tests (e.g. `streamsWrongShapeIsUnreachable`) stay fast.
- Playlist (M3U) request timeout becomes 300 s; API calls keep 20 s; guide downloads keep 120 s.
- Carry-over: `HangingProtocol.stopped` becomes a `Mutex<Bool>` from `Synchronization` (package platforms are iOS/tvOS/macOS 26, so it's available).

- [ ] **Step 1: Failing tests.**
  - `XtreamJSONCounterTests`: `[]` → 0; `{"user_info":{"auth":1}}` → 0; BOM + whitespace before `[` → counts; 3 objects → 3; nested objects/arrays inside entries don't count; braces and brackets inside strings don't count; escaped quotes and `\\` before a closing quote; every split position of a 3-object fixture (feed byte by byte and at each index) → 3; the real shape of an entry (`{"num":1,"name":"ESPN {HD}","stream_id":"7",…}`).
  - `ProgressThrottleTests`: first call emits; a call 50 ms later doesn't; 100 ms later does; `force` always emits.
  - `XtreamClientTests`: `liveStreamsReportProgressFromStream` (stub `bytes(for:)` yields the streams fixture in 7-byte chunks → progress counts are non-decreasing, and the last update equals the number of JSON objects in the fixture); `throttledStreamsReplyIsRetriedOnce` (first reply 483 bytes of `{"user_info":{}}`, second the fixture → channels returned, 2 requests, delay `.zero` in tests); `secondBadReplyKeepsTodaysError`; `categoriesFailureAfterRetryStillLoadsStreamsWithoutGroups`; `retriedStreamsCountRestartsFromZero`; `finalCountIsReturnedChannelsAfterFiltering` (fixture with section headers: final update == `channels.count` ≤ last streamed count); `authIsNeverRetried`; `cancellationDuringRetryDelayStops` (delay 10 s, cancel → `CancellationError` promptly, no second request).
  - `M3UParserTests`: `bytesProgressReportsRunningCount` (VOD entries excluded from the count; `bytesExpected` passed through; final update equals `playlist.channels.count`).
  - `SourceLoaderTests`: `.connecting` is the first update for both kinds and every update shares its `startedAt`; M3U request timeout is 300 (inspect the stub's recorded `URLRequest.timeoutInterval`); `compressedResponseHasNoExpectedBytes` (Content-Length 1000 + `Content-Encoding: gzip` → `bytesExpected == nil`); `identityResponseKeepsExpectedBytes`.
- [ ] **Step 2: Run** `swift test --package-path SpotterKit --filter "XtreamJSONCounter|ProgressThrottle|XtreamClient|M3UParser|SourceLoader"` → FAIL. Paste the tail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the full `swift test --package-path SpotterKit` → PASS, 0 `warning:` (stdout+stderr). Paste the tail.
- [ ] **Step 5: Commit** `feat(iptv): load progress, streamed Xtream channel count, throttle retry`

---

### Task 2: Suggest Xtream for Xtream-shaped M3U addresses

**Interfaces:**
```swift
public enum XtreamExportURL {
  /// Trims whitespace/newlines, parses; path's last component `get.php` (case-insensitive) with non-empty
  /// `username` and `password` query items (names case-insensitive). Server = the URL minus `get.php` and the query,
  /// passed through `XtreamServer.normalize` (so base paths like `/portal`, ports and IPv6 match how Xtream sources
  /// are stored). Otherwise nil.
  public static func credentials(in text: String) -> (server: URL, username: String, password: String)?
}
// SourceEditorModel (add mode, kind .m3u only)
var xtreamSuggestion: Bool { get }   // true when draft.m3uURL parses and XtreamExportURL finds credentials
func useXtreamInstead()              // kind = .xtream; fills xtreamServer/Username/Password; clears m3uURL; keeps name & guide override
```
UI (`XtreamSuggestion` view, below the Playlist URL field when `xtreamSuggestion`): text "This looks like an Xtream account. Use the faster live-only connection?" and a `Button("Use Xtream")`. Never automatic; the user still taps Add.

- [ ] **Step 1: Failing tests.** `XtreamExportURLTests`: the owner-shaped URL `http://h.example.com:8080/get.php?username=u&password=p&type=m3u_plus&output=ts` → server `http://h.example.com:8080`, `u`, `p`; https; uppercase `GET.PHP` and `USERNAME=`; leading/trailing spaces and a trailing newline; a base path `http://h.example.com:8080/portal/get.php?…` → server `http://h.example.com:8080/portal`; missing or empty password → nil; `/playlist.m3u` → nil; percent-encoded password decoded. `SourceEditorModelTests`: suggestion only in add mode with kind `.m3u`; `useXtreamInstead()` fills fields and clears the URL.
- [ ] **Step 2–4:** RED (paste tail) → implement → GREEN via `scripts/test.sh` (0 project warnings).
- [ ] **Step 5: Commit** `feat(sources): suggest Xtream for Xtream-export playlist addresses`

---

### Task 3: Progress in the store and the UI

**Interfaces:**
```swift
// SourceLoading / LiveSourceLoading
func loadChannels(_ configuration: SourceConfiguration, sourceID: SourceID,
                  progress: (@Sendable (LoadProgress) -> Void)?) async throws -> ChannelLoad
// SourceLoading gets a protocol extension `loadChannels(_:sourceID:)` forwarding `progress: nil`, so call sites and
// conformers stay small; update every conformer: LiveSourceLoading, SpotterTests' StubSourceLoading (record and
// replay progress), and PreviewSourceLoading in `Spotter/Preview Content/PreviewData.swift`.
// SourcesStore
private(set) var checkProgress: LoadProgress?           // the add/edit validation in flight (one sheet at a time)
private(set) var refreshProgress: [SourceID: LoadProgress]
func previousChannelCount(for id: SourceID) -> Int?     // statuses[id]?.channelCount when > 0
// SourceEditorModel exposes what the sheet needs (the view only holds the model):
var checkProgress: LoadProgress? { get }                // store.checkProgress while this model's submit is running
var previousChannelCount: Int? { get }                  // edit mode only
// LoadProgressText (pure, own file)
struct LoadProgressText: Equatable { let primary: String; let secondary: String?; let fraction: Double?; let isIndeterminate: Bool }
static func make(_ progress: LoadProgress, previousCount: Int?, elapsed: Duration) -> LoadProgressText
```
Rules:
- **Check token.** Each add/update validation gets a fresh `checkToken: UUID`; starting a new check or cancelling one (the editor's Cancel/onDisappear → a new `SourcesStore.cancelCheck()`) replaces the token and sets `checkProgress = nil` synchronously. Progress callbacks and the final clear only touch `checkProgress` while their token is current, so a cancelled check that's still unwinding can never wipe or overwrite a newer sheet's progress.
- **Refresh scope.** `refreshProgress[id]` is set and cleared only inside the channels step (`refreshChannels(_:token:)`), guarded by the existing refresh token; guide-only refreshes (including the one `add` starts right after committing) never create it. Disable/delete clear it synchronously.
- The store hops each callback onto the main actor and drops it if the token no longer matches. After `loadChannels` returns and before the commit/cache write, it sets `.saving` with the returned channel count. It clears the progress when the load ends for any reason (success, failure, cancel, disable, delete).
- Writes to `checkProgress` / `refreshProgress` are skipped when the value is unchanged (AGENTS Gotcha: `@Observable` notifies on equal assignments).
- `LoadProgressText.make` copy (numbers with `.formatted(.number)` grouping; bytes with `.formatted(.byteCount(style: .file))`; elapsed `m:ss`):

  | State | primary | secondary | fraction |
  |---|---|---|---|
  | `.connecting`, elapsed < 5 s | "Connecting…" | nil | nil (indeterminate) |
  | `.connecting`, ≥ 5 s, M3U | "Waiting for the provider to prepare the playlist… 0:42" | nil | nil |
  | `.connecting`, ≥ 5 s, Xtream | "Waiting for the provider… 0:42" | nil | nil |
  | `.downloading`, `bytesExpected` known | "Downloading playlist… 12% (52 MB of 430 MB)" | "16,187 channels" | bytes fraction, max 1.0 |
  | `.downloading`, previous count known, count < previous | "Downloading channels… 27,412" | "27,412 of about 55,300" | min(count/previous, 0.99) |
  | `.downloading`, otherwise | "Downloading channels… 27,412" | "9.4 MB" | nil (indeterminate) |
  | `.saving` | "Saving 55,299 channels…" | nil | nil |

  (Percent = `Int(fraction * 100)` floored. Previous count is used only when `bytesExpected` is nil and is shown exactly — `"about \(previous.formatted(.number))"`, never rounded. Elapsed = whole seconds since `startedAt`, shown `m:ss` with two-digit seconds, e.g. `0:42`, `12:05`. Tests use decimal byte counts — 52_000_000 → "52 MB", 9_400_000 → "9.4 MB".)
- `LoadProgressView` (own file) is stateless: elapsed comes from `progress.startedAt`, so list cell reuse or scrolling never resets the clock. `TimelineView(.periodic(from: .now, by: 1))` only while `.connecting`. Shows primary, secondary (`.secondary` style) and a `ProgressView(value:)` when `fraction` is non-nil, else an indeterminate `ProgressView()`. One accessibility element: label = primary, value = secondary, with `.accessibilityAddTraits(.updatesFrequently)` so VoiceOver polls instead of interrupting on every update.
- **Sheet:** replaces `ProgressView("Checking…")` with `LoadProgressView(progress: model.checkProgress ?? .connecting(model.draft.kind, startedAt: submitStart), previousCount: model.previousChannelCount)`, full width in the existing section.
- **Sources row:** while `refreshProgress[id]` exists, the row hides its trailing spinner and `SourceStatusLine`'s "Loading channels…" line, and shows `LoadProgressView` full width below the name inside the row's main `VStack` — primary, secondary (kept: the channel count is the point) and the bar. Otherwise the row is unchanged (today's spinner while only the guide refreshes).

- [ ] **Step 1: Failing tests.**
  - `LoadProgressTextTests`: every row of the table (exact strings); fraction never > 1.0 when bytes exceed `bytesExpected`; Review Focus 4 (previous 1,000: 999 → 0.99, 1,000 → indeterminate, 55,000 → indeterminate).
  - `SourcesStoreTests`: `checkProgressFlowsDuringAdd` (stub loading emits connecting → downloading ×3 → returns; store shows them in order, then `.saving`, then nil after add returns); `refreshProgressClearsOnDisable` and `…OnDelete` (Review Focus 5); `cancelledCheckClearsProgress`; `staleCallbackAfterCancelIsDropped`; `cancelledCheckCannotClearANewerCheck` (check A suspended in the stub, cancel, start check B, release A → B's progress intact); `guideOnlyRefreshHasNoChannelProgress`; `previousChannelCountComesFromStatus`.
- [ ] **Step 2: Run** `scripts/test.sh` (suite-level filters) → FAIL. Paste the tail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `scripts/test.sh` → PASS (BUILD/TEST SUCCEEDED, 0 project warnings). Then on the agent simulator only, a DEBUG preview check: add previews "Progress – connecting", "– Xtream downloading", "– M3U percent", "– refresh bar", "– saving" in `LoadProgressView.swift`; render them via the Xcode MCP `RenderPreview` if reachable, otherwise add a DEBUG launch argument `-SpotterProgressDemo` that shows a list of the five states and take one clean-install screenshot `docs/screenshots/playlist-progress/states.png` on `0F9489BB-B851-4084-BD4B-AD441DFB84C5`. Install the build in place on the owner's iPhone `E4622C39-E9F0-40EE-A185-74893B668F50`. Describe the image in the report.
- [ ] **Step 5: Commit** `feat(sources): live load progress in the add sheet and Sources list`

---

### Task 4: Wrap-up

- [ ] **Step 1:** `scripts/test.sh` exit 0; paste every test target's result line.
- [ ] **Step 2:** Grep `SpotterKit/Sources` for `import UIKit` and `LoadProgress`-adjacent code for any URL/string field (expect none).
- [ ] **Step 3:** AGENTS.md: replace the "Next up (before Phase 4)" block with nothing (done); Decision log entry 2026-11-20 summarizing the progress rules (phases, 10 updates/s, exact counts, previous-count bar capped at 99 %, M3U byte percent, 300 s playlist timeout, one throttle retry after 2 s, Xtream suggestion never automatic). Gotchas: none expected unless found. Tick this plan's checkboxes except Step 4.
- [ ] **Step 4:** Whole-branch review (controller).
- [ ] **Step 5: Commit** `docs: playlist progress complete`
