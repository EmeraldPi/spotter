# Phase 2: IPTV Sources — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Users can add, validate, edit, refresh, disable and delete IPTV sources (M3U URL or Xtream Codes login) with XMLTV guides; Spotter keeps an up-to-date, cached, secret-safe channel list and a today/tomorrow programme window per source, ready for Phase 3 matching.

**Architecture:** New package targets `SpotterNetworking` (shared HTTP loader, moved out of ESPNClient) and `IPTVKit` (M3U parser, Xtream client, gzip + streaming XMLTV parser, name normalizer, guide linking, source loader, refresh policy). `Storage` gains a Keychain `SecretStore`, an AES-GCM `EncryptedFileStore`, and `SourceLibrary` (sources list + per-source caches). The app gains a `SourcesStore` (`@MainActor @Observable`), the Sources tab (list, add/edit sheet) and an app unit-test target.

**Tech Stack:** Swift 6.4 / Swift 6 mode, SwiftUI iOS 26, Swift Testing, URLSession async/await, Foundation `XMLParser` (streaming), Apple `Compression` (raw deflate), CryptoKit (AES-GCM), Security (Keychain). No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-11-17-spotter-design.md` (§6.2, §6.5, §7.5; §2 anti-goals; §3 constraints) · **Rules:** `AGENTS.md` (hard rules 1–7, conventions, Gotchas) · **Previous phase:** `docs/superpowers/plans/2026-11-17-phase-1-foundation-schedule.md`

## Global Constraints

- Deployment iOS 26.0; package platforms `.iOS(.v26), .tvOS(.v26), .macOS(.v26)`; Swift 6 mode, strict concurrency; no new warnings; nothing in `SpotterKit` imports UIKit.
- **Live channels only.** Xtream VOD/series endpoints are never called; M3U VOD entries are skipped where detectable. No DVR, catch-up or EPG grid (AGENTS.md hard rule 6).
- **Secrets never touch disk in plaintext and never appear in UI error text or logs.** Secrets = Xtream password, the full M3U URL, any guide-override URL, and every stream URL (they routinely embed credentials). Keychain holds the small secrets; the channel cache (contains stream URLs) is AES-GCM encrypted with a per-install key kept in the Keychain. `sources.json` holds no secrets.
- Keychain items: generic password, service `io.github.emeraldpi.Spotter.secrets`, accessibility `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, `kSecUseDataProtectionKeychain = true` on iOS/tvOS only (not macOS, so `swift test` works).
- Large inputs are processed from **files**, not in-memory strings: downloads use `URLSession.download`, M3U is read line-by-line from the file, gzip is inflated stream-to-file, XMLTV is parsed with `XMLParser(stream:)`. All parsing runs off the main actor.
- Guide window kept: programmes overlapping **[now − 6 h, start of the day after tomorrow)** in the device calendar.
- Refresh policy: channels when older than **24 h**, guides when older than **4 h**, on launch / foreground / pull-to-refresh / "Refresh Now"; one refresh per source at a time; never blocks the UI; a failed refresh keeps the last good cache.
- **Plain HTTP is allowed app-wide** (`INFOPLIST_KEY_NSAppTransportSecurity_NSAllowsArbitraryLoads = YES`, set in Task 1): user-supplied IPTV/EPG servers are overwhelmingly `http://` on custom ports. TLS validation is never weakened (self-signed HTTPS servers are unsupported and fail as `.unreachable`).
- **No HTTP caching or cookies anywhere**: the shared loader uses its own `URLSession` (`.ephemeral` configuration, `urlCache = nil`, `httpCookieStorage = nil`, `httpShouldSetCookies = false`, `requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData`) so credential-bearing URLs never reach `Cache.db`. `URLSession.shared` is not used.
- Request timeouts: API/JSON calls 20 s; playlist/guide downloads 120 s per request. Default `User-Agent: Spotter/<CFBundleShortVersionString>` (no per-source override in Phase 2).
- User-facing copy is plain English string literals (no catalog yet).
- Commit after each task with conventional messages.

## Review Focus

1. **Messy playlists.** CRLF line endings, UTF-8 BOM, missing `#EXTM3U`, unquoted or single-quoted attributes, commas inside the display name, `#EXTGRP`, blank/comment lines, `#####` section headers, and Xtream-style VOD entries (`/movie/`, `/series/`, `.mp4/.mkv/.avi`) must parse correctly, not crash, and not produce phantom channels. → tests in Task 3.
2. **Secrets.** After adding an Xtream source and an M3U source, no file under Application Support or Caches contains the password, the M3U URL or any stream URL in plaintext, and no `SourceProblem` message includes them. → tests in Task 6 and Task 8.
3. **Partial failure.** Guide download fails (404/garbage/timeout) but channels load: channels are usable, status shows the guide problem; a later total failure keeps the previous good channels and guide. → tests in Task 7 and Task 9.
4. **Guide time zones and windows.** XMLTV times with `+0000`, `-0500`, `+0530` and no offset; programmes ending before the window or starting after it are dropped; `channel` ids differing only by case/whitespace still link. → tests in Task 5 and Task 7.
5. **Big inputs.** A synthetic 100 000-channel M3U and a 60 000-programme gzipped XMLTV parse within the test time limit without loading the whole file into a `String`. → tests in Task 3 and Task 5.

---

## File Structure

```
SpotterKit/Package.swift                                  (Tasks 1, 2)
SpotterKit/Sources/SpotterNetworking/                     HTTPDataLoading (+download), URLSessionLoader, HTTPError (Task 1)
SpotterKit/Sources/ESPNClient/HTTPDataLoading.swift       deleted; ESPNClient imports SpotterNetworking (Task 1)
SpotterKit/Sources/SpotterModels/                         SourceID, SourceKind, Source, Channel, ChannelID, Programme,
                                                          GuideChannel, SourceStatus, SourceProblem (Task 2)
SpotterKit/Sources/IPTVKit/                               M3UPlaylist, M3UParser, XtreamServer, XtreamCredentials,
                                                          XtreamAccount, XtreamClient, XtreamError, VODFilter,
                                                          SectionHeaderFilter, GzipInflater, XMLTVTime, XMLTVParser,
                                                          GuideWindow, ChannelNameNormalizer, GuideLinker,
                                                          SourceConfiguration, SourceLoadResult, SourceLoader,
                                                          SourceRefreshPolicy (Tasks 3–7)
SpotterKit/Sources/Storage/                               SecretStore, KeychainSecretStore, InMemorySecretStore,
                                                          SourceSecrets, EncryptedFileStore, SourceLibrary,
                                                          SourceCache, StorageLocation (+source paths) (Tasks 6, 8)
SpotterKit/Tests/IPTVKitTests/Fixtures/                   M3U, Xtream JSON, XMLTV (plain + .gz) fixtures
SpotterKit/Tests/ESPNClientTests/ESPNDateParserTests.swift  moved out of FlexibleStringTests.swift (Task 1)
Spotter.xcodeproj                                         + SpotterTests unit-test target (Task 9)
SpotterTests/                                             PreferencesStoreTests, SourcesStoreTests (Task 9)
Spotter/Stores/SourcesStore.swift                         (Task 9)
Spotter/Features/Sources/                                 SourcesView, SourceRow, SourceStatusLine, SourcesEmptyState,
                                                          SourceEditorView, SourceEditorModel, SourceKindPicker,
                                                          XtreamFields, M3UFields, GuideOverrideField (Tasks 10–11)
Spotter/Features/Placeholders/SourcesPlaceholderView.swift  deleted (Task 10)
Spotter/Features/Games/SourcesBanner.swift                shown only when no sources exist (Task 10)
scripts/test.sh                                           + app unit tests (Task 9)
```

