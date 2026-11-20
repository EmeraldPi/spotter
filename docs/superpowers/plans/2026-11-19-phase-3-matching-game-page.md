# Phase 3: Matching + Game Page — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every game gets three ranked lists of the user's channels (Broadcast, split into National and Local; Guide; Name) with "also in" tags and persistent user overrides. The game page shows them with a Watch button, and game cards show stream counts. Playback itself is a stub until Phase 4.

**Architecture:** A new package target `Matching` (network alias table as a JSON resource, text and team-phrase rules, three matchers over a prebuilt `MatchIndex`, and a `MatchEngine` that applies overrides and ranking) produces `GameMatches` values defined in `SpotterModels`. The app gains a `MatchStore` (`@MainActor @Observable`). It rebuilds the index only when `SourcesStore.contentRevision` changes, runs matching off the main actor whenever games, content or overrides change (and every 5 min), and persists overrides. The game page and cards read `MatchStore`.

**Tech Stack:** Swift 6.4 / Swift 6 mode, SwiftUI iOS 26 (Liquid Glass), Swift Testing, Foundation only. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-11-17-spotter-design.md` (§6.3 Matching, §7.2 card stream counts, §7.3 Game page, §6.5 persistence) · **Rules:** `AGENTS.md` (hard rules, conventions, Gotchas, Phase 3 carry-overs) · **Previous phase:** `docs/superpowers/plans/2026-11-18-phase-2-iptv-sources.md`

## Global Constraints

- Deployment iOS 26.0; package platforms unchanged; Swift 6 mode, strict concurrency; no new warnings; nothing in `SpotterKit` imports UIKit; one type per file; folders by feature.
- **Matching never runs on the main actor.** Index building and matching are synchronous `Sendable` value code called from `@concurrent` functions (AGENTS.md Gotcha: plain `nonisolated async` runs on the caller's actor).
- **Scale:** must stay usable with 100 000 channels across sources, 300 000 programmes and ~250 games. Candidate lookup goes through token→posting dictionaries, never a games × channels or games × programmes nested scan.
- **Guide IDs are per source.** A `Programme` belongs to the source whose guide it came from; `(sourceID, guideChannelID)` is the key. A `Channel.guideChannelID` that is not in that source's guide channel IDs counts as **unlinked** (carry-over, AGENTS.md).
- **Secrets:** `StreamMatch` holds `Channel` (with its secret `streamURL`) in memory only. Overrides (`overrides.json`) store `ChannelID`, `SourceID`, network keys and game IDs, never URLs. Nothing about channels is logged.
- **No playback yet.** Tapping a stream, Watch, ＋ and ⊞ show the "coming soon" alert defined in Task 8.
- User-facing copy is plain English string literals, exactly as written in this plan.
- Tests: Swift Testing, fixtures and synthetic data only, no live network. Package tests via `swift test --package-path SpotterKit`, app tests via `scripts/test.sh`.
- Commit after each task with a conventional message; subagents never use `git stash`.

## Review Focus

1. **Network near-misses.** For broadcast `ESPN`: `ESPN`, `ESPN HD`, `US: ESPN FHD`, `ESPN (East)`, `ESPN Backup` match; `ESPN2`, `ESPN 2`, `ESPNU`, `ESPN Deportes`, `ESPNews`, `ESPN+ 01` do not. `ESPN+` itself and other streaming services never produce broadcast matches. `FOX` must not match `FOX Sports 1`, `FOX News` or `FOX Deportes`. → Task 3 tests.
2. **Same nicknames across leagues on the same night.** NFL Cardinals at Giants and MLB Cardinals at Giants: a listing "MLB Baseball: Cardinals at Giants" (category "Baseball") matches only the MLB game. A listing with no league or sport word matches both, and the closer start time ranks higher. The same applies to channel names in a `group-title` such as "NFL". → Tasks 4 and 5 tests.
3. **Replays and stale listings.** For a 19:00 game: a 19:00 live airing ranks above a 23:00 "Replay" on another channel. A programme that already ended, one starting 5 h after kickoff, and one mentioning only one team are not listed. → Task 4 tests.
4. **Guide data that doesn't line up.** A channel whose `guideChannelID` isn't in its source's guide gets no guide matches. Two sources that both use guide id `espn.us` don't see each other's programmes. Variants (ESPN HD, FHD, backup) linked to one guide channel are all listed, FHD first, backup last. → Tasks 4 and 6 tests.
5. **Overrides that outlive their targets.** A pin whose channel left the playlist, a pin for a deleted source, and an exclusion for a game no longer in the schedule are ignored without crashing or showing ghost rows. Exclusions older than 7 days are pruned at load. → Tasks 6 and 7 tests.

---

## File Structure

```
SpotterKit/Package.swift                                   + Matching target/product, MatchingTests (Task 2)
SpotterKit/Sources/SpotterNetworking/HTTPByteStream.swift  batchSize precondition (Task 1)
SpotterKit/Sources/Storage/SourceLibrary.swift             sources-file storing seam (Task 1)
SpotterKit/Sources/Storage/SourcesFileStoring.swift        protocol + JSONFileStore conformance (Task 1)
SpotterKit/Sources/Storage/StorageLocation.swift           + matchOverridesFile (Task 7)
SpotterKit/Sources/SpotterModels/                          MatchKind, NetworkRef, StreamMatch, GameMatches,
                                                           NetworkPin, GameExclusion, MatchOverrides (Task 2)
SpotterKit/Sources/Matching/                               MatchText, TeamPhrases, TeamPhraseMatcher, SportWords (Task 2)
                                                           Resources/network-aliases.json, NetworkAlias,
                                                           NetworkAliasTable, NetworkNormalizer, NetworkResolver,
                                                           BroadcastMatcher (Task 3)
                                                           SourceContent, GuideIndex, GuideMatcher (Task 4)
                                                           NameIndex, NameMatcher (Task 5)
                                                           MatchIndex, MatchEngine, MatchRanking,
                                                           MatchSignature (Task 6)