---

### Task 1: Shared networking target and Phase 1 carry-over tidy-up

**Files:**
- Create: `SpotterKit/Sources/SpotterNetworking/HTTPDataLoading.swift`, `URLSessionLoader.swift`, `HTTPError.swift`
- Delete: `SpotterKit/Sources/ESPNClient/HTTPDataLoading.swift`
- Modify: `SpotterKit/Package.swift` (new product + target `SpotterNetworking`; `ESPNClient` depends on it), ESPNClient files importing it, `SpotterKit/Tests/ESPNClientTests/*` stub loader
- Create: `SpotterKit/Tests/ESPNClientTests/ESPNDateParserTests.swift` (moved out of `FlexibleStringTests.swift`, one type per file)
- Test: `SpotterKit/Tests/SpotterNetworkingTests/URLSessionLoaderTests.swift`

**Interfaces:**
- Produces:
```swift
public protocol HTTPDataLoading: Sendable {
  func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
  func download(for request: URLRequest) async throws -> (URL, HTTPURLResponse)   // file moved to a unique temp URL the caller owns
}
public struct URLSessionLoader: HTTPDataLoading {
  public static let defaultUserAgent: String          // "Spotter/<CFBundleShortVersionString>" (falls back to "Spotter/dev")
  public static func makeSession() -> URLSession      // ephemeral, no URLCache, no cookies (Global Constraints)
  public init(session: URLSession = URLSessionLoader.makeSession(), userAgent: String = URLSessionLoader.defaultUserAgent)
}                                                      // sets User-Agent on every request unless the caller already set one
public enum HTTPError: Error, Equatable { case notHTTP, status(Int) }   // loaders throw .notHTTP for non-HTTP responses; status checks stay with callers
public extension URLRequest { static func spotter(_ url: URL, timeout: TimeInterval) -> URLRequest }   // sets timeoutInterval and cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
```
- `ESPNScheduleClient` keeps its behavior and its no-argument default (`URLSessionLoader()`); it now builds `URLRequest.spotter(url, timeout: 15)` and calls `data(for:)`.
- Also in this task: add `INFOPLIST_KEY_NSAppTransportSecurity_NSAllowsArbitraryLoads = YES` to the Spotter app target (Debug + Release) in `project.pbxproj`; the app must still build.

- [x] **Step 1:** Move `ESPNDateParserTests` into its own file; run `swift test --package-path SpotterKit --filter ESPNClientTests` → PASS (pure move).
- [x] **Step 2: Write failing test** `URLSessionLoaderTests.setsUserAgentAndTimeout`: a `URLProtocol` subclass registered on an ephemeral `URLSessionConfiguration` captures the request → header `User-Agent == "Spotter/test"`, `timeoutInterval == 20`, `cachePolicy == .reloadIgnoringLocalAndRemoteCacheData`; `defaultSessionHasNoCacheOrCookies` (`makeSession().configuration.urlCache == nil`, `httpCookieStorage == nil`, `httpShouldSetCookies == false`); `callerUserAgentWins`; `downloadMovesFileToCallerOwnedURL`: the returned file exists after the call and its contents equal the stub body.
- [x] **Step 3:** Implement; update ESPNClient + its `StubLoader` to the new protocol.
- [x] **Step 4:** `swift test --package-path SpotterKit` → all PASS, 0 `warning:`.
- [x] **Step 5: Commit** `refactor: shared SpotterNetworking loader with downloads; split date parser tests`

---

### Task 2: Source and channel models

**Files:** Create in `SpotterKit/Sources/SpotterModels/`: `SourceID.swift`, `SourceKind.swift`, `Source.swift`, `ChannelID.swift`, `Channel.swift`, `StreamQuality.swift`, `GuideChannel.swift`, `Programme.swift`, `SourceStatus.swift`, `SourceProblem.swift`. Test: `SpotterKit/Tests/SpotterModelsTests/SourceModelsTests.swift`.

**Interfaces (all `public`, `Codable`, `Sendable`, `Hashable`, public memberwise inits):**
```swift
struct SourceID: RawRepresentable, Codable, Hashable, Sendable { let rawValue: UUID; static func new() -> SourceID }
enum SourceKind: String { case m3u, xtream }
struct Source: Identifiable { let id: SourceID; var name: String; var kind: SourceKind
  var xtreamServer: URL?          // non-secret, normalized base URL (Xtream only)
  var xtreamUsername: String?     // non-secret (Xtream only)
  var hasGuideOverride: Bool      // the override URL itself is a secret
  var isEnabled: Bool; var addedAt: Date }
struct ChannelID: RawRepresentable, Codable, Hashable, Sendable { let rawValue: String }   // "\(sourceID.rawValue)/\(stableKey)"
struct Channel: Identifiable { let id: ChannelID; let sourceID: SourceID; let name: String; let normalizedName: String
  let tvgID: String?; let tvgName: String?; let logoURL: URL?; let group: String?; let number: Int?
  let quality: StreamQuality; let isBackup: Bool   // parsed from the raw name/group by ChannelNameNormalizer (Task 3)
  let streamURL: URL               // secret-bearing; only ever stored encrypted
  var guideChannelID: String? }    // set by GuideLinker
enum StreamQuality: Int, Comparable { case sd = 0, unknown = 1, hd = 2, fhd = 3, uhd = 4 }   // ranking for Phase 3
struct GuideChannel { let id: String; let displayNames: [String]; let iconURL: URL? }
struct Programme { let guideChannelID: String; let start: Date; let stop: Date; let title: String
  let subtitle: String?; let summary: String?; let categories: [String] }
enum SourceProblem: Error, Equatable { case invalidAddress, credentialsMissing, unreachable, unauthorized, accountExpired(Date?), accountDisabled,
  connectionLimit, notAPlaylist, empty, guideUnavailable, guideUnreadable, storage
  var message: String }            // fixed copy, never interpolates URLs or credentials
struct SourceStatus: Equatable { var channelCount: Int; var linkedChannelCount: Int; var programmeCount: Int
  var channelsRefreshedAt: Date?; var guideRefreshedAt: Date?
  var channelsProblem: SourceProblem?; var guideProblem: SourceProblem?
  var accountExpiresAt: Date?; var maxConnections: Int?
  static let empty: SourceStatus }
```
- `SourceProblem.message` copy (exact): invalidAddress "Enter a full address, like http://example.com:8080."; credentialsMissing "Re-enter this source's login. It isn't on this device anymore."; unreachable "Couldn't reach the server."; unauthorized "The username or password was rejected."; accountExpired "This account has expired." (with a date: "This account expired on <date.formatted(date: .abbreviated, time: .omitted)>."); accountDisabled "This account is disabled."; connectionLimit "The provider says too many devices are connected."; notAPlaylist "That address didn't return an M3U playlist."; empty "No live channels were found."; guideUnavailable "The TV guide couldn't be downloaded."; guideUnreadable "The TV guide couldn't be read."; storage "Spotter couldn't save this source on your device."