SpotterKit/Tests/MatchingTests/                            one test file per type above + MatchFixtures.swift
Spotter.xcodeproj                                          link product Matching to the app target (Task 7)
Spotter/Stores/SourcesStore.swift                          matchContent() (Task 7)
Spotter/Stores/MatchStore.swift, Spotter/App/MatchingDriver.swift  (Task 7)
SpotterTests/MatchStoreTests.swift, SourcesStoreTests.swift (Task 7; carry-over test in Task 1)
Spotter/Features/Streams/                                  game-page stream UI (Task 8)
Spotter/Features/Games/GameDetailView.swift                (Task 8)
Spotter/App/OpenSearchAction.swift, RootTabView.swift      (Task 8)
Spotter/App/DemoContentArgument.swift                      DEBUG demo data + open-game launch args (Task 8)
Spotter/Features/Games/HeroGameCard.swift, CompactGameCard.swift, StreamCountLabel.swift  (Task 9)
Spotter/Preview Content/PreviewData.swift                  + match fixtures, matchStore() (Tasks 8, 9)
```

---

### Task 1: Phase 2 carry-overs

**Files:** Modify `SpotterKit/Sources/SpotterNetworking/HTTPByteStream.swift`, `SpotterKit/Sources/Storage/SourceLibrary.swift`; create `SpotterKit/Sources/Storage/SourcesFileStoring.swift`. Tests: `SpotterKit/Tests/SpotterNetworkingTests/HTTPByteStreamTests.swift` (or the existing byte-stream test file), `SpotterKit/Tests/StorageTests/SourceLibraryTests.swift`, `SpotterTests/SourcesStoreTests.swift`.

**Interfaces:**
```swift
// HTTPByteStream.init(batching:batchSize:) — `precondition(batchSize > 0, "batchSize must be positive")`
public protocol SourcesFileStoring: Sendable {           // the sources.json read/write seam
  func loadData() async throws -> Data?                  // nil = file missing
  func saveData(_ data: Data) async throws               // atomic write
}
public struct FileSourcesStore: SourcesFileStoring { public init(fileURL: URL) }   // production implementation
// SourceLibrary gains: public init(secrets: any SecretStore, sourcesFileStore: any SourcesFileStoring,
//   quarantineURL: URL?, cacheRoot: @escaping @Sendable (SourceID) -> URL)
// The existing init(secrets:sourcesFile:cacheRoot:) keeps working and builds a FileSourcesStore.
```
`SourceLibrary` keeps encoding and decoding the JSON itself (same format, same ISO8601 dates as `JSONFileStore`), so existing files still load. `quarantineSourcesFile()` keeps working for the file-backed store; with a custom store and `quarantineURL == nil` it throws `.storage`.

- [x] **Step 1: Failing tests.**
  - `batchSizeMustBePositive`: `#expect(processExitsWith: .failure) { _ = HTTPByteStream(batching: AsyncStream<UInt8> { $0.finish() }, batchSize: 0) }`. If exit tests don't build here, drop this test and say so in the report.
  - `libraryRoundTripsThroughCustomStore`: an in-memory `SourcesFileStoring` stub round-trips `save`/`load`.
  - Rewrite `failedSaveDoesNotClobberNewerMove` to be deterministic. Use a gated stub store whose first `saveData` suspends until released and then throws, while later saves succeed. The test:
    1. Starts move 1.
    2. Awaits until the stub reports one save in flight.
    3. Runs move 2 to completion.
    4. Releases the gate.
    5. Expects the final order to be move 2's result, and `libraryProblem == .storage` after move 1 fails.

    It must fail against a `move` with the newer-move guard removed. Show that RED, then restore the guard.