- [x] **Step 1: Failing tests** — `channelIDCombinesSourceAndKey`; `sourceProblemMessagesNeverContainURLs` (every case's message contains no "http", "@", "/"); `sourceCodableRoundTrip` (and its JSON contains no `password`/`streamURL` keys); `programmeCodableRoundTrip`.
- [x] **Step 2–4:** RED → implement → GREEN (`swift test --package-path SpotterKit --filter SpotterModelsTests`).
- [x] **Step 5: Commit** `feat(models): add source, channel and programme models`

---

### Task 3: M3U parser

**Files:** Create in `SpotterKit/Sources/IPTVKit/`: `M3UPlaylist.swift`, `M3UParser.swift`, `VODFilter.swift`, `SectionHeaderFilter.swift`, `ChannelNameNormalizer.swift`. Add `IPTVKit` product/target (depends on `SpotterModels`, `SpotterNetworking`) and `IPTVKitTests` (resources `.copy("Fixtures")`). Fixtures: `m3u-basic.m3u`, `m3u-messy.m3u` (CRLF, BOM, no header, quoting variants, commas in names, `#EXTGRP`, blanks, `#####` headers, VOD lines, Xtream-style `/live/` and `/movie/` URLs). Test: `M3UParserTests.swift`, `ChannelNameNormalizerTests.swift`.

**Interfaces:**
```swift
public struct M3UPlaylist: Sendable { public let guideURLs: [URL]; public let channels: [Channel] }
public enum M3UParser {
  /// Reads `fileURL` in 64 KB chunks via `FileHandle`, splits on `\n` (dropping a trailing `\r` and a leading UTF-8 BOM),
  /// decodes each line with `String(decoding:as: UTF8.self)` (invalid bytes become U+FFFD, never an error). Never loads the
  /// whole file into a String; do not use `URL.lines`. Synchronous; callers run it off the main actor.
  public static func parse(fileURL: URL, sourceID: SourceID) throws -> M3UPlaylist   // throws SourceProblem.notAPlaylist when no #EXTINF+URL pair exists
}
public enum VODFilter { public static func isVOD(url: URL, group: String?) -> Bool }
public enum SectionHeaderFilter { public static func isSectionHeader(_ name: String) -> Bool }
public enum ChannelNameNormalizer {
  public static func normalize(_ name: String) -> String
  public static func quality(of name: String) -> StreamQuality     // uhd/4k/2160 → .uhd, fhd/1080 → .fhd, hd/720 → .hd, sd → .sd, else .unknown
  public static func isBackup(_ name: String) -> Bool                // whole words backup|bkp|alt|alternate
}
```
Rules:
- Header attributes `x-tvg-url`, `url-tvg`, `tvg-url` → `guideURLs` (comma-separated lists split; invalid URLs dropped).
- `#EXTINF` attributes: `tvg-id`, `tvg-name`, `tvg-logo`, `group-title`, `tvg-chno` (`Int`), quoted with `"` or `'` or unquoted; display name = text after the **first comma that is outside a quoted attribute value** (quotes are only tracked while scanning `key=value` attributes; quotes inside the display name are literal); `#EXTGRP:` sets group when `group-title` is absent; the next non-comment, non-blank line is the URL. Empty attribute values → nil.
- Skip: VOD (`/movie/` or `/series/` path segment, or extension `mp4|mkv|avi|mov|m4v`), section headers (trimmed name begins and ends with `#`, or contains no letters/digits), non-http(s) URLs.
- `stableKey` = `"\(tvgID ?? "")|\(rawSlug)"` where `rawSlug` = the raw display name lowercased with runs of non-alphanumerics collapsed to `-` (quality words kept, so `ESPN HD` and `ESPN FHD` differ); exact duplicates get `#2`, `#3` suffixes in file order.
- `ChannelNameNormalizer`: lowercase, strip diacritics, drop leading country/provider prefixes `^[a-z]{2,3}\s*[:|\-]\s*` (e.g. `US:`, `UK |`, `CA -`), drop quality/variant tokens as whole words `hd fhd uhd 4k 2160p 1080p 720p sd hevc h265 h264 backup bkp` (not `raw` — it is a show name), drop bracketed/parenthesized text, collapse non-alphanumerics to single spaces, trim.

- [x] **Step 1: Failing tests** — `parsesBasicPlaylist` (count, names, groups, numbers, logo, guide URL from `x-tvg-url`); `messyPlaylist` (each Review Focus 1 case asserted: CRLF/BOM handled, `"ESPN, East"` name kept whole, unquoted/single-quoted attrs, `#EXTGRP`, no headers/VOD/phantoms, exact expected channel count); `duplicateKeysGetSuffixes`; `notAPlaylistThrows` (HTML body); `hundredThousandChannels` (generate a 100 000-entry file in a temp dir, parse, `count == 100_000`, completes under the default test timeout); normalizer table tests (`"US: ESPN HD"`→`"espn"`, `"UK | Sky Sports Main Event FHD"`→`"sky sports main event"`, `"ESPN2 (Backup)"`→`"espn2"`, `"TSN 1 4K"`→`"tsn 1"`, `"Fox Sports 1"` unchanged except lowercase, `"WWE Raw"`→`"wwe raw"`); quality table (`"ESPN FHD"`→`.fhd`, `"TSN 1 4K"`→`.uhd`, `"CBS SD"`→`.sd`, `"CBS"`→`.unknown`); `isBackup("ESPN (Backup)")` true; `invalidUTF8LineIsReplacedNotFatal` (a Latin-1 byte in one name; the playlist still parses); `stableKeysDistinguishVariants` (`ESPN HD` / `ESPN FHD` sharing a tvg-id get different keys).
- [x] **Step 2–4:** RED → implement → GREEN (`--filter IPTVKitTests`).
- [x] **Step 5: Commit** `feat(iptv): streaming M3U parser with VOD/section filtering and name normalizer`

---

### Task 4: Xtream Codes client

**Files:** Create in `SpotterKit/Sources/IPTVKit/`: `XtreamServer.swift`, `XtreamCredentials.swift`, `XtreamAccount.swift`, `XtreamClient.swift`, `XtreamError.swift`, `DTO/XtreamUserInfoDTO.swift`, `DTO/XtreamCategoryDTO.swift`, `DTO/XtreamLiveStreamDTO.swift`. Fixtures: `xtream-auth-active.json`, `xtream-auth-expired.json`, `xtream-auth-rejected.json` (`{"user_info":{"auth":0}}`), `xtream-live-categories.json`, `xtream-live-streams.json` (string/int mixes, `#####` names, `stream_type` "live"/"created_live", `epg_channel_id` null/empty, `allowed_output_formats`). Test: `XtreamServerTests.swift`, `XtreamClientTests.swift` (stub `HTTPDataLoading`).

**Interfaces:**
```swift
public enum XtreamServer { public static func normalize(_ input: String) throws -> URL }   // throws SourceProblem.invalidAddress on unusable input (no host, non-http(s) scheme)
public struct XtreamCredentials: Sendable { public let server: URL; public let username: String; public let password: String }
public struct XtreamAccount: Sendable, Equatable { public let expiresAt: Date?; public let maxConnections: Int?; public let activeConnections: Int?; public let allowedFormats: [String] }
public struct XtreamClient: Sendable {
  public init(loader: any HTTPDataLoading)
  public func authenticate(_ credentials: XtreamCredentials) async throws -> XtreamAccount          // throws SourceProblem
  public func liveChannels(_ credentials: XtreamCredentials, sourceID: SourceID, account: XtreamAccount) async throws -> [Channel]
  public static func guideURL(_ credentials: XtreamCredentials) -> URL                                // {server}/xmltv.php?username=&password=
}
```
Rules:
- `normalize`: trim; add `http://` if no scheme; drop any path from `player_api.php`/`get.php`/`xmltv.php` onward and trailing slashes; keep host, port and a base path otherwise (`"host:8080"`→`http://host:8080`, `"https://h.tv/player_api.php?x"`→`https://h.tv`, `"http://h.tv:80/sub/"`→`http://h.tv:80/sub`).
- Calls: `player_api.php?username=&password=` (auth), `&action=get_live_categories`, `&action=get_live_streams`. Never VOD/series actions. Query items percent-encoded via `URLComponents`.
- `exp_date` of `null`, `""`, `"0"`, `0` or negative means **no expiry** (`expiresAt = nil`) — never 1970. Numbers may arrive as strings or ints everywhere (`max_connections`, `active_cons`, `stream_id`, `num`, `category_id`). `allowed_output_formats` compared case-insensitively. Stream rows with missing/non-positive `stream_id` are skipped. The user-entered server is always used; `server_info` is ignored.
- Auth mapping: HTTP failure/timeout → `.unreachable`; `auth != 1` → `.unauthorized`; `status` "Expired" or `exp_date` in the past → `.accountExpired(date)`; `status` "Banned"/"Disabled" → `.accountDisabled`; a 2xx short non-JSON text body → `.connectionLimit`.
- Streams: keep `stream_type` "live" or "created_live" (or missing); skip section headers; channel `group` = category name via `category_id`; `number` = `num`; `tvgID` = `epg_channel_id` (empty → nil); `logoURL` = `stream_icon` (invalid → nil); `streamURL` = `{server}/live/{username}/{password}/{stream_id}.{ext}` with `ext = "ts"` if `allowedFormats` contains "ts" or is empty, else `"m3u8"`; username/password path-segment encoded; `stableKey` = `stream_id`.

- [x] **Step 1: Failing tests** — normalize table (above + `"  HOST.tv  "`, `"ftp://x"` and `""` throw `.invalidAddress`); `authActiveParsesAccount` (expiry date from unix-seconds string, max/active connections); `authRejected`, `authExpired`, `unlimitedAccountHasNoExpiry` (`exp_date` null / "" / "0"), `connectionLimitTextBody`, `unreachableOnHTTP500`; `liveChannelsMapping` (count excludes headers/VOD-type rows; group names; `.ts` vs `.m3u8` choice; numbers-as-strings; `stableKey` from `stream_id`); `neverRequestsVOD` (stub records URLs; none contain `vod`/`series`).
- [x] **Step 2–4:** RED → implement → GREEN.
- [x] **Step 5: Commit** `feat(iptv): Xtream Codes client for live channels`

---

### Task 5: Gzip inflater and streaming XMLTV parser

**Files:** IPTVKit links system zlib (`linkerSettings: [.linkedLibrary("z")]` in `Package.swift`). Create in `SpotterKit/Sources/IPTVKit/`: `GzipInflater.swift`, `XMLTVTime.swift`, `GuideWindow.swift`, `XMLTVParser.swift`. Fixtures: `xmltv-basic.xml`, `xmltv-basic.xml.gz` (same content, generated with `gzip -kn`), `xmltv-offsets.xml`, `xmltv-broken.xml` (truncated mid-file). Test: `GzipInflaterTests.swift`, `XMLTVTimeTests.swift`, `XMLTVParserTests.swift`.

**Interfaces:**
```swift
public enum GzipInflater {
  public static func isGzip(fileURL: URL) throws -> Bool                 // magic 1F 8B
  /// Stream-inflates gzip (RFC 1952) to `destination` with the SDK's system zlib (`import zlib`,
  /// `inflateInit2(&stream, MAX_WBITS + 16)`), 64 KB chunks in and out. zlib checks the header, CRC32 and ISIZE itself;
  /// after `Z_STREAM_END`, if input remains, `inflateReset` and continue (concatenated members). Any zlib error → throws
  /// `SourceProblem.guideUnreadable`. (System zlib ships in the iOS/tvOS/macOS SDK; it is not a third-party dependency.)
  public static func inflate(fileURL: URL, to destination: URL) throws
}
public enum XMLTVTime { public static func parse(_ text: String) -> Date? }   // "yyyyMMddHHmmss[ ±HHMM]"; missing offset = UTC; shorter forms (yyyyMMddHHmm) accepted
public struct GuideWindow: Sendable, Equatable { public let start: Date; public let end: Date
  public static func around(now: Date, calendar: Calendar) -> GuideWindow   // [now − 6 h, start of day after tomorrow)
  public func contains(start: Date, stop: Date) -> Bool }                   // overlap test
public struct XMLTVGuide: Sendable { public let channels: [GuideChannel]; public let programmes: [Programme] }
public enum XMLTVParser {
  /// Runs Foundation `XMLParser(stream:)` over the (already inflated) file; keeps only programmes overlapping `window`.
  /// Throws SourceProblem.guideUnreadable if the document is not XMLTV or parsing fails before any programme is read;
  /// a parse error after programmes were read returns what was read (truncated files still help).
  public static func parse(fileURL: URL, window: GuideWindow) throws -> XMLTVGuide
}
```
Rules: the `XMLParser` delegate is a private final class used only inside the synchronous `parse` call (never shared across tasks); in `didStartElement("programme")` parse `start`/`stop`, apply the missing/invalid-stop rule, and if the programme is outside `window` skip all its children; buffer characters only inside `display-name`, `title`, `sub-title`, `desc`, `category`; `summary` keeps the full `<desc>` text (Phase 3 takes the first sentence). `GuideWindow.around` = `calendar.startOfDay(for: now)` + `calendar.date(byAdding: .day, value: 2, ...)` for the end (DST-safe) and `now − 6 h` for the start. No `DateFormatter`/`ISO8601DateFormatter` (build `DateComponents` with a UTC Gregorian calendar, then apply the offset). Element text is accumulated per element and trimmed; first `<title>`/`<sub-title>`/`<desc>` win; all `<category>` collected; `channel` attribute trimmed; programmes with `stop <= start` or missing `stop` get `stop = start + 1 h`. Not `@MainActor`; callers run it from a nonisolated async context.

- [x] **Step 1: Failing tests** — `inflateMatchesPlainFixture` (inflated bytes == `xmltv-basic.xml`); `inflateRejectsCorruptTrailer` (flip a CRC byte → throws); `inflateConcatenatedMembers` (two gzip members back-to-back → both contents); `isGzipDetectsMagic`; time table (`"20261118193000 +0000"`, `"20261118143000 -0500"` equal instants; `"+0530"`; no offset = UTC; `"202611181930"`; garbage → nil); `parsesChannelsAndProgrammes` (display names, icon, title/desc/categories); `windowDropsOutsideProgrammes` (Review Focus 4: ends before window, starts at window end → dropped; overlapping start → kept); `truncatedFileReturnsPartial`; `notXMLTVThrows`; `guideWindowAcrossDST` (America/New_York on 2026-11-01 → end is 2026-11-03 00:00 local); `sixtyThousandProgrammesGzip` (the test writes a generated 60 000-programme XMLTV file to a temp dir and gzips it with `/usr/bin/gzip -n` via `Process` — package tests run on macOS only, guard with `#if os(macOS)`; inflate + parse; assert `programmes.count` equals the number generated inside the window).
- [x] **Step 2–4:** RED → implement → GREEN.
- [x] **Step 5: Commit** `feat(iptv): gzip inflater and streaming XMLTV parser with guide window`

---

### Task 6: Secrets and encrypted cache storage

**Files:** Create in `SpotterKit/Sources/Storage/`: `SecretStore.swift`, `KeychainSecretStore.swift`, `InMemorySecretStore.swift`, `SourceSecrets.swift`, `EncryptedFileStore.swift`. Test: `SecretStoreTests.swift`, `EncryptedFileStoreTests.swift`.

**Interfaces:**
```swift
public protocol SecretStore: Sendable {
  func data(for account: String) async throws -> Data?
  func setData(_ data: Data?, for account: String) async throws      // nil deletes
}
public actor KeychainSecretStore: SecretStore { public init(service: String = "io.github.emeraldpi.Spotter.secrets") }
public actor InMemorySecretStore: SecretStore { public init() }
public struct SourceSecrets: Codable, Sendable, Equatable { public var xtreamPassword: String?; public var m3uURL: URL?; public var guideOverrideURL: URL? }
public extension SecretStore {
  func sourceSecrets(_ id: SourceID) async throws -> SourceSecrets?   // account "source.<uuid>"
  func setSourceSecrets(_ secrets: SourceSecrets?, for id: SourceID) async throws
  func cacheKey() async throws -> SymmetricKey                        // account "cache-key"; 256-bit, created on first use
}
public actor EncryptedFileStore<Value: Codable & Sendable> {
  public init(fileURL: URL, keyProvider: @escaping @Sendable () async throws -> SymmetricKey)
  public func load() async throws -> Value?      // nil if missing; a file that fails to open (wrong key/corrupt) throws EncryptedFileStoreError.unreadable
  public func save(_ value: Value) async throws  // JSON → AES.GCM.seal → combined bytes, atomic write; on iOS/tvOS only (`#if os(iOS) || os(tvOS)`) set `.completeFileProtectionUntilFirstUserAuthentication`
  public func delete() async throws
}
```
Keychain attributes per Global Constraints; `errSecItemNotFound` → nil; update-or-add on set.

- [x] **Step 1: Failing tests** — `inMemoryRoundTripAndDelete`; `keychainRoundTripAndDelete` (unique service per test run, cleans up; if `SecItemAdd` returns `errSecMissingEntitlement` on this host, record `withKnownIssue` with that reason instead of failing); `cacheKeyIsStable` (same key twice); `encryptedRoundTrip`; `ciphertextHasNoPlaintext` (save a value containing `"http://host/live/user/SECRET/1.ts"`, raw file bytes do not contain `"SECRET"`); `wrongKeyIsUnreadable`; `missingFileIsNil`.
- [x] **Step 2–4:** RED → implement → GREEN (`--filter StorageTests`).
- [x] **Step 5: Commit** `feat(storage): keychain secret store and AES-GCM encrypted file store`

---

### Task 7: Guide linking, source loader and refresh policy

**Files:** Create in `SpotterKit/Sources/IPTVKit/`: `GuideLinker.swift`, `SourceConfiguration.swift`, `ChannelLoad.swift`, `GuideLoad.swift`, `SourceLoader.swift`, `SourceRefreshPolicy.swift`. Tests: `GuideLinkerTests.swift`, `SourceLoaderTests.swift`, `SourceRefreshPolicyTests.swift`.

**Interfaces:**
```swift
public enum GuideLinker {
  /// Sets `guideChannelID`: exact tvg-id match (case/whitespace-insensitive) first, then normalized tvg-name / name
  /// against normalized GuideChannel display names, linking only when exactly ONE GuideChannel has that normalized name.
  /// Many playlist channels (ESPN HD, ESPN FHD, ESPN Backup) may link to the same GuideChannel. Returns the linked copy.
  public static func link(_ channels: [Channel], to guideChannels: [GuideChannel]) -> [Channel]
}
public enum SourceConfiguration: Sendable {
  case m3u(url: URL, guideOverride: URL?)
  case xtream(XtreamCredentials, guideOverride: URL?)
}
public struct ChannelLoad: Sendable { public let channels: [Channel]; public let guideURLs: [URL]; public let account: XtreamAccount? }
public struct GuideLoad: Sendable { public let guide: XMLTVGuide }
public struct SourceLoader: Sendable {
  public init(loader: any HTTPDataLoading, workDirectory: URL)
  public func loadChannels(_ configuration: SourceConfiguration, sourceID: SourceID) async throws -> ChannelLoad
  /// Tries `guideOverride`, else each discovered guide URL in order (M3U header / Xtream xmltv.php); downloads, inflates if gzip, parses.
  public func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad   // throws .guideUnavailable / .guideUnreadable
}
public enum SourceRefreshPolicy {
  public static let channelsMaxAge: Duration = .seconds(86_400)
  public static let guideMaxAge: Duration = .seconds(14_400)
  public static func needsChannels(_ status: SourceStatus, now: Date) -> Bool
  public static func needsGuide(_ status: SourceStatus, now: Date) -> Bool       // also true when channels refreshed after the last guide refresh
}
public enum GuideURLs {
  /// Order: override (if any), then discovered URLs (M3U header or Xtream xmltv.php), deduplicated.
  public static func candidates(override: URL?, discovered: [URL]) -> [URL]
}
```
Rules: temp files under `workDirectory` are deleted after use (success or failure); M3U download non-2xx → `.unreachable`, parsed with `M3UParser`; zero channels → `.empty`; `loadGuide` with an empty URL list → `.guideUnavailable`.

- [x] **Step 1: Failing tests** — linker: tvg-id exact, case/whitespace-insensitive (Review Focus 4), name fallback, ambiguous name (two GuideChannels) not linked, three playlist variants all link to one GuideChannel; loader with stub loader + fixtures: M3U happy path (channels + guide URL discovered), Xtream happy path (account + xmltv URL), M3U 404 → `.unreachable`, empty playlist → `.empty`, guide override preferred over discovered, first guide URL 404 then second OK, gzip guide inflated, guide garbage → `.guideUnreadable`, temp dir empty after each call; policy: nil dates → true; 23 h → false / 24 h → true for channels; 3 h 59 m / 4 h for guides; channels newer than guide → `needsGuide` true.
- [x] **Step 2–4:** RED → implement → GREEN.
- [x] **Step 5: Commit** `feat(iptv): guide linking, source loader and refresh policy`

---

### Task 8: Source library (persistence)

**Files:** Create in `SpotterKit/Sources/Storage/`: `SourceLibrary.swift`, `SourceCache.swift`; modify `StorageLocation.swift`. Storage gains a dependency on nothing new (models only). Test: `SourceLibraryTests.swift`.

**Interfaces:**
```swift
public extension StorageLocation {
  static var sourcesFile: URL                       // Application Support/Spotter/sources.json  ([Source] + [SourceID: SourceStatus])
  static func sourceCacheDirectory(_ id: SourceID) -> URL   // Caches/Spotter/sources/<uuid>/
}
public struct SourceCache: Codable, Sendable { public var channels: [Channel]; public var discoveredGuideURLs: [URL]; public var guideChannels: [GuideChannel]; public var programmes: [Programme] }
public actor SourceLibrary {
  public init(secrets: any SecretStore, sourcesFile: URL = StorageLocation.sourcesFile, cacheRoot: @escaping @Sendable (SourceID) -> URL = StorageLocation.sourceCacheDirectory)
  public func load() async throws -> (sources: [Source], statuses: [SourceID: SourceStatus])
  public func save(sources: [Source], statuses: [SourceID: SourceStatus]) async throws
  public func secrets(for id: SourceID) async throws -> SourceSecrets?
  public func setSecrets(_ secrets: SourceSecrets?, for id: SourceID) async throws
  /// channels + discovered guide URLs in encrypted channels.bin (both can embed credentials); guide in guide.json (no secrets).
  /// An unreadable/undecodable file (key lost after a device restore, corruption) is deleted and treated as missing.
  public func cache(for id: SourceID) async throws -> SourceCache?
  public func saveChannels(_ channels: [Channel], discoveredGuideURLs: [URL], for id: SourceID) async throws
  public func saveGuide(channels: [GuideChannel], programmes: [Programme], for id: SourceID) async throws
  public func delete(_ id: SourceID) async throws                              // removes secrets + cache directory
}
```
- [x] **Step 1: Failing tests** (temp dirs + `InMemorySecretStore`) — round trip of sources/statuses; channels + discovered guide URLs round trip through the encrypted file; guide round trip; `unreadableChannelsFileIsDeletedAndTreatedAsMissing` (write garbage to channels.bin → `cache(for:)` returns guide-only/nil channels and the file is gone); `delete` removes secrets and directory; **Review Focus 2:** after saving an Xtream source (password `"S3cretPW"`), an M3U source (URL `http://host/get.php?username=u&password=S3cretPW`) and channels whose stream URLs contain `S3cretPW`, recursively read every file under the temp roots → none contains `S3cretPW`.
- [x] **Step 2–4:** RED → implement → GREEN.
- [x] **Step 5: Commit** `feat(storage): source library with encrypted channel cache`

---

### Task 9: App test target, SourcesStore, PreferencesStore tests

**Files:**
- Modify: `Spotter.xcodeproj` — add hosted unit-test target `SpotterTests` (`com.apple.product-type.bundle.unit-test`, synchronized group `SpotterTests/`, `PBXTargetDependency` + `PBXContainerItemProxy` on Spotter, `TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Spotter.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Spotter"`, `BUNDLE_LOADER = "$(TEST_HOST)"`, `GENERATE_INFOPLIST_FILE = YES`, Swift 6, iOS 26.0, `TargetAttributes` `TestTargetID` = the app target). **Do not add package products to `SpotterTests`** — tests reach them through `@testable import Spotter` and the bundle loader; linking the static products twice causes duplicate-type runtime failures. Add it to the shared scheme's Test action; `scripts/test.sh` adds `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:SpotterTests`.
- Modify: `Spotter.xcodeproj` — link the `IPTVKit` and `SpotterNetworking` package products (created in Tasks 1 and 3) to the app target.
- Create: `Spotter/Stores/SourcesStore.swift`; `SpotterTests/PreferencesStoreTests.swift`, `SpotterTests/SourcesStoreTests.swift`, `SpotterTests/StubSourceLoading.swift`.
- Modify: `Spotter/App/SpotterApp.swift` (own + inject `SourcesStore`, call `start()` on launch and `handleScenePhase` on foreground).