- [x] **Step 2: Run** `swift test --package-path SpotterKit` and `scripts/test.sh`, and paste the FAILING tails.
- [x] **Step 3: Implement** the precondition, `SourcesFileStoring`, `FileSourcesStore` and the new `SourceLibrary` init.
- [x] **Step 4: Run** both commands; paste the PASSING tails (every test target's result line; 0 `warning:` from `Spotter/`, `SpotterTests/`, `SpotterKit/`).
- [x] **Step 5: Commit** `fix: phase 2 carry-overs (byte-stream batch size, deterministic move test)`

---

### Task 2: Match models, `Matching` target, text and team-phrase rules

**Files:**
- Models in `SpotterKit/Sources/SpotterModels/`: `MatchKind.swift`, `NetworkRef.swift`, `StreamMatch.swift`, `GameMatches.swift`, `NetworkPin.swift`, `GameExclusion.swift`, `MatchOverrides.swift`.
- Matching code in `SpotterKit/Sources/Matching/`: `MatchText.swift`, `SportWords.swift`, `TeamPhrases.swift`, `TeamPhraseMatcher.swift`.
- Package: `Package.swift` gets the product and target `Matching` (dependencies `SpotterModels`, `IPTVKit`; `resources: [.process("Resources")]`) and the test target `MatchingTests` (dependencies `Matching`, `SpotterModels`).
- Tests: `SpotterKit/Tests/SpotterModelsTests/MatchModelsTests.swift`, `SpotterKit/Tests/MatchingTests/MatchTextTests.swift`, `TeamPhraseMatcherTests.swift`, and `MatchFixtures.swift` (helpers for building `Game`, `Competitor`, `Channel`, `Programme`, reused by later tasks).

**Interfaces:**
```swift
public enum MatchKind: String, Codable, Sendable, Hashable, CaseIterable { case broadcast, guide, name }  // order = display order
public struct NetworkRef: Codable, Sendable, Hashable { public let key: String; public let displayName: String }
public struct StreamMatch: Identifiable, Sendable, Hashable {
  public var id: ChannelID { channel.id }
  public let channel: Channel; public let sourceName: String; public let sourceOrder: Int
  public let kind: MatchKind; public let score: Int
  public let network: NetworkRef?      // set on broadcast matches
  public let programme: Programme?     // set on guide matches
  public var alsoIn: [MatchKind]       // other lists holding this channel, in MatchKind order, never `kind`
  public var isPinned: Bool
}
public struct GameMatches: Sendable, Hashable {
  public let gameID: String
  public let national: [StreamMatch]; public let local: [StreamMatch]; public let guide: [StreamMatch]; public let name: [StreamMatch]
  public var broadcast: [StreamMatch] { get }            // national + local
  public func list(_ kind: MatchKind) -> [StreamMatch]
  public var best: StreamMatch? { get }                  // first of national, local, guide, name
  public var firstNonEmptyKind: MatchKind? { get }       // Broadcast → Guide → Name
  public var streamCount: Int { get }                    // distinct ChannelIDs across all lists
  public static func empty(gameID: String) -> GameMatches
}
public struct NetworkPin: Codable, Sendable, Hashable { public let networkKey: String; public let sourceID: SourceID; public let channelID: ChannelID }
public struct GameExclusion: Codable, Sendable, Hashable { public let gameID: String; public let channelID: ChannelID; public let createdAt: Date }
public struct MatchOverrides: Codable, Sendable, Hashable {
  public var pins: [NetworkPin]; public var exclusions: [GameExclusion]      // decode missing arrays as []
  public mutating func pin(_ channelID: ChannelID, sourceID: SourceID, networkKey: String)   // replaces any pin for (networkKey, sourceID)
  public mutating func unpin(networkKey: String, sourceID: SourceID)
  public mutating func exclude(_ channelID: ChannelID, gameID: String, now: Date)            // idempotent
  public mutating func pruneExclusions(before cutoff: Date)
  public func pinnedChannel(networkKey: String, sourceID: SourceID) -> ChannelID?
  public func isExcluded(_ channelID: ChannelID, gameID: String) -> Bool
}

// Matching
public enum MatchText {
  /// Folds diacritics and case, maps "&" → "and" and "+" → "plus", splits on anything that isn't a letter or digit.
  public static func tokens(_ text: String) -> [String]
  /// Text up to the first sentence end: ". ", "! ", "? " or a newline (whole text if none). A period does NOT end a
  /// sentence after a single letter ("J. ") or after vs, v, st, mt, ft, no, jr, sr, dr (case-insensitive).
  public static func firstSentence(_ text: String) -> String
  /// Tokens never indexed or used as abbreviations: 1-character tokens plus a fixed stoplist (see Rules).
  public static func isStopword(_ token: String) -> Bool
}
public enum SportWords {
  public static func words(for sport: Sport, league: League) -> Set<String>   // includes league.abbreviation tokens
  /// .conflicting when text has a word of another sport and none of this sport's; .supporting when it has one of its own; else .neutral.
  public static func hint(_ tokens: Set<String>, sport: Sport, league: League) -> SportHint
}
public enum SportHint: Sendable { case supporting, neutral, conflicting }
public struct TeamPhrases: Sendable, Hashable {
  public let phrases: [[String]]            // token runs, deduplicated; empty runs dropped
  public let abbreviation: String?          // single token, nil when excluded
  public init(_ competitor: Competitor, league: League)
}
public enum TeamPhraseMatcher {
  public enum Strength: Sendable { case named, abbreviationOnly }
  /// Both teams found as non-overlapping contiguous token runs; nil if either is missing.
  public static func match(_ tokens: [String], away: TeamPhrases, home: TeamPhrases) -> Strength?
}
```

**Rules:**
- Sport words:

  | Sport | Words |
  |---|---|
  | football | football, nfl, ncaaf, cfb |
  | basketball | basketball, nba, wnba, ncaab, cbb |
  | hockey | hockey, nhl |
  | baseball | baseball, mlb |
  | soccer | soccer, football, futbol, mls, uefa, fifa, premier, liga |
  | tennis | tennis, atp, wta |
  | mma | mma, ufc |

  "football" is in both the football and soccer sets, so it never conflicts between them.
- **Men's vs women's.** A league is women's when its slug contains `women` or is `wnba`. For a women's league the
  tokens `men`, `mens`, `ncaam` conflict; for any other league `women`, `womens`, `ncaaw`, `wnba` conflict. These count
  as `.conflicting` even within the same sport.
- **A league is college** when its slug starts with `college-` or its abbreviation starts with `NCAA`.
- **ESPN's team fields differ by league** (verified in the fixtures). Pro header: `shortName` = nickname ("Lakers"),
  `location` = city. College header: `shortName` = school ("Gonzaga", "Montana St"), `location` = school, the mascot
  only in `displayName` ("Gonzaga Bulldogs"). The CFB site/v2 scoreboard: `shortName` = mascot ("Tigers"). So phrases
  are derived, not taken field by field:
  - always `displayName`;
  - `school`: `location` when present, else `shortName` — used only for college leagues, soccer, and when
    `location == displayName` (national teams);
  - `shortName` when it differs from `location`;
  - `mascot`: `displayName` minus a leading `location` (token-wise) — and for college leagues any phrase that is only a
    mascot (equal to `mascot`, or a `shortName` that isn't a prefix of `displayName`) is dropped. A bare "Tigers" or
    "Bulldogs" never names a college team; "Clemson Tigers", "Clemson", "Gonzaga" do;
  - never `location + " " + shortName` (it duplicates `displayName` for pros and is nonsense for colleges).
- **Individuals** (`.tennis`, `.mma`): split `displayName` on `/` (doubles pairs); for each player, every token with
  ≥ 3 letters is a phrase (initials like "C." are skipped), so "Maristany" names "Guiomar Maristany Zuleta De Reales".
  A doubles side matches when any of its players does.
- **Abbreviation** is used only when it has ≥ 2 letters and `MatchText.isStopword` is false. Stoplist: `at vs v in on
  no of the and or la le el de da di du us uk ca es fr it pt mx br ar au tv hd sd fhd uhd am pm et est pt pst ct cst
  mt mst live game match sport sports net network ch channel ppv`.
- A match that relies on an abbreviation for either team is `.abbreviationOnly`.

- [x] **Step 1: Failing tests.**
  - Models:
    - `GameMatches.best` prefers national over local over guide over name.
    - `firstNonEmptyKind` returns `nil` when everything is empty.
    - `streamCount` counts a channel that is in two lists once.
    - `MatchOverrides` round-trips through JSON.
    - A second pin for the same (network, source) replaces the first.
    - Excluding twice keeps one entry.
    - `pruneExclusions` drops only entries older than the cutoff.
  - Text:
    - `tokens("Atlético Madrid vs. Man Utd")` → `["atletico","madrid","vs","man","utd"]`.
    - `tokens("ESPN+")` → `["espn","plus"]`.
    - `firstSentence("Lakers host Celtics. Replay of 2008.")` → `"Lakers host Celtics."`.
    - `firstSentence("St. Louis Cardinals vs. Chicago Cubs. Live.")` → `"St. Louis Cardinals vs. Chicago Cubs."`.
    - `firstSentence("J. Prochazka vs. A. Stirling. Main event.")` keeps both fighters.
  - Team phrases (build competitors from the real fixture values quoted in the Rules):
    - College: "Gonzaga Bulldogs" (shortName "Gonzaga", location "Gonzaga") vs "Montana State Bobcats" (shortName
      "Montana St"): "Gonzaga vs Montana St" → `.named`; "Bulldogs vs Bobcats" → nil.
    - CFB scoreboard shape (shortName "Tigers", displayName "Clemson Tigers", location "Clemson"): "Tigers vs
      Wildcats" → nil; "Clemson vs Kentucky" → `.named`.
    - Tennis doubles "C. Harrison / N. Skupski" vs "S. Bolelli / A. Vavassori": "Harrison/Skupski v Bolelli/Vavassori"
      → `.named`; "Skupski v Vavassori" → `.named`.
    - Men's vs women's: "NCAAW: Duke vs North Carolina" is `.conflicting` for a men's college basketball game.
    - Abbreviation "LA" (stoplist) is nil; "LAL" is kept.
    - "Los Angeles Lakers at Boston Celtics" → `.named`.
    - "Lakers vs Celtics" → `.named`.
    - "LAL @ BOS" → `.abbreviationOnly`.
    - Only one team present → nil.
    - "Man City v Man United" works for Manchester City (short name "Man City") vs Manchester United (short name "Man United").
    - Overlapping spans don't count twice: "New York Giants" alone is not a Giants-vs-Jets match.
    - The tennis surname rule: "Djokovic v Alcaraz" matches.
  - Sport hint:
    - "MLB Baseball" for an NFL game → `.conflicting`.
    - "NFL Football" → `.supporting`.
    - "Premier League Football" for soccer → `.supporting`.
- [x] **Step 2: Run** `swift test --package-path SpotterKit --filter "MatchModels|MatchText|TeamPhrase"` → FAIL (types missing). Paste the tail.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run** the full package suite → PASS. Paste the tail and the warning count.
- [x] **Step 5: Commit** `feat(matching): match models, text tokens and team-phrase rules`

---

### Task 3: Network alias table and Broadcast matcher

**Files:** Create in `SpotterKit/Sources/Matching/`: `Resources/network-aliases.json`, `NetworkAlias.swift`, `NetworkAliasTable.swift`, `NetworkNormalizer.swift`, `NetworkResolver.swift`, `BroadcastMatcher.swift`. Tests: `NetworkAliasTableTests.swift`, `BroadcastMatcherTests.swift`.

**Interfaces:**
```swift
public struct NetworkAlias: Codable, Sendable, Hashable {
  public let key: String; public let displayName: String
  public let espnNames: [String]       // compared after NetworkNormalizer.normalize
  public let channelNames: [String]    // channel matches when its normalized name EQUALS one of these (normalized)
  public let affiliatePrefix: Bool     // also match local affiliates "<channelName> <number or place> …" (see Rules)
  public let matchable: Bool           // false = streaming service: never a broadcast match
}
public struct NetworkAliasTable: Sendable {
  public static let standard: NetworkAliasTable        // loaded from Bundle.module; a decode failure is a programmer error (fatalError with the file name)
  public init(aliases: [NetworkAlias])
  public func alias(forESPNName normalized: String) -> NetworkAlias?
}
public enum NetworkNormalizer {
  /// "+" → " plus ", "&" → " and ", then ChannelNameNormalizer.normalize. If that leaves nothing (e.g. "USA | HD",
  /// where "usa" was taken for a country prefix), fall back to MatchText.tokens(name) minus quality/backup tokens.
  /// Feed words are NOT dropped here (that would merge "Bally Sports West" with "… East").
  public static func normalize(_ name: String) -> String
  /// Bracket-keeping variant ("NBC Sports [Bay Area]" → "nbc sports bay area"): MatchText.tokens minus quality/backup
  /// tokens and minus a leading allowlisted country prefix.
  public static func normalizeKeepingBrackets(_ name: String) -> String
  /// `normalize` with spaces removed ("spectrum sports net" and "spectrum sportsnet" both → "spectrumsportsnet").
  public static func compact(_ name: String) -> String
  /// "KJZZ-TV" → "kjzz"; nil unless the result matches ^[kw][a-z]{3}$ after stripping a trailing -TV/-DT/-CD/-LD.
  public static func callSign(_ callLetters: String?) -> String?
}
public struct NetworkResolver: Sendable {
  public init(table: NetworkAliasTable = .standard)
  /// Alias match (name, shortName, callLetters, slug) → alias key + alias displayName. Otherwise, for `.tv`/`.unknown`
  /// media: key "name:<normalized name>", displayName = broadcast.shortName (fallback name). `nil` for non-matchable
  /// aliases and for unknown streaming/web broadcasts.
  public func network(for broadcast: Broadcast) -> NetworkRef?
  /// The game's distinct matchable networks, deduplicated by key, in broadcast priority order (national first).
  public func networks(for game: Game) -> [NetworkRef]
}
public struct BroadcastCandidate: Sendable, Hashable { public let channelIndex: Int; public let network: NetworkRef; public let isNational: Bool; public let score: Int }
public struct BroadcastMatcher: Sendable {
  /// Indexes each channel's name and tvgName under normalize, normalizeKeepingBrackets and compact keys, plus a
  /// first-token dictionary for affiliate and call-sign lookups.
  public init(channels: [Channel], resolver: NetworkResolver)
  /// AT MOST ONE candidate per channel: the highest score; on a tie, national beats local, then broadcast priority.
  public func candidates(for game: Game) -> [BroadcastCandidate]
}
```

**Rules:**
- Scores:

  | Match | Score |
  |---|---|
  | alias exact (the channel's normalized name equals a channelName, optionally followed by ONE feed token `east`, `west`, `pacific` or `feed`) | 100 |
  | regional exact (normalized, bracket-keeping or compact form of the broadcast's name/shortName equals the channel's same form) | 90 |
  | affiliate prefix | 80 |
  | call sign (`NetworkNormalizer.callSign` equals the channel's first token; unknown networks only) | 70 |

- **Affiliate rule (owner decision 2026-11-19: number or city both match).** For an alias with `affiliatePrefix`, a
  channel matches when its normalized name starts with the alias's first channel name followed by at least one more
  token, and:
  - the channel's name doesn't exact-match ANY alias (so "FOX Sports 1", "CBS Sports Network", "FOX Deportes" go to
    their own networks), and
  - the next token isn't one of: `sports sport news business deportes soccer life kids family weather nation classic
    classics comedy cinema movies music plus now`.

  So "ABC 7 New York", "ABC New York" and "CBS Chicago" match; "FOX News", "FOX Business", "CBS Sports HQ" and
  "NBC News Now" never do. ("WABC New York" doesn't either: its first token isn't "abc".)
- `network-aliases.json` has, at minimum, the keys below. Each entry lists ESPN's names and the channel spellings in it; the implementer adds obvious spelling variants. Matchable entries:

  | Key | ESPN names | Channel names |
  |---|---|---|
  | `abc` | ABC | `abc` (affiliatePrefix) |
  | `cbs` | CBS | `cbs` (affiliatePrefix) |
  | `nbc` | NBC | `nbc` (affiliatePrefix) |
  | `fox` | FOX | `fox` (affiliatePrefix) |
  | `espn` | ESPN | `espn`, `espn usa` |
  | `espn2` | ESPN2 | `espn2`, `espn 2` |
  | `espnu` | ESPNU | `espnu`, `espn u` |
  | `espnews` | ESPNEWS | `espnews`, `espn news` |
  | `espndeportes` | ESPN Deportes | `espn deportes` |
  | `tnt` | TNT | `tnt` |
  | `tbs` | TBS | `tbs` |
  | `trutv` | truTV | `trutv`, `tru tv` |
  | `fs1` | FS1, Fox Sports 1 | `fs1`, `fox sports 1` |
  | `fs2` | FS2, Fox Sports 2 | `fs2`, `fox sports 2` |
  | `nflnetwork` | NFL Network, NFL Net | `nfl network` |
  | `nbatv` | NBA TV | `nba tv` |
  | `mlbnetwork` | MLB Network | `mlb network` |
  | `nhlnetwork` | NHL Network | `nhl network` |
  | `btn` | Big Ten Network, BTN | `big ten network`, `btn` |
  | `secn` | SEC Network, SECN | `sec network` |
  | `accn` | ACC Network, ACCN | `acc network` |
  | `cbssn` | CBS Sports Network, CBSSN | `cbs sports network`, `cbssn` |
  | `usa` | USA Network, USA Net | `usa network`, `usa` |
  | `foxdeportes` | FOX Deportes | `fox deportes` |
  | `tudn` | TUDN | `tudn` |
  | `univision` | Univision | `univision` |
  | `telemundo` | Telemundo | `telemundo` |
  | `bein` | beIN SPORTS | `bein sports` |
  | `tennischannel` | Tennis Channel | `tennis channel` |
  | `cw` | CW, The CW | `cw`, `the cw` (affiliatePrefix) |
  | `ion` | ION | `ion` |
  | `golf` | Golf Channel | `golf channel` |
  | `golazo` | CBS Sports Golazo, Golazo Network | `cbs sports golazo`, `golazo` |
  | `tsn` | TSN, TSN1–TSN5 (one entry each: `tsn1`…`tsn5`) | `tsn`, `tsn 1`/`tsn1` … |
  | `sportsnet` | Sportsnet, SN, Sportsnet One / East / West / Ontario / Pacific (one entry each) | matching spellings |

  Regional sports networks (YES, MSG, SNY, NESN, Marquee, Monumental, FanDuel Sports Network <region>, ROOT, Altitude, Space City, SportsNet Pittsburgh, Spectrum SportsNet) are deliberately NOT in the table: the regional rule matches them by name, which keeps "FanDuel Sports Network Detroit" from matching "… Ohio".

  Non-matchable (`matchable: false`): ESPN+, ESPN3, ESPN App, SECN+, ACCNX, B1G+, MWN / Mountain West Network, Peacock, Prime Video, Netflix, Paramount+, Apple TV, Max, Disney+, Hulu, DAZN (incl. "DAZN <team>"), FloSports, YouTube, NFL+, NBA League Pass, MLB.TV, MLS Season Pass, NHL Power Play, Fubo, ClipperVision, Jazz+, Spectrum Sports Net +. (The site/v2 scoreboard reports every broadcast with medium `.unknown`, so streaming services must be listed here to be skipped.)

- [x] **Step 1: Failing tests.**
  - Review Focus 1 in full (each positive and negative channel name listed there).
  - `FOX` vs `FOX 5 DC` and `FOX Philadelphia` (match, affiliate, score 80) vs `FOX Sports 1` / `FOX News` /
    `FOX Business` / `FOX Deportes` (no affiliate match for FOX). `CBS Chicago` matches CBS; `CBS Sports Network HD`
    matches only `cbssn`.
  - `Fox Sports 1` resolves to `fs1` and matches channel `FS1 HD`.
  - `ESPN+`, `Prime Video` and `DAZN CLE` give `network(for:) == nil`.
  - Regional `New England Sports Network` / shortName `NESN` matches channel `US: NESN HD` (score 90), and its
    `NetworkRef.displayName` is "NESN".
  - Regional `Spectrum Sports Network` / shortName `Spectrum Sports Net` matches `US: Spectrum SportsNet HD` (compact key).
  - `NBC Sports Bay Area` matches `NBC Sports [Bay Area]` (bracket-keeping key); `Bally Sports West` does NOT match
    `Bally Sports East`.
  - The real fixture broadcast `KJZZ-TV` (callLetters "KJZZ-TV", `header-nba.json`) matches `KJZZ 14 Salt Lake` (70).
  - `USA Network` matches channels `USA Network HD`, `USA East` and `USA | HD`.
  - An unknown `.streaming` broadcast is nil; `ESPN3` with medium `.unknown` is nil.
  - A channel matching via `tvgName` only is found.
  - One channel matching two of the game's networks yields ONE candidate (the higher score); a national and a local
    broadcast to the same network yield one candidate with `isNational == true`.
  - `networks(for:)` deduplicates a game that lists ESPN twice.
  - `NetworkAliasTable.standard` loads, and every alias key is unique.
- [x] **Step 2: Run** `swift test --package-path SpotterKit --filter "NetworkAlias|BroadcastMatcher"` → FAIL. Paste the tail.
- [x] **Step 3: Implement** with a dictionary `[normalizedName: [channelIndex]]` built once in `init`. Affiliate and call-letter lookups use a `[firstToken: [channelIndex]]` dictionary.
- [x] **Step 4: Run** → PASS. Paste the tail.
- [x] **Step 5: Commit** `feat(matching): network alias table and broadcast matcher`

---

### Task 4: Guide index and Guide matcher

**Files:** Create in `SpotterKit/Sources/Matching/`: `SourceContent.swift`, `GuideIndex.swift`, `GuideMatcher.swift`. Tests: `GuideMatcherTests.swift`.

**Interfaces:**
```swift
public struct SourceContent: Sendable {
  public let sourceID: SourceID; public let sourceName: String; public let order: Int   // order = priority (0 first)
  public let channels: [Channel]; public let guideChannelIDs: Set<String>; public let programmes: [Programme]
  public init(sourceID: SourceID, sourceName: String, order: Int, channels: [Channel], guideChannelIDs: Set<String>, programmes: [Programme])
}
public struct GuideCandidate: Sendable, Hashable { public let sourceIndex: Int; public let channelIndex: Int; public let programme: Programme; public let score: Int }
public struct GuideIndex: Sendable {
  /// Tokens per programme = MatchText.tokens(title + " " + subtitle + " " + firstSentence(summary)) + categories.
  /// Builds token → [UInt32 programme ref] postings (skipping MatchText.isStopword tokens and duplicates within one
  /// programme) and (sourceIndex, guideChannelID) → [channelIndex], skipping channels whose guideChannelID isn't in that
  /// source's guideChannelIDs. No per-programme token sets are kept: a candidate is re-tokenized only after it passes
  /// the time filter and the posting intersection.
  public init(sources: [SourceContent])
}
public enum GuideMatcher {
  /// One candidate per channel (its best programme).
  public static func candidates(for game: Game, in index: GuideIndex, now: Date) -> [GuideCandidate]
}
```

**Rules:**
- A programme qualifies only when all of these hold:
  - `stop > now`;
  - it overlaps `[game.start − 30 min, game.start + span]`, where `span` = 4 h, or 8 h for `.mma` and `.tennis`
    (merged cards/sessions: `startDate` is the earliest prelim or match, the competitors are the main event);
  - `programme.start` is within `[game.start − 4 h, game.start + span]`;
  - `TeamPhraseMatcher` finds both teams in its title tokens or in its subtitle + first-sentence tokens;
  - `SportWords.hint` over all its tokens and categories is not `.conflicting`.
- Score:
  - starts at 100;
  - −20 if the match is `.abbreviationOnly`;
  - +15 if the hint is `.supporting`;
  - +10 if the title has the token `live`;
  - −60 if any of these tokens appears in the title, subtitle or first sentence (not the rest of the summary, not
    categories): `replay encore classic classics rerun reair highlights rewind condensed`;
  - −min(30, |Δstart in minutes| / 8), where Δ is measured from `game.start` (for `.mma`/`.tennis`, Δ before
    `game.start + 3 h` counts as 0).
- Candidates come from the intersection of the postings for the away team's phrase first-tokens and the home team's (plus abbreviation tokens). Verification happens after that.

- [x] **Step 1: Failing tests.**
  - Review Focus 2 (Cardinals/Giants NFL vs MLB, with and without league words).
  - Review Focus 3 (live airing beats a 23:00 replay; ended, +5 h and one-team listings are excluded).
  - Review Focus 4 (dangling `guideChannelID` gets no match; colliding `espn.us` ids in two sources stay separate; three variants linked to one guide channel all appear).
  - The first-sentence rule: teams named only in the description's second sentence → no match.
  - A category "Basketball" counts as `.supporting` for an NBA game.
  - One candidate per channel, the best programme kept.
  - The real `header-mma-discovery.json` card (start = earliest prelim 15:00Z, main event Procházka vs Stirling):
    a "UFC Fight Night: Procházka vs. Stirling" listing at 20:00Z matches.
  - "Lakers vs. Celtics. Replay of the 2008 Finals." in the summary does not get the −60 (second sentence).
- [x] **Step 2: Run** `swift test --package-path SpotterKit --filter GuideMatcher` → FAIL. Paste the tail.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run** → PASS. Paste the tail.
- [x] **Step 5: Commit** `feat(matching): guide index and guide matcher`

---

### Task 5: Name index and Name matcher

**Files:** Create in `SpotterKit/Sources/Matching/`: `NameIndex.swift`, `NameMatcher.swift`. Tests: `NameMatcherTests.swift`.

**Interfaces:**
```swift
public struct NameCandidate: Sendable, Hashable { public let sourceIndex: Int; public let channelIndex: Int; public let score: Int }
public struct NameIndex: Sendable {
  /// Postings (UInt32 refs, stopwords skipped) over MatchText.tokens(channel.name) — the RAW name, so bracketed text
  /// like "ESPN+ 05 (Lakers vs Celtics)" stays. No per-channel token sets are kept.
  public init(sources: [SourceContent])
}
public enum NameMatcher {
  public static func candidates(for game: Game, in index: NameIndex) -> [NameCandidate]
}
```

**Rules:**
- A channel qualifies when `TeamPhraseMatcher` finds both teams in its raw-name tokens, and `SportWords.hint` over its name and `group` tokens is not `.conflicting`.
- Score:
  - starts at 100;
  - −20 if the match is `.abbreviationOnly`;
  - +15 if the hint is `.supporting`.

- [x] **Step 1: Failing tests.**
  - `NBA LEAGUE PASS 07 | LAL vs BOS` matches Lakers–Celtics (abbreviation-only, score 80; +15 because "nba" supports it → 95).
  - `PPV 3: Lakers @ Celtics` matches.
  - `ESPN+ 05 (Lakers vs Celtics)` matches, because brackets are kept.
  - `Lakers TV 24/7` doesn't match (one team only).
  - Review Focus 2 for names: `Cardinals vs Giants` in group "NFL Game Pass" matches only the NFL game.
  - A plain `ESPN` channel doesn't match.
- [x] **Step 2: Run** `swift test --package-path SpotterKit --filter NameMatcher` → FAIL. Paste the tail.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run** → PASS. Paste the tail.
- [x] **Step 5: Commit** `feat(matching): channel-name matcher`

---

### Task 6: Match engine, ranking, overrides and scale

**Files:** Create in `SpotterKit/Sources/Matching/`: `MatchIndex.swift`, `MatchRanking.swift`, `MatchEngine.swift`, `MatchSignature.swift`. Tests: `MatchEngineTests.swift`, `MatchScaleTests.swift`.

**Interfaces:**
```swift
public struct MatchIndex: Sendable {
  public let revision: Int                                  // SourcesStore.contentRevision it was built from
  public init(sources: [SourceContent], revision: Int, resolver: NetworkResolver = NetworkResolver())   // builds Broadcast/Guide/Name structures
  public static let empty: MatchIndex
}
public enum MatchRanking {
  /// Returns true when `a` ranks AHEAD of `b` (use with `sorted(by:)`): isPinned first, then score ↓, quality ↓
  /// (StreamQuality order), non-backup before backup, sourceOrder ↑, channel.name ↑, id.rawValue ↑.
  public static func ranksAhead(_ a: StreamMatch, _ b: StreamMatch) -> Bool
}
public enum MatchEngine {
  public static func match(_ games: [Game], index: MatchIndex, overrides: MatchOverrides, now: Date) -> [String: GameMatches]
  @concurrent public static func matchOffMain(_ games: [Game], index: MatchIndex, overrides: MatchOverrides, now: Date) async -> [String: GameMatches]
  @concurrent public static func buildIndexOffMain(_ sources: [SourceContent], revision: Int) async -> MatchIndex
}
public enum MatchSignature {
  /// Hash of what matching reads: id, startDate, status.state, league id/sport/abbreviation, team names and abbreviations, broadcasts.
  /// Scores and clocks are excluded so live polling alone doesn't trigger a rematch.
  public static func of(_ games: [Game]) -> Int
}
```

**Rules:**
- Per game, the engine:
  1. Builds the three candidate lists.
  2. Turns them into `StreamMatch`es (with the source's name and order).
  3. Drops excluded channels for that game.
  4. Applies pins. For each of the game's broadcasts whose network has a pin for a source:
     - if the pinned channel exists in that source and isn't excluded, it goes into the national or local list (following that broadcast) with `isPinned = true` and `network` set;
     - an already-matched copy is marked pinned instead of being duplicated;
     - a pin whose channel no longer exists is ignored.
  5. **Undated event channels (owner decision 2026-11-19).** Name matches carry no date, so when the same pair of
     teams (unordered `TeamKey`s) appears in more than one game of the input, a Name candidate goes only to the
     earliest of those games that isn't `.final`; if all are final, to none. Guide and Broadcast matches are unaffected.
  6. Guarantees each list holds a `ChannelID` at most once and that no channel is in both National and Local
     (National wins), so `ForEach` identity is safe.
  7. Sets `alsoIn`.
  8. Sorts with `MatchRanking.ranksAhead`.
- Every game in the input gets an entry; games with no matches get `GameMatches.empty`.

- [x] **Step 1: Failing tests.**
  - Engine:
    - A channel found by both broadcast and guide carries `alsoIn == [.guide]` in the broadcast list and `[.broadcast]` in the guide list.
    - An exclusion removes the channel from all three lists for that game only.
    - A pin makes a channel named "Sports 1" appear first in National for an ESPN game from that source. A second source's ESPN channel is unaffected and ranked by score.
    - Review Focus 5 (pin to a missing channel, pin for a source not in the content, exclusion for an unknown game: no crash, no extra rows).
    - Ranking: FHD > HD > unknown > SD; backup last among equals; source order breaks the remaining ties.
    - Event channel `PPV 3: Lakers @ Celtics` with Lakers–Celtics today (scheduled) and tomorrow → only today's game
      lists it; with today's game `.final` → only tomorrow's.
    - `best` follows the ranking.
    - `MatchSignature` ignores a score change and changes when a broadcast is added.
  - Scale (`MatchScaleTests`): synthetic content of 3 sources with 100 000 channels in total, 10 000 guide channels and 300 000 programmes, plus 250 games.
    - The test builds the index and matches all games, recording both times with `ContinuousClock` in the report.
    - The test asserts the total is under 20 s in debug and that the planted matches are found.
    - Add `.timeLimit(.minutes(2))`.
- [x] **Step 2: Run** `swift test --package-path SpotterKit --filter "MatchEngine|MatchScale"` → FAIL. Paste the tail.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run** the full package suite → PASS. Paste the tail and the timings.
- [x] **Step 5: Commit** `feat(matching): match engine with overrides, ranking and also-in tags`

---

### Task 7: `MatchStore`, content snapshot and matching driver

**Files:**
- Modify `Spotter/Stores/SourcesStore.swift` and `SpotterKit/Sources/Storage/StorageLocation.swift`.
- Create `Spotter/Stores/MatchStore.swift` and `Spotter/App/MatchingDriver.swift`.
- Wire the driver in `Spotter/App/SpotterApp.swift`.
- `Spotter.xcodeproj`: link the package product `Matching` to the app target (not to `SpotterTests`; AGENTS.md Gotcha).
- Tests: `SpotterTests/MatchStoreTests.swift`, `SpotterTests/SourcesStoreTests.swift`.

**Interfaces:**
```swift
// SourcesStore
func matchContent() async -> [SourceContent]   // enabled sources in priority order (order 0…), cached per contentRevision.
                                               // REPLACES channelsCache/programmesCache: channels() and programmes()
                                               // flatten this one cache (no second copy of 100k channels is kept)
private(set) var hasLoaded: Bool               // true once start() has read sources.json (success or failure)
// ScheduleStore
private(set) var hasLoaded: Bool               // true once start() has read the cached snapshot (before the network refresh)
// StorageLocation
public static var matchOverridesFile: URL       // Application Support/Spotter/overrides.json
// (also fix the stale sourceCacheDirectory comment: guide.bin is encrypted)
// MatchStore
@MainActor @Observable final class MatchStore {
  private(set) var results: [String: GameMatches]
  private(set) var isMatching: Bool
  private(set) var matchedContentRevision: Int? // contentRevision of the last pass that wrote `results`; nil before any
  private(set) var overrides: MatchOverrides
  private(set) var overridesRevision: Int
  private(set) var saveProblem: String?         // "Couldn't save your stream choices."
  init(store: JSONFileStore<MatchOverrides> = JSONFileStore(fileURL: StorageLocation.matchOverridesFile), now: @escaping () -> Date = Date.init)
  func load() async                             // loads, prunes exclusions older than 7 days, saves if pruned
  func matches(for gameID: String) -> GameMatches?
  /// Rebuilds the index (off-main) only when `contentRevision` differs from the current index; then matches off-main.
  /// The in-flight build is kept as a `Task<MatchIndex, Never>` keyed by revision: concurrent calls for the same
  /// revision await it (one `loadContent`, one build); an index for an older revision never replaces a newer one.
  /// A newer call supersedes an older one (generation counter): a superseded pass never writes `results`.
  func update(games: [Game], contentRevision: Int, loadContent: () async -> [SourceContent]) async
  /// True while results are missing or stale for this game: no entry yet, or `matchedContentRevision` is older than
  /// `currentContentRevision`, or a pass is running and the entry is empty. The game page shows "Finding streams…".
  func isPending(gameID: String, currentContentRevision: Int) -> Bool
  func pin(_ match: StreamMatch, to network: NetworkRef)
  func unpin(_ network: NetworkRef, sourceID: SourceID)
  func markWrongGame(_ channelID: ChannelID, gameID: String)
  func waitForSaves() async                     // serialized saves, last mutation wins (same pattern as PreferencesStore)
  #if DEBUG
  convenience init(previewResults: [String: GameMatches])
  #endif
}
// MatchingDriver: ViewModifier applied at the root in SpotterApp. Reads the stores and runs
// .task(id: MatchTrigger(ready:, gamesSignature: MatchSignature.of(games), contentRevision:, overridesRevision:)) {
//   guard ready else { return }   // ready = scheduleStore.hasLoaded && sourcesStore.hasLoaded && matchStore overrides loaded
//   while !Task.isCancelled { await matchStore.update(…); try? await Task.sleep(for: .minutes(5)) } }
// The 5-minute sleep restarting when the trigger changes is intended: a trigger change already rematches.
// `.final` games are matched too (the page still lists streams); cards hide their counts (Task 9).
```
`SpotterApp` creates one `MatchStore`, injects it with `.environment`, and calls `await matchStore.load()` alongside `preferencesStore.load()`.

- [x] **Step 1: Failing app tests.**
  - `SourcesStoreTests.matchContentFollowsPriorityAndSkipsDisabled`: two sources, the second disabled → one `SourceContent`, `order == 0`, with that source's `guideChannelIDs`.
  - `MatchStoreTests`:
    - `updateProducesResults` (fixture games and content).
    - `indexRebuiltOnlyWhenContentRevisionChanges`: count calls to `loadContent`. Two updates with the same revision → 1 call; a new revision → 2.
    - `newerUpdateWins`: the first update's `loadContent` suspends; a second update with different games completes; the first is released → `results` keys equal the second's games.
    - `concurrentSameRevisionBuildsOnce`: two overlapping updates with the same revision → `loadContent` called once.
    - `pendingUntilCurrentContentMatched`: results from revision 1 with current revision 2 → `isPending == true`;
      after a revision-2 pass → false.
  - `SourcesStoreTests.hasLoadedAfterStart` and a `ScheduleStore` equivalent (cache read sets `hasLoaded` before the
    network refresh finishes; build `ESPNScheduleClient` over a suspending stub `HTTPDataLoading`).
    - `pinPersistsAndReloads`, `wrongGamePersistsAndReloads` (new store over the same file).
    - `oldExclusionsPrunedOnLoad` (8-day-old dropped, 1-day-old kept).
    - `overridesRevisionIncrementsOnEachMutation`.
- [x] **Step 2: Run** `scripts/test.sh` → FAIL. Paste the tail.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run** `scripts/test.sh` → PASS (BUILD/TEST SUCCEEDED, 0 `warning:` from `Spotter/`, `SpotterTests/`, `SpotterKit/`). Paste the tail.
- [x] **Step 5: Commit** `feat(app): match store with persisted overrides and off-main matching`

---

### Task 8: Game page

Load the `swiftui-layout-components`, `swiftui-liquid-glass`, `ios-accessibility` and `swiftui-patterns` skills before writing views.

**Files:**
- Create in `Spotter/Features/Streams/`: `WatchButton.swift`, `StreamKindPicker.swift`, `StreamListSection.swift`, `StreamRow.swift`, `StreamRowMenu.swift`, `AlsoInTags.swift`, `ChannelLogoView.swift`, `StreamsStatusView.swift`, `ComingSoonAlert.swift`, `StreamKindSelection.swift`, `StreamRowMenuItems.swift`.
- Create in `Spotter/App/`: `OpenSearchAction.swift` and `DemoContentArgument.swift` (DEBUG only).
- Modify `Spotter/Features/Games/GameDetailView.swift`, `Spotter/Features/Games/GamesView.swift`, `Spotter/App/RootTabView.swift`, `Spotter/App/SpotterApp.swift` and `Spotter/Preview Content/PreviewData.swift`.
- Delete the "Streams coming soon" placeholder.

**Behavior and copy:**
- **Order:** header, then Watch, then the picker, then the selected list.
- **Toolbar:** a `Button("Multiview", systemImage: "rectangle.split.2x2")`.
- **Watch** (`.glassProminent`, full width):
  - title "Watch", with a second line "<channel name> · <source name>" for `matches.best`;
  - hidden when there's no best match.
- **Picker:** segmented, with labels "Broadcast · n", "Guide · n" and "Name · n".
  - It shows `chosen ?? matches.firstNonEmptyKind ?? .broadcast`, where `chosen` is `@State`, set only by the user.
  - So results arriving later still open the first non-empty tab.
- **Broadcast list:** sections "National" and "Local"; an empty section is omitted.
- **Empty tab:** one line of secondary text:

  | Tab | Copy |
  |---|---|
  | Broadcast | "No channels match this game's networks." |
  | Guide | "No guide listings mention both teams." |
  | Name | "No channel names mention both teams." |

- **Row:**
  - `ChannelLogoView` (an `AsyncImage` of `channel.logoURL`, falling back to the `tv` symbol);
  - the channel name, plus a quality badge: `.hd` → "HD", `.fhd` → "FHD", `.uhd` → "4K", `.sd`/`.unknown` → none;
  - a secondary line:
    - Guide tab: "<programme title> · <start>–<stop>" (`.formatted(date: .omitted, time: .shortened)`);
    - other tabs: "<group> · <source name>" when the group, trimmed, is non-empty; else just the source name;
  - `AlsoInTags` ("Also in Guide", "Also in Broadcast", "Also in Name");
  - a pin icon when `isPinned`;
  - a trailing `Button("Add to Multiview", systemImage: "plus.circle")` with `.labelStyle(.iconOnly)`.
- **Row actions:**
  - Tapping the row → `ComingSoonAlert.playback(channelName)`.
  - Long-press (`StreamRowMenu`):
    - one item per network: on Broadcast rows only that row's `network`; on Guide/Name rows every network from
      `NetworkResolver().networks(for: game)` (already deduplicated by key). For each network the item is
      "Stop Always Using for <network>" (`pin.slash`) when
      `overrides.pinnedChannel(networkKey: network.key, sourceID: match.channel.sourceID) == match.channel.id`,
      otherwise "Always Use for <network>" (`pin`). Pin state comes from `overrides`, never from `match.isPinned`;
    - "Wrong Game" (`xmark.circle`, `role: .destructive`).
- **Status** (`StreamsStatusView`), in priority order:
  1. No sources → the existing `SourcesBanner`.
  2. `matchStore.isPending(gameID:currentContentRevision: sourcesStore.contentRevision)` → `ProgressView("Finding streams…")`.
  3. Matched with `streamCount == 0` → `ContentUnavailableView` titled "No streams found", with `tv.slash`, description "None of your channels seem to show this game." and a `Button("Search Channels")`. The button calls `openSearch("\(away.shortName) \(home.shortName)")`.
- **`ComingSoonAlert`** is an enum with two cases:

  | Case | Title | Message |
  |---|---|---|
  | `playback(String)` | "Playback is coming soon" | "Playing <channel> arrives in the next update." |
  | `multiview` | "Multiview is coming soon" | "Watching several games at once arrives in the next update." |

  Both use a single "OK" button. The ＋ button and the toolbar button use `.multiview`.
- **`OpenSearchAction`:** an environment action like `OpenTabAction`. `RootTabView` sets `searchQuery` and selects `.search`.
- **`DemoContentArgument`** (DEBUG): `-SpotterDemoContent` makes `SpotterApp` use `PreviewData` stores (schedule,
  sources, preferences, matches) and, in that mode, skip every `load()`/`start()` call, `handleScenePhase`, and the
  `MatchingDriver`. Seeded data stays exactly as seeded and no network request is made.
  `-SpotterOpenGame <gameID>` pushes that game's page on launch: `GamesView` gets `@State private var path: [GameRoute]`
  with `NavigationStack(path: $path)`, initialized from the argument (empty otherwise). Existing `NavigationLink(value:)`
  navigation keeps working.
- **Previews:** every `#Preview` that renders `GamesView`, `LeagueGamesView`, `GameDetailView`, `FeaturedRow`,
  `LeagueRowView` or a card injects `PreviewData.matchStore()` (grep `#Preview` in `Spotter/Features/Games` and fix each).
- **Accessibility:** each row is one element labeled "<channel>, <source>[, <programme>][, also in …][, pinned]". The ＋ button stays a separate element. The picker segments read their counts.

- [x] **Step 1: Failing app tests** (logic only; views are checked by screenshot).
  - `StreamKindSelectionTests` covers the picker's choice: `chosen == nil` and empty results → `.broadcast`; empty broadcast with a non-empty guide → `.guide`; a user choice sticks.
  - Put the rule in a tiny pure helper `StreamKindSelection.displayed(chosen:matches:) -> MatchKind` (own file in `Spotter/Features/Streams/`).
  - `ComingSoonAlert` copy pinned for both cases.
  - `StreamRowMenuItems.items(for:network:networks:overrides:)` (pure helper, own file) returns
    `[(NetworkRef, isPinned: Bool)]`: a Guide row for a channel already pinned to ESPN yields ESPN with
    `isPinned == true`; a game listing ESPN twice yields one ESPN item.
- [x] **Step 2: Run** `scripts/test.sh` → FAIL. Paste the tail.
- [x] **Step 3: Implement** the views, previews ("Game page – matches", "– only guide", "– no streams", "– no sources", "– finding streams") and the DEBUG arguments.
- [x] **Step 4: Run** `scripts/test.sh` → PASS. Then take clean-install screenshots per AGENTS.md Gotchas (dedicated "Spotter Agent (iPhone 18 Pro)" simulator only — see AGENTS.md Gotchas; fresh derived data, uninstall/install, wait ≥ 5 s), with `-SpotterDemoContent -SpotterOpenGame <live demo game id>`:
  - `docs/screenshots/phase-3/game-page.png`;
  - `game-page-guide.png`, adding `-SpotterInitialStreamKind guide`, a DEBUG argument read by `StreamKindSelection`;
  - `game-page-no-streams.png`, using a demo game with no matches.

  Read each PNG and describe it in the report. Also render the previews via the Xcode MCP `RenderPreview` if it's reachable.
- [x] **Step 5: Commit** `feat(games): game page with stream lists, watch button and overrides`

---

### Task 9: Stream counts on game cards

**Files:** Create `Spotter/Features/Games/StreamCountLabel.swift`. Modify `HeroGameCard.swift`, `CompactGameCard.swift` and the previews that render them (inject `PreviewData.matchStore()`).

**Behavior:**
- **Hero card:** appends "N streams ›" ("1 stream ›" for one) to the meta line.
- **Compact card:** shows `Label("\(n)", systemImage: "play.tv")` before the network in its footer.
- **When counts are hidden:** with no sources, while `isPending` for the game, for `.final` games, and when n == 0.
- **Accessibility:** the card's label gains ", N streams".

- [x] **Step 1: Failing app test.** `StreamCountLabel.text(count:)`: 1 → "1 stream", 3 → "3 streams", 0 → nil.
- [x] **Step 2: Run** → FAIL. Paste the tail.
- [x] **Step 3: Implement.**
- [x] **Step 4: Run** `scripts/test.sh` → PASS. Take the clean-install screenshot `docs/screenshots/phase-3/games-with-counts.png` (`-SpotterDemoContent`); read and describe it.
- [x] **Step 5: Commit** `feat(games): stream counts on game cards`

---

### Task 10: Phase wrap-up

- [x] **Step 1:** `scripts/test.sh` exits 0. Paste every test target's result line plus BUILD/TEST SUCCEEDED.
- [x] **Step 2:** Grep `SpotterKit/Sources` for `import UIKit`. Grep `Spotter` and `SpotterKit/Sources` for `print(`, `DateFormatter`, `ISO8601DateFormatter`, `streamURL` used in any `Text(`, and `os_log`/`Logger(` with channel data. Expect none.
- [x] **Step 3: Update `AGENTS.md`:**
  - **Status:** Phase 3 → "Done (pending phase review)", Phase 4 → "Next"; remove the Phase 3 carry-over block.
  - **Decision log:** dated entries for the network-key scheme (alias keys plus `name:<normalized>`), the per-source guide keying, scoring constants, the 7-day exclusion pruning and the 5-minute rematch tick.
  - **Gotchas:** `ChannelNameNormalizer` drops `+` (use `NetworkNormalizer` for networks); the Name matcher uses raw names (brackets carry teams); the `-SpotterDemoContent` / `-SpotterOpenGame` / `-SpotterInitialStreamKind` arguments.
  - **Plan:** tick the plan's checkboxes, leaving Step 4 here unticked.
- [ ] **Step 4:** Whole-phase review (controller).
- [x] **Step 5: Commit** `docs: mark phase 3 complete`