**Interfaces:**
```swift
protocol SourceLoading: Sendable {   // app-side seam; production conformance wraps SourceLoader
  func loadChannels(_ c: SourceConfiguration, sourceID: SourceID) async throws -> ChannelLoad
  func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad
}
struct SourceDraft: Equatable { var name: String; var kind: SourceKind; var m3uURL: String; var xtreamServer: String
  var xtreamUsername: String; var xtreamPassword: String; var guideOverride: String }
@MainActor @Observable final class SourcesStore {
  init(library: SourceLibrary, loading: any SourceLoading, now: @escaping () -> Date = Date.init, calendar: Calendar = .current)
  private(set) var sources: [Source]; private(set) var statuses: [SourceID: SourceStatus]
  private(set) var refreshing: Set<SourceID>
  var hasSources: Bool
  func start() async                                   // load library, then refreshIfNeeded()
  func handleScenePhase(_ phase: ScenePhase) async      // .active → refreshIfNeeded()
  func add(_ draft: SourceDraft) async throws -> SourceID   // validates via loadChannels (throws SourceProblem), saves secrets, channels, status, then loads guide in background
  func update(_ id: SourceID, with draft: SourceDraft) async throws   // blank password field = keep existing secret
  func draft(for id: SourceID) async -> SourceDraft?   // password returned empty (never re-displayed)
  func setEnabled(_ enabled: Bool, id: SourceID) async
  func delete(_ id: SourceID) async
  func refresh(_ id: SourceID, force: Bool) async      // channels and/or guide per SourceRefreshPolicy unless force; awaits completion
  func refreshIfNeeded() async                         // all enabled sources, sequentially
  func move(fromOffsets: IndexSet, toOffset: Int) async   // source order = priority for Phase 3 ranking; persisted
  private(set) var contentRevision: Int                // +1 whenever any enabled source's channels/guide change, a source is enabled/disabled/deleted/reordered (Phase 3 observes it)
  func channels() async -> [Channel]                   // enabled sources' channels in source order; kept in memory after first load
  func programmes() async -> [Programme]               // in memory after first load; reloaded only when contentRevision changes
}
```
Refresh workflow (exact):
1. Channels step (when needed or forced): build `SourceConfiguration` from `Source` + secrets (missing secrets → `channelsProblem = .credentialsMissing`, stop); `loadChannels`; link the new channels against the **cached** `guideChannels` (if any) with `GuideLinker`; `saveChannels(linked, discoveredGuideURLs:)`; update `channelCount`, `linkedChannelCount`, `channelsRefreshedAt`, account fields; clear `channelsProblem`.
2. Guide step (when needed or forced): urls = `GuideURLs.candidates(override: secrets.guideOverrideURL, discovered: cache.discoveredGuideURLs)`; `loadGuide`; re-link the cached channels against the new guide channels; `saveChannels` (re-linked) and `saveGuide`; update `programmeCount`, `linkedChannelCount`, `guideRefreshedAt`; clear `guideProblem`.
3. A failing step sets its problem and keeps the previous cache; the other step still runs if it can.
4. In-flight refreshes are tracked as `Task`s per source; `refresh` awaits the existing task instead of starting a second; `delete` and `setEnabled(false)` cancel the task and the loader/library writes for that source are skipped after cancellation (no resurrected cache files).
5. `add` runs step 1 (throwing its `SourceProblem` to the caller, saving nothing on failure), persists, then starts step 2 as the tracked task and returns; tests await it via `refresh(id, force: false)` or a `waitForRefresh(_:)` helper.
Rules: a source already in `refreshing` is not refreshed again; on refresh failure keep the previous cache and set the matching `*Problem`; on success clear it; statuses persisted after every change; `add`/`update` with an unparseable M3U/guide URL (not http(s) with a host) or Xtream server (`XtreamServer.normalize` throws) throws `.invalidAddress` before any network call; deleting removes secrets and cache.

- [x] **Step 1: Failing tests** (in `SpotterTests`, using `InMemorySecretStore`, temp dirs, `StubSourceLoading`) — `PreferencesStoreTests`: rapid toggles end with the last state on disk; a failing store sets `saveProblem`, the next success clears it. `SourcesStoreTests`: add M3U → source + status (`channelCount`, `channelsRefreshedAt`); add rejected → throws `.unauthorized`, nothing saved; guide failure → channels kept, `guideProblem == .guideUnavailable` (Review Focus 3); later total failure keeps previous counts and sets `channelsProblem`; `guideLoadLinksChannels` (after add + guide, `linkedChannelCount > 0` and `channels()` has non-nil `guideChannelID`); `channelRefreshLinksAgainstCachedGuide`; `guideOnlyRefreshUsesDiscoveredURLs` (M3U header guide URL reused after 4 h without re-downloading channels); `missingSecretsSetCredentialsMissing`; `deleteDuringRefreshLeavesNoFiles`; `moveChangesOrderAndRevision`; `contentRevisionIncrementsOnGuideLoad`; refresh skipped while in flight; update with blank password keeps the old secret; `draft(for:)` returns empty password; delete clears everything; `refreshIfNeeded` skips disabled and fresh sources.
- [x] **Step 2:** `scripts/test.sh` → new app tests FAIL.
- [x] **Step 3:** Implement the target, `SourcesStore`, production `SourceLoading` conformance (`LiveSourceLoading` in `Spotter/Stores/LiveSourceLoading.swift`), wiring in `SpotterApp`.
- [x] **Step 4:** `scripts/test.sh` → package + app tests PASS, `** BUILD SUCCEEDED **`, 0 `warning:` in `Spotter/`, `SpotterTests/`, `SpotterKit/`.
- [x] **Step 5: Commit** `feat(app): sources store with refresh policy and app unit-test target`

---

### Task 10: Sources tab (list, status, empty state)

**Files:** Create in `Spotter/Features/Sources/`: `SourcesView.swift`, `SourceRow.swift`, `SourceStatusLine.swift`, `SourcesEmptyState.swift`. Delete `Spotter/Features/Placeholders/SourcesPlaceholderView.swift`. Modify `RootTabView.swift` (Sources tab → `SourcesView`), `GamesView.swift`/`SourcesBanner.swift` (banner only when `!sourcesStore.hasSources`), and `Spotter/Preview Content/PreviewData.swift` (add `@MainActor static func sourcesStore(sources:) -> SourcesStore` and inject `.environment(PreviewData.sourcesStore())` into every existing `#Preview` that renders `GamesView`, so previews keep working).

Behavior (spec §7.5):
- `NavigationStack` titled "Sources"; toolbar `Button("Add Source", systemImage: "plus")` opens the editor sheet (Task 11) in add mode.
- `List` of sources: name, kind badge ("M3U" / "Xtream"), channel count ("1,234 channels" via `.formatted()`), "Updated <relative>" from `channelsRefreshedAt`, guide line ("Guide: 5,000 programmes" / problem message / "Guide: not loaded yet"), account line for Xtream when known ("Expires <date>", "Up to N connections"), problem messages in `.red` foreground style; a `ProgressView` while refreshing; disabled sources dimmed with "Off".
- Row actions: tap → editor (edit mode); swipe trailing "Delete" (destructive, confirmation dialog "Delete <name>? Its channels and guide are removed from this device."); swipe leading "Refresh"; context menu: Refresh Now, Turn Off/Turn On, Edit, Delete.
- `.refreshable` → refresh all enabled sources with `force: true`.
- Reorder: `EditButton` in the toolbar and `.onMove` → `sourcesStore.move`; footer "When several sources show the same game, Spotter lists streams from sources higher in this list first."
- Empty state: `ContentUnavailableView` "No sources yet" / "Add an M3U playlist or an Xtream Codes login. Spotter shows streams only from services you already have." with an "Add Source" button.
- Accessibility: each row combines into one element with a label covering name, kind, counts and problems; actions exposed as accessibility actions.

- [x] **Step 1:** Implement with `#Preview`s (empty, several sources incl. problems and refreshing) using a DEBUG preview initializer on `SourcesStore` backed by temp dirs + `InMemorySecretStore` + stub loading.
- [x] **Step 2:** `scripts/test.sh` green, 0 `warning:` in `Spotter/`.
- [x] **Step 3: Screenshots** (clean install per AGENTS.md Gotchas; `-SpotterInitialTab sources`): `docs/screenshots/phase-2/sources-empty.png`; render previews to `sources-list-preview.png` via Xcode MCP `RenderPreview` if reachable. Read each and describe.
- [x] **Step 4: Commit** `feat(sources): sources tab with status and empty state`

---

### Task 11: Add / edit source sheet

**Files:** Create in `Spotter/Features/Sources/`: `SourceEditorView.swift`, `SourceEditorModel.swift` (`@MainActor @Observable`, owns `SourceDraft`, validation state, submit), `SourceKindPicker.swift`, `XtreamFields.swift`, `M3UFields.swift`, `GuideOverrideField.swift`. Test: `SpotterTests/SourceEditorModelTests.swift`.

Behavior:
- Sheet with `NavigationStack`, title "Add Source" / "Edit Source"; Cancel (leading) and Add/Save (trailing, `.confirmationAction`, disabled until required fields are filled).
- `Form`: Name (optional; default "M3U Playlist" / Xtream host name); kind segmented picker (add mode only); M3U: "Playlist URL" (`.URL` keyboard, no autocorrect/autocapitalize); Xtream: "Server", "Username", "Password" (`SecureField`; edit mode placeholder "Unchanged"); "Advanced" section: "Guide URL (optional)" with footer "Leave empty to use the guide your provider lists."; footer under the main section: "Your login is stored in this device's Keychain."
- Submit: shows inline `ProgressView("Checking…")`, disables the form; on `SourceProblem` shows the message in a red-styled section footer and keeps the sheet open; on success dismisses. Address problems come from the store as `SourceProblem.invalidAddress` (single source of the rule, Task 9); the model only checks required fields locally.
- `SourceEditorModel` is unit-tested: required-field rules per kind, default names, blank-password-on-edit keeps secret (delegates to store), problem surfaced, `isSubmitting` toggles.

- [x] **Step 1: Failing tests** `SourceEditorModelTests` (above) → RED.
- [x] **Step 2:** Implement model + views → GREEN; `scripts/test.sh` green, 0 `warning:`.
- [x] **Step 3: Screenshots** via `RenderPreview` (add M3U, add Xtream, edit with problem) into `docs/screenshots/phase-2/`; the owner checks the live add flow by hand (list what to try in the report).
- [x] **Step 4: Commit** `feat(sources): add and edit source sheet with validation`

---

### Task 12: Phase wrap-up

**Files:** Modify `AGENTS.md` (Status: Phase 2 → Done (pending phase review), Phase 3 → Next; remove the two completed carry-overs, remove the iPad title carry-over (owner decided 2026-11-18: no in-page title on iPad); Decision log: secrets model (Keychain + AES-GCM channel cache), guide window, refresh policy; Gotchas learned), this plan's checkboxes.

- [x] **Step 1:** `scripts/test.sh` → package + app tests pass, `** BUILD SUCCEEDED **`.
- [x] **Step 2:** `grep -rn "import UIKit" SpotterKit/Sources` → none; `grep -rnE "DispatchQueue|ObservableObject|@Published|foregroundColor\(|cornerRadius\(|NavigationView|\b(ISO8601)?DateFormatter\b|print\(" Spotter SpotterKit/Sources` → none; `grep -rnE "get_vod|get_series|/movie/|/series/" SpotterKit/Sources` → only `VODFilter`.
- [x] **Step 3:** Update `AGENTS.md`; commit `docs: mark phase 2 complete`.
- [x] **Step 4:** Whole-phase review (reviewer model per AGENTS.md) against spec §6.2, §6.5, §7.5 and this plan's Review Focus; one fix wave.
