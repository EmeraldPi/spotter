# Phase 6 Tranche 2 — UX, Performance Confidence and Audit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `main` readable, reachable and adaptable for people using VoiceOver, large text, forced appearances and iPhone landscape. Prove that a 100k-channel library stays bounded. Run the `app-store-review` eligibility audit and a whole-branch review. Record everything as evidence the owner can accept.

**Architecture:** Same pattern as Tranche 1. Decisions move into small pure seams that tests can reach: `MultiviewChromePolicy` additions, `AutoHidingVisibility.revealOrPerform(performsWhileHidden:_:)`, `GameFavoriteItems`, `FeedCardLayout` and the WCAG math in `TeamColor`. Views only call them. Visual proof comes from two agent-side tools:
- a hosted **render harness** (`EvidenceRenderer`, gated by an environment variable) that draws previews which have no launch flag (ghost guard, Diagnostics fallback, nil logos, "couldn't load") at chosen appearance and text size;
- `scripts/agent-capture.sh`, which captures the agent simulator under the AGENTS simulator rules.

Audits produce findings documents. Only fix-class findings change code.

**Tech Stack:** Swift 6.4 (Swift 6 mode, strict concurrency), SwiftUI, UIKit only in the app/test targets, iOS 26.0, Swift Testing, xcodebuild, `simctl ui`/`simctl io`, `idb ui describe-all`, `osascript` (Simulator menu rotation), `python3 -I` (stdlib only).

**Spec:** `docs/superpowers/specs/2026-11-22-phase-6-hardening-design.md`. This plan covers §5 Tranche 2, items 1–6. Tranche 1 has landed (record: `docs/superpowers/verification/2026-11-22-phase-6-tranche-1.md`). Owner-ordered addition (release-readiness identity, 2026-11-22): Task 2 swaps the bundle identifier to `com.emeraldpi.spotter` (test host `com.emeraldpi.spotterTests`) and the Keychain service to `com.emeraldpi.spotter.secrets`, with a one-time Keychain migration from `io.github.emeraldpi.Spotter.secrets`.

**Renumbering (2026-11-22):** the identity swap was inserted as Task 2, so the former Tasks 2–10 are now Tasks 3–11. Task 1 is unchanged and was dispatched before the renumbering. Its Step 5 text "the *before* images for Tasks 3–4" uses the old numbers: it means the current Tasks 4–5 (Dynamic Type, Visual correctness).

## Global Constraints

- Branch `openchamber/phase-6-tranche-2`. File-system-synchronized groups: add files on disk, never edit the pbxproj. The one exception is Task 2's `PRODUCT_BUNDLE_IDENTIFIER` build-setting edit (four lines, nothing else). One type per file, small structs, no computed-property sub-views.
- Swift 6.4 strict concurrency. Use `@Observable` + `@MainActor` stores, async/await, FormatStyle, Dynamic Type, `foregroundStyle`, `clipShape(.rect(cornerRadius:))`. No GCD, no `AnyView`, no `GeometryReader` where `onGeometryChange`/`containerRelativeFrame` works. Use `Task.sleep(for:)`.
- The hard rules are unchanged: no Rivulet code; AetherEngine from `docs/api.md` only (product `AetherEngine` only, dynamic FFmpeg); no data leaves the device; secrets stay in Keychain; no new third-party dependencies; no VOD/DVR/guide-grid hooks; `SpotterKit` stays UIKit-free.
- Unit tests make no live network requests and never use wall-clock sleeps. Hosted `SpotterTests` never link package products. The render harness is evidence tooling: it runs only when `SPOTTER_EVIDENCE_DIR` is set and non-empty (passed inline as `TEST_RUNNER_SPOTTER_EVIDENCE_DIR=…` on one command, never exported), and may yield to the main actor but never sleeps.
- Simulators:
  - Clean installs, launch arguments, appearance, text-size and rotation changes, and screenshots happen **only** on the agent simulator `0F9489BB-B851-4084-BD4B-AD441DFB84C5`, always targeted by UDID.
  - Every installed Debug build is mirrored to the owner's iPhone `E4622C39-E9F0-40EE-A185-74893B668F50` with an in-place `xcrun simctl install` only. Never uninstall, erase, terminate, launch, rotate, or change appearance or text size on an owner simulator. From Task 2 on, every install is the `com.emeraldpi.spotter` app. On the owner's iPhone it installs **beside** the old `io.github.emeraldpi.Spotter` app, which keeps its data; agents never remove the old app there.
  - At the end of every capture session, restore the agent simulator: `simctl ui … appearance dark`, `content_size large`, portrait.
- Verification matrix (owner): the agent proves dark/light (forced appearance for dark-over-light), large text, iPhone landscape, and code/tests. The owner covers iPad, VoiceOver on a device, and About external-link taps. No new agent iPad simulator.
- Fix boundary (owner): fix crashes, data loss, privacy or secret leaks, and correctness bugs. For this tranche, an accessibility defect counts as a correctness bug when content is clipped or lost at a supported text size, an action cannot be reached with VoiceOver, an interactive element has no label, or text falls below WCAG 4.5:1 on a fixed (non-adaptive) background. Record everything else (spacing, polish, copy nits) as deferred.
- Copy (owner reviews at sign-off). No new visible strings. The only new or changed strings are the accessibility-only ones in Task 3: action names "Favorite \<team\>", "Remove \<team\> from Favorites", "Hide League", the stream-row action names (the same strings as the existing menu items), and league header labels "\<league\>, 1 game" / "\<league\>, N games".
- Commit after each task with a conventional message. Add each task's `AGENTS.md` Decision-log or Gotchas line in the same commit.
- Hosted focused runs use a fresh derived-data directory: `D=$(mktemp -d "${TMPDIR:-/tmp}/spotter-p6t2.XXXXXX")`, then
  `xcodebuild test -project Spotter.xcodeproj -scheme Spotter -destination 'platform=iOS Simulator,id=0F9489BB-B851-4084-BD4B-AD441DFB84C5' -derivedDataPath "$D" -parallel-testing-enabled NO -only-testing:SpotterTests/<Suite>`.
  Always filter at suite level and check that the executed test count is non-zero.
- Text sizes used throughout. AX3 = `DynamicTypeSize.accessibility3` = `UIContentSizeCategory.accessibilityExtraLarge` = `simctl ui … content_size accessibility-extra-large`. AX5 = `.accessibility5` = `.accessibilityExtraExtraExtraLarge` = `accessibility-extra-extra-extra-large`.

## Review Focus

1. **The largest accessibility text size (AX5) with the Games day picker and the Multiview Grid/Focus picker in the top bar.** The bar controls should stay on screen and usable, and the title should not be pushed off. *Task 4:* `ax-audit.py --bounds` on `games-ax5.json` and `--bounds --strict` on `multiview-two-ax5.json` must exit 0 (red before the fix, green after). Bar controls are held to strict containment; scroll content is not (see the Task 3 bounds rules).
2. **A team whose ESPN `color` is white, yellow, pure red or black, or is missing or malformed.** The white text on the Featured card and the game header should stay readable in both app appearances. *Task 5:* `TeamColorContrastTests.whiteTextStaysReadableOnEveryTeamColor`.
3. **A VoiceOver user in Multiview after the 4 s chrome fade.** Stop All and Grid/Focus should stay reachable and act on the first activation. *Task 3:* `MultiviewChromePolicyTests.voiceOverKeepsChromeShown` and `AutoHidingVisibilityTests.performsWhileHiddenRunsActionOnFirstActivation`.
4. **Fast typing against a 100k-channel library.** No published state should ever hold more than 20 teams, 30 games or 50 channels, and the snapshot should load once. *Task 8:* `SearchStoreTests.typingOverHundredThousandChannelsPublishesAtMostTheCaps` and `rapidTypingOverHundredThousandChannelsScansOnce`.
5. **App forced to Light while the system is Dark, then the player is opened and closed.** The player should be dark, and the app should return to Light (the player's `.dark` must not leak). *Task 5:* the capture pair `player-dark-over-forced-light.png` / `after-player-close-forced-light.png`, plus the appearance-override audit, which must list exactly the four production overrides.

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `SpotterTests/EvidenceRenderer.swift` | Create | Renders a SwiftUI view in an off-screen window with forced style, text size and size-class traits; blank check; PNG write |
| `SpotterTests/EvidenceRenderCase.swift` | Create | Enum of named evidence renders (view + options) |
| `SpotterTests/EvidenceRenderCaseView.swift` | Create | `@ViewBuilder` switch that builds each case's view with preview stores |
| `SpotterTests/EvidenceOfflineLoader.swift` | Create | `HTTPDataLoading` stub that fails every request (offline channel-logo cache for renders) |
| `SpotterTests/RenderEvidenceTests.swift` | Create | Harness self-tests (always on) + gated evidence renders |
| `Spotter.xcodeproj/project.pbxproj` | Modify (Task 2) | `PRODUCT_BUNDLE_IDENTIFIER` only: app `com.emeraldpi.spotter`, tests `com.emeraldpi.spotterTests` (Debug + Release) |
| `SpotterKit/Sources/Storage/KeychainSecretStore.swift` | Modify (Task 2) | Default service `com.emeraldpi.spotter.secrets`; one-time legacy-service migration |
| `SpotterKit/Tests/StorageTests/KeychainServiceMigrationTests.swift` | Create (Task 2) | Default service, copy-then-delete migration, existing-value kept, legacy-absent no-op |
| `Spotter/App/SpotterApp.swift` | Modify (Task 2) | Passes the legacy service to the live `KeychainSecretStore` |
| `SpotterKit/Sources/Playback/MultiviewChromePolicy.swift` | Modify | `showsChrome(chromeVisible:voiceOverEnabled:)`, `forcesDarkChrome(hasTiles:)` |
| `SpotterKit/Sources/Playback/AutoHidingVisibility.swift` | Modify | `revealOrPerform(performsWhileHidden:_:)` |
| `SpotterKit/Tests/PlaybackTests/MultiviewChromePolicyTests.swift` | Create | Policy tests |
| `SpotterKit/Tests/PlaybackTests/AutoHidingVisibilityTests.swift` | Modify | VoiceOver reveal-or-perform tests |
| `Spotter/Features/Multiview/MultiviewView.swift`, `MultiviewCanvas.swift` | Modify | Use the policy; VoiceOver keeps chrome; dark chrome via policy |
| `Spotter/Features/Games/GameFavoriteItems.swift` | Create | Pure favorite toggle items + menu/accessibility titles |
| `Spotter/Features/Games/GameFavoriteButtons.swift` | Create | The buttons, shared by the context menu and the accessibility actions |
| `Spotter/Features/Games/GameContextMenu.swift`, `HeroGameCard.swift`, `CompactGameCard.swift` | Modify | Accessibility actions; modifier applied last |
| `Spotter/Features/Games/LeagueRowView.swift` | Modify | Pluralized label, "Hide League" action, scaled compact-card width |
| `Spotter/Features/Streams/StreamRowMenuButtons.swift` | Create | Pin/unpin/Wrong Game buttons shared by the menu and the actions |
| `Spotter/Features/Streams/StreamRowMenu.swift` | Modify | Uses `StreamRowMenuButtons` in both places |
| `SpotterTests/FeedAccessibilityTests.swift` | Create | `GameFavoriteItems`, league label |
| `scripts/ax-audit.py` | Create | Reads `idb ui describe-all` JSON: unlabeled interactive elements, `--bounds` off-screen controls |
| `scripts/agent-capture.sh` | Create | Agent-simulator-only clean install + launch + screenshot (+ describe-all) |
| `scripts/agent-rotate.sh` | Create | Rotates only the agent simulator window, via the Simulator menu |
| `Spotter/App/BarControlTypeSize.swift` | Create | `View.barControlTypeSize()`: caps bar controls at `.xxxLarge` |
| `Spotter/Features/Games/DayPicker.swift`, `Multiview/MultiviewLayoutPicker.swift` | Modify | Apply the cap (only if Task 4 Step 2 is red) |
| `Spotter/Features/Games/FeedCardLayout.swift` | Create | Scaled-and-capped card widths; footer line limit |
| `Spotter/Features/Streams/StreamKindPicker.swift` | Modify (conditional) | `ViewThatFits` segmented → menu |
| `SpotterTests/FeedCardLayoutTests.swift` | Create | Width and line-limit rules |
| `Spotter/Features/Games/TeamColor.swift` | Modify | WCAG luminance window, contrast, `components(hex:)`, `stopComponents`; all stops opaque |
| `Spotter/Features/Games/TeamFallbackBadge.swift` | Create | The one nil-logo badge (TeamLogoView + SearchTeamRow) |
| `Spotter/Features/Games/TeamLogoView.swift` | Modify | Cap the Dynamic Type logo scale at 1.35× (Task 4); use the badge (Task 5) |
| `Spotter/Features/Search/SearchTeamRow.swift` | Modify | Use the badge (scaled in Search) |
| `SpotterTests/TeamLogoAppearanceTests.swift` | Modify | Logo scale cap |
| `SpotterTests/TeamColorContrastTests.swift` | Create | Contrast and no-regression tests |
| `Spotter/Features/About/LicenseParagraphs.swift`, `LicenseTextView.swift` | Create/Modify (conditional) | Paragraph split, only if long-license capture shows blank regions |
| `SpotterTests/SearchStoreTests.swift`, `SpotterTests/SearchResultsListTests.swift` | Modify/Create | 100k typing bounds; restricting never grows |
| `scripts/rules-check.sh` | Create | Hard-rule and convention greps as PASS/FAIL |
| `docs/superpowers/verification/2026-11-22-phase-6-tranche-2-store-audit.md` | Create | App Store eligibility findings |
| `docs/superpowers/verification/2026-11-22-phase-6-tranche-2-branch-review.md` | Create | Whole-branch review findings + triage |
| `docs/superpowers/verification/2026-11-22-phase-6-tranche-2.md` | Create | Evidence record |
| `docs/screenshots/phase-6-tranche-2/` (+ `rendered/`, `ax/`) | Create | Captures, renders, describe-all JSON |
| `AGENTS.md` | Modify | Status, decision log, gotchas |

---

### Task 1: Evidence render harness

Why: the ghost-guard, Diagnostics-fallback, nil-logo and "couldn't load" previews have no launch flag, and Xcode `RenderPreview` needs owner approval. The spec asks for them at accessibility sizes. A hosted harness renders the same views with the same preview stores, offline, and the agent can then inspect the images.

**Files:**
- Create: `SpotterTests/EvidenceRenderer.swift`, `SpotterTests/EvidenceRenderCase.swift`, `SpotterTests/EvidenceRenderCaseView.swift`, `SpotterTests/EvidenceOfflineLoader.swift`, `SpotterTests/RenderEvidenceTests.swift`
- Modify: `AGENTS.md` (Gotchas)

**Interfaces:**
- Consumes: `PreviewData.matchStore()`, `.demoSourcesStore()`, `.preferencesStore()`, `.scheduleStore()`, `PlaybackCoordinator.preview()`, `Phase5PreviewData.nilLogoGame`, `GhostGuardPreviewData.previewGames(now:soccerAge:)`, `.scheduleStore(games:)`, `.diagnosticsStore(_:)` (`.recovered/.empty/.bothFailed`), `GamesEmptyState(presentation:day:filter:retry:)`, `TeamSearchResult(team:league:nextGame:)`, `Competitor.favoriteTeam`.
- Produces:

```swift
@MainActor enum EvidenceRenderer {
    struct Options: Sendable, Equatable {
        var size = CGSize(width: 402, height: 874)
        var style: UIUserInterfaceStyle = .light
        var contentSize: UIContentSizeCategory = .large
        var verticalSizeClass: UIUserInterfaceSizeClass = .regular
    }
    /// `SPOTTER_EVIDENCE_DIR` (forwarded from `TEST_RUNNER_SPOTTER_EVIDENCE_DIR`) as a directory URL; nil when missing or empty (gated renders skip).
    static var outputDirectory: URL? { get }
    static func render(_ view: some View, options: Options) async throws -> UIImage
    static func isBlank(_ image: UIImage) -> Bool          // every sampled pixel equal (16×16 grid)
    static func centerPixel(_ image: UIImage) -> (red: UInt8, green: UInt8, blue: UInt8)
    static func cornerPixel(_ image: UIImage) -> (red: UInt8, green: UInt8, blue: UInt8)   // pixel (2, 2)
    @discardableResult static func writePNG(_ image: UIImage, named: String, to directory: URL) throws -> URL
}
enum EvidenceRenderCase: String, CaseIterable, Sendable { … ; var options: EvidenceRenderer.Options { get } }
struct EvidenceRenderCaseView: View { let renderCase: EvidenceRenderCase }
```

`render` attaches a `UIWindow` to the host app's first connected `UIWindowScene`, with frame `options.size` and `rootViewController = UIHostingController(rootView: view)`. It sets `traitOverrides.userInterfaceStyle`, `.preferredContentSizeCategory` and `.verticalSizeClass` on the hosting controller. Window lifecycle, exactly:
1. Show it with `window.isHidden = false`. **Never** call `makeKeyAndVisible()` or `makeKey()`: that would take the key window from the test host's scene.
2. Right after creating the window, register `defer { window.rootViewController = nil; window.isHidden = true; window.windowScene = nil }`. A throwing or failing render must not leave a visible hosting window (or its `@State`/`.task` work) behind for the next hosted test.
3. Call `layoutIfNeeded()`, yield to the main actor twice, and draw with `UIGraphicsImageRenderer` + `drawHierarchy(in:afterScreenUpdates: true)`.

`outputDirectory` reads `ProcessInfo.processInfo.environment["SPOTTER_EVIDENCE_DIR"]`. `xcodebuild` strips the `TEST_RUNNER_` prefix when it forwards the variable to the test runner. A missing **or empty** value (after trimming whitespace) gives nil. Every gated command passes `TEST_RUNNER_SPOTTER_EVIDENCE_DIR=<abs dir>` **inline, as a prefix of that one `xcodebuild` command**. Never `export` it, so later commands in the same shell never render.

`EvidenceRenderCaseView` applies the same root environment bundle to **every** case, so no subview reads a missing `@Environment` object (that is a runtime crash). The bundle matches `SpotterApp`'s root injection: `.environment(scheduleStore)` (the case's own store for the ghost/diagnostics cases, otherwise `PreviewData.scheduleStore()`), `.environment(PreviewData.preferencesStore())`, `.environment(PreviewData.demoSourcesStore())`, `.environment(PreviewData.matchStore())`, `.environment(PlaybackCoordinator.preview())` and `.environment(\.channelLogoCache, ChannelLogoCache(loader: EvidenceOfflineLoader()))`, where `EvidenceOfflineLoader` (its own file, `SpotterTests/EvidenceOfflineLoader.swift`) is an `HTTPDataLoading` stub that throws `URLError(.notConnectedToInternet)` for every request (no network, in the style of `ChannelLogoCacheTests`' `StubLogoLoader`). The stores are created once per case in a `@State`/`init`, never per body evaluation.

Cases (raw value = file name). Size is 402×874 unless noted; style and text size come from the name:
`nil-logo-cards-light`, `nil-logo-cards-dark` (List with `HeroGameCard` + `CompactGameCard` of `nilLogoGame`, as `NilLogoPreview` does) · `game-header-nil-logo-light`, `…-dark` (`GameHeaderView(game: nilLogoGame)`, 402×420) · `search-team-fallback-light`, `…-dark` (List with one `SearchTeamRow` whose `nextGame` is nil, 402×200) · `games-couldnt-load-light`, `…-dark`, `…-ax3-light` (`GamesEmptyState(.unavailable("Couldn't reach ESPN."))`) · `ghost-before-cutoff-ax3-light`, `ghost-at-cutoff-ax3-dark`, `ghost-mma-ax3-light` (`GamesView` with the three ghost stores, exactly as the `#Preview`s build them) · `diagnostics-recovered-ax3-light`, `diagnostics-empty-ax3-dark`, `diagnostics-both-failed-ax3-light`, `diagnostics-both-failed-ax3-dark` (`NavigationStack { ScheduleDiagnosticsView() }` + `diagnosticsStore`).

- [x] **Step 1: Write the failing tests** in `RenderEvidenceTests` (`@MainActor @Suite(.timeLimit(.minutes(5)))`). They use a private `EnvironmentProbe` view that fills itself with `Color(red: 1, green: 0, blue: 0)` when `@Environment(\.colorScheme) == .dark`, else `Color(red: 0, green: 1, blue: 0)`. It also draws a centered 40×40 square that is `Color(red: 0, green: 0, blue: 1)` when `dynamicTypeSize.isAccessibilitySize`, else white. Color management can shift channels slightly, so the assertions use thresholds.

```swift
@Test func rendersNonBlankImageAtRequestedSize() async throws {
    let image = try await EvidenceRenderer.render(Text("Spotter").padding(), options: .init(size: CGSize(width: 200, height: 100)))
    #expect(image.size == CGSize(width: 200, height: 100))
    #expect(!EvidenceRenderer.isBlank(image))
}
@Test func honoursForcedStyle() async throws {
    let dark = try await EvidenceRenderer.render(EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120), style: .dark))
    let light = try await EvidenceRenderer.render(EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120), style: .light))
    #expect(EvidenceRenderer.cornerPixel(dark).red >= 200 && EvidenceRenderer.cornerPixel(dark).green <= 60)
    #expect(EvidenceRenderer.cornerPixel(light).green >= 200 && EvidenceRenderer.cornerPixel(light).red <= 60)
}
@Test func honoursContentSize() async throws {
    let ax = try await EvidenceRenderer.render(EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120), contentSize: .accessibilityExtraLarge))
    let normal = try await EvidenceRenderer.render(EnvironmentProbe(), options: .init(size: CGSize(width: 120, height: 120)))
    #expect(EvidenceRenderer.centerPixel(ax).blue >= 200 && EvidenceRenderer.centerPixel(ax).red <= 60)
    let white = EvidenceRenderer.centerPixel(normal)
    #expect(white.red >= 240 && white.green >= 240 && white.blue >= 240)
}
@Test(.enabled(if: EvidenceRenderer.outputDirectory != nil), arguments: EvidenceRenderCase.allCases)
func evidence(_ renderCase: EvidenceRenderCase) async throws {
    let image = try await EvidenceRenderer.render(EvidenceRenderCaseView(renderCase: renderCase), options: renderCase.options)
    #expect(!EvidenceRenderer.isBlank(image))
    let url = try EvidenceRenderer.writePNG(image, named: renderCase.rawValue, to: try #require(EvidenceRenderer.outputDirectory))
    #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
}
```

- [x] **Step 2: Run to verify they fail.** Run the focused command with `-only-testing:SpotterTests/RenderEvidenceTests`. Expected: compile failure (`EvidenceRenderer` not defined).

- [x] **Step 3: Implement the five files** with the interfaces above, including the window lifecycle (`isHidden = false`, `defer` teardown), the non-empty `SPOTTER_EVIDENCE_DIR` read and the full six-part environment bundle in `EvidenceRenderCaseView`. `writePNG` creates the directory if needed and writes `<named>.png` with `pngData()`.

- [x] **Step 4: Run the always-on tests.** Run the same command, with no evidence variable set in the shell (`env | grep SPOTTER_EVIDENCE` prints nothing). Expected: 3 passed and the parameterized test skipped (no env).

- [x] **Step 5: Run the gated renders.**
  `TEST_RUNNER_SPOTTER_EVIDENCE_DIR="$PWD/docs/screenshots/phase-6-tranche-2/rendered/baseline" xcodebuild test … -only-testing:SpotterTests/RenderEvidenceTests`
  The variable is an inline prefix of this one command only; never `export` it. Expected: 3 + 16 passed and 16 PNGs on disk. If the parameterized test still reports skipped, env propagation failed: stop and report BLOCKED with the log. A missing-environment crash in any case means the bundle is incomplete: fix `EvidenceRenderCaseView`, never the view under test. Open every PNG (Read tool) and record one line per image: what it shows, and whether any text is clipped or illegible. These are the *before* images for Tasks 4–5.

- [x] **Step 6: Commit**

```bash
git add SpotterTests/EvidenceRenderer.swift SpotterTests/EvidenceRenderCase.swift SpotterTests/EvidenceRenderCaseView.swift SpotterTests/EvidenceOfflineLoader.swift SpotterTests/RenderEvidenceTests.swift docs/screenshots/phase-6-tranche-2/rendered/baseline AGENTS.md
git commit -m "test(evidence): hosted render harness for flagless previews at forced appearance and text size"
```
Gotcha line: "Render harness (Phase 6 T2): `TEST_RUNNER_SPOTTER_EVIDENCE_DIR=<abs dir> xcodebuild test … -only-testing:SpotterTests/RenderEvidenceTests` (inline prefix, never exported; the runner sees `SPOTTER_EVIDENCE_DIR`) writes `EvidenceRenderCase` PNGs (off-screen window shown with `isHidden = false`, never made key, torn down in a `defer`; trait overrides; all six root environment values injected). Without the variable, or with an empty one, the evidence cases skip. A render is not a device capture; glass/material may differ from the simulator."

---

### Task 2: Release identity — bundle ID and Keychain service swap with one-time migration

Why (owner-ordered, release readiness): the app ships as `com.emeraldpi.spotter`, not the Phase 1 placeholder `io.github.emeraldpi.Spotter`. The Keychain service moves with it. This task lands before Task 3, because Tasks 3–11 write scripts and run captures that name the bundle ID.

Owner decisions (pinned, verbatim):
- App bundle ID `com.emeraldpi.spotter`; test host `com.emeraldpi.spotterTests`; Keychain service default `com.emeraldpi.spotter.secrets`.
- **[SUPERSEDED by owner decision, final fix wave: the Keychain migration (everything below about `migratingFrom`, `legacyService`, `KeychainServiceMigrationTests`) was removed; only the `com.emeraldpi.spotter.secrets` default remains.]**
- Existing installs: a one-time Keychain migration (read old-service items, write them to the new service, then delete the old-service items). The fresh app container (`sources.json`, preferences, caches) is **accepted and recorded, not migrated**: owners re-add sources.

No other product behavior changes. Historical plans keep the old ID (history is not rewritten). The existing `io.github.emeraldpi.Spotter.tests.<uuid>` strings in `SecretStoreTests` stay (test-only, arbitrary). The GitHub source URL in `AboutCatalog` is unrelated and stays.

Task 1 shares no source, test or script file with this task. Both add a line to `AGENTS.md`, in different sections (Task 1: Gotchas; this task: Decision log + the Phase 2 secrets-model line), so commit this task after Task 1's commit.

**Files:**
- Modify: `Spotter.xcodeproj/project.pbxproj` (the four `PRODUCT_BUNDLE_IDENTIFIER` lines only: app Debug/Release `io.github.emeraldpi.Spotter` → `com.emeraldpi.spotter`, tests Debug/Release `io.github.emeraldpi.SpotterTests` → `com.emeraldpi.spotterTests`)
- Modify: `SpotterKit/Sources/Storage/KeychainSecretStore.swift`, `Spotter/App/SpotterApp.swift:44`
- Create: `SpotterKit/Tests/StorageTests/KeychainServiceMigrationTests.swift`
- Create: `docs/screenshots/phase-6-tranche-2/identity/`
- Modify: `AGENTS.md` (the 2026-11-19 secrets-model line, plus a Decision-log line)

**Interfaces:**
- Consumes: `SecretStore`, `KeychainError`, the existing `baseQuery`/`addQuery` helpers, `SourceLibrary(secrets:)` (its `CacheKeyProvider` shares the same store).
- Produces:

```swift
public actor KeychainSecretStore: SecretStore {
    public static let defaultService = "com.emeraldpi.spotter.secrets"
    /// The pre-release service (bundle ID `io.github.emeraldpi.Spotter`), migrated once.
    public static let legacyService = "io.github.emeraldpi.Spotter.secrets"
    let service: String            // internal (was private), so @testable tests can read the default
    public init(service: String = KeychainSecretStore.defaultService, migratingFrom legacyService: String? = nil)
}
```

Trigger point: `SpotterApp.init` builds the app's only live store, `SourceLibrary(secrets: KeychainSecretStore())`. It becomes `KeychainSecretStore(migratingFrom: KeychainSecretStore.legacyService)`. The migration is lazy and runs inside the actor: once per store instance, before the first `data(for:)`, `setData(_:for:)` or `storeIfAbsent(_:for:)` (source secrets or the cache key, the first time `SourcesStore` touches the Keychain). The Security calls are synchronous inside the actor, so no other operation interleaves with the migration. There is no new launch hook, await or UI. Algorithm:
1. If `legacyService` is nil or equal to `service`, the migration is done (nothing to do).
2. List the legacy accounts with `SecItemCopyMatching` (generic password, `kSecAttrService = legacyService`, `kSecMatchLimitAll`, `kSecReturnAttributes`, plus `kSecUseDataProtectionKeychain` on iOS/tvOS as in `baseQuery`). Data is not requested here: iOS rejects `kSecReturnData` with `kSecMatchLimitAll`. `errSecItemNotFound` means the legacy service is absent, so there is nothing to do.
3. For each account: read its legacy data (one item). Write it to `service` with add-if-absent semantics (`SecItemAdd` through `addQuery`, so the item stays `AfterFirstUnlockThisDeviceOnly`). `errSecDuplicateItem` keeps the value already in the new service (new wins). **Only after** the add succeeds or finds a duplicate, delete that account's legacy item (service + account). Copy first, then delete; never delete before the new value exists.
4. The migration is tolerant. A failure on one account leaves that legacy item in place and moves on to the next. A failed listing leaves everything in place. Migration errors are never thrown into the caller's operation, which proceeds normally. The store is marked migrated for this instance either way, so the next launch retries whatever is left. Nothing is logged (no logging in production code).

What this migration can reach (record, do not work around): Keychain items are scoped to the app's access group, which comes from the app identifier. A new bundle ID gets a new default access group, so on a device the `com.emeraldpi.spotter` app normally cannot see items written by the `io.github.emeraldpi.Spotter` app. In that case the migration takes the legacy-absent no-op path. Because the container is fresh too (`sources.json` is empty), any migrated `source.<uuid>` secrets would belong to sources that no longer exist in the new app. Both outcomes fall within the owner's accepted "fresh container, re-add sources" behavior. The evidence record (Task 11) states this; no extra cleanup or access-group entitlement is added.

- [x] **Step 1: Write the failing tests** in `KeychainServiceMigrationTests` (`@Suite struct`, `@testable import Storage`). Every test uses UUID-suffixed services, `com.emeraldpi.spotter.tests.<uuid>` for the new service and `com.emeraldpi.spotter.tests.legacy.<uuid>` for the legacy one. It deletes both in a `defer` (the `SecretStoreTests.deleteService` pattern, copied as a private helper) and wraps Keychain bodies in the existing `catch let error as KeychainError where error.status == -34018 { withKnownIssue(…) }` pattern.
  - `defaultServiceIsTheNewIdentifier`: `KeychainSecretStore.defaultService == "com.emeraldpi.spotter.secrets"`, `KeychainSecretStore.legacyService == "io.github.emeraldpi.Spotter.secrets"`, and `await KeychainSecretStore().service == "com.emeraldpi.spotter.secrets"` (no Keychain access).
  - `migrationCopiesThenDeletesLegacyItems`: seed the legacy service through `KeychainSecretStore(service: legacy)` with `"source.A" = "secret-a"` and `"cache-key" = 32 bytes`. Create `KeychainSecretStore(service: new, migratingFrom: legacy)`. Its first `data(for: "source.A")` returns `"secret-a"`, and `data(for: "cache-key")` returns the 32 bytes. A fresh `KeychainSecretStore(service: legacy)` then returns nil for both accounts. If the attributes are reported, the migrated items' `kSecAttrAccessible` is `AfterFirstUnlockThisDeviceOnly` (same query shape as `keychainRoundTripAndDelete`).
  - `migrationKeepsAnExistingNewValue`: the new service already holds `"cache-key" = "new"` and the legacy service holds `"cache-key" = "old"`. After the first operation on the migrating store, the value is `"new"` and the legacy item is gone.
  - `absentLegacyServiceIsANoOp`: `migratingFrom:` names a never-written service. `setData`/`data` round-trip normally and nothing throws. `KeychainSecretStore(service: new, migratingFrom: new)` also round-trips (same-service no-op).

- [x] **Step 2: Run them to verify they fail.** Run: `swift test --package-path SpotterKit --filter KeychainServiceMigrationTests`. Expected: compile failure (`defaultService`, `legacyService` and `migratingFrom:` are not defined).

- [x] **Step 3: Implement** `KeychainSecretStore` per Interfaces: the static constants, the `migratingFrom:` init, `service` made internal, a private `migrateIfNeeded()` called first in each of the three public methods, and the algorithm above. Keep `baseQuery`/`addQuery` unchanged and reuse them for the new service; the legacy queries use the same shape with `legacyService`. `SpotterApp.swift:44` becomes `SourceLibrary(secrets: KeychainSecretStore(migratingFrom: KeychainSecretStore.legacyService))`. No other call site changes: previews and tests use `InMemorySecretStore`.

- [x] **Step 4: Run the package tests.** `swift test --package-path SpotterKit --filter 'KeychainServiceMigrationTests|SecretStoreTests'` gives 4 new tests passed (or a recorded `-34018` known issue, exactly as `SecretStoreTests` allows) and the existing `SecretStoreTests` unchanged. Then run `swift test --package-path SpotterKit`, which exits 0. Record the total (Tranche 1 baseline 650, + 4).

- [x] **Step 5: Swap the bundle identifiers.** Edit the four `PRODUCT_BUNDLE_IDENTIFIER` lines in `Spotter.xcodeproj/project.pbxproj` (today `:323`, `:352` app; `:368`, `:385` tests) and nothing else. Verify:
  - `grep -n PRODUCT_BUNDLE_IDENTIFIER Spotter.xcodeproj/project.pbxproj` prints exactly four lines: two `com.emeraldpi.spotter;`, two `com.emeraldpi.spotterTests;`.
  - `git diff --numstat Spotter.xcodeproj/project.pbxproj` prints `4	4`.
  - Build Debug into a fresh `$D`. `plutil -extract CFBundleIdentifier raw "$D/Build/Products/Debug-iphonesimulator/Spotter.app/Info.plist"` prints `com.emeraldpi.spotter`.
  - `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` exits 0. The hosted suite still finds its host under the new test-host ID. Record the totals (hosted baseline 447, unchanged by this task). The script's in-place mirror installs the new app on the owner's iPhone beside the old one.

- [x] **Step 6: Agent simulator identity check.** On the agent simulator only (`0F9489BB-B851-4084-BD4B-AD441DFB84C5`, booted by UDID):
  - remove the old-ID app with `xcrun simctl uninstall 0F9489BB-B851-4084-BD4B-AD441DFB84C5 io.github.emeraldpi.Spotter` (ignore "not installed"), so later captures and `idb` see one Spotter;
  - `terminate`/`uninstall`/`install`/`launch com.emeraldpi.spotter -SpotterDemoContent -SpotterInitialTab games`, wait ≥ 4 s, then `xcrun simctl io 0F9489BB-B851-4084-BD4B-AD441DFB84C5 screenshot docs/screenshots/phase-6-tranche-2/identity/games-new-bundle-id.png`;
  - `xcrun simctl get_app_container 0F9489BB-B851-4084-BD4B-AD441DFB84C5 com.emeraldpi.spotter` exits 0, and the same command for `io.github.emeraldpi.Spotter` fails.

  Inspect the screenshot (the Games demo feed renders). Mirror in place to the owner's iPhone (`xcrun simctl install E4622C39-E9F0-40EE-A185-74893B668F50 <Spotter.app>` only). Never uninstall the old app there: it keeps the owner's sources, and the new app starts with no sources (the accepted fresh container). Restore the agent simulator (dark, `content_size large`, portrait).

- [x] **Step 7: Move the in-repo references.**
  - `AGENTS.md` 2026-11-19 secrets-model line: the service becomes `com.emeraldpi.spotter.secrets`, with "(was `io.github.emeraldpi.Spotter.secrets` until Phase 6 T2 Task 2; migrated once)".
  - This plan: Task 3's `scripts/agent-capture.sh` spec already names `com.emeraldpi.spotter` for `terminate`/`uninstall`/`launch`. Every new script in Tasks 3–11 uses `com.emeraldpi.spotter`.
  - Then run `grep -rn 'io\.github\.emeraldpi' --exclude-dir=.git .`. Every remaining hit must be one of: the historical plans (`2026-11-17-phase-1…`, `2026-11-18-phase-2…`, `2026-11-20-phase-4…`, `2026-11-21-phase-5…`, `2026-11-22-ghost-guard…`); the `SecretStoreTests` `.tests.<uuid>` strings; `KeychainSecretStore.legacyService` and its doc comment; this plan's and `AGENTS.md`'s descriptions of the legacy ID. Paste the classified list into the commit body. Any other hit (for example a script or capture command) is moved to the new ID in this step.

- [x] **Step 8: Commit**

```bash
git add SpotterKit/Tests/StorageTests/KeychainServiceMigrationTests.swift docs/screenshots/phase-6-tranche-2/identity
git commit -am "chore(identity): bundle ID com.emeraldpi.spotter and Keychain service swap with one-time legacy migration"
```
Decision-log line: "2026-11-22 — Phase 6 T2 Task 2 (release identity, owner-ordered): the app bundle ID is `com.emeraldpi.spotter` (test host `com.emeraldpi.spotterTests`), replacing the placeholder `io.github.emeraldpi.Spotter`. The Keychain service default is `KeychainSecretStore.defaultService` = `com.emeraldpi.spotter.secrets`. The live store (`SpotterApp`) passes `migratingFrom: KeychainSecretStore.legacyService` (`io.github.emeraldpi.Spotter.secrets`). Once per store instance, before its first operation, it lists the legacy accounts, copies each with add-if-absent (an existing new value wins), and only then deletes that legacy item. A legacy service that is absent or unreadable is a no-op, failures leave legacy items for the next launch, and nothing is thrown or logged. The app container is NOT migrated: a new bundle ID is a fresh install, so `sources.json`, preferences and caches start empty and owners re-add sources (owner-accepted). Keychain access groups follow the app identifier, so on a device the new app normally cannot read the old app's items and the migration is a no-op there. The old app stays installed beside the new one on the owner's simulator. Historical plans keep the old ID."

---

### Task 3: VoiceOver reachability (Multiview chrome, card, league and stream-row actions)

Defects found by reading the code:
- `MultiviewView` hides Stop All and the layout picker from accessibility once the chrome fades after 4 s. A tile's VoiceOver default action (`select()` only) does not call `onTap()`, so it does not reveal the chrome the way a tap does, and VoiceOver users lose both controls. Even when the controls are visible, `revealOrPerform` swallows the first activation. The tab-bar inset and the chrome animation are keyed on `chrome.isVisible`, so they stop following the chrome VoiceOver keeps on screen.
- `SourceRow` always offers the "Refresh Now" accessibility action, but the context menu and swipe action offer it only for an enabled source.
- "Hide League" and the stream-row pin and Wrong Game actions exist only in context menus.
- The league header says "1 games".

**Files:**
- Modify: `SpotterKit/Sources/Playback/MultiviewChromePolicy.swift`, `SpotterKit/Sources/Playback/AutoHidingVisibility.swift`, `Spotter/Features/Multiview/MultiviewView.swift`, `Spotter/Features/Multiview/MultiviewCanvas.swift`, `Spotter/Features/Multiview/MultiviewTileView.swift`, `Spotter/Features/Sources/SourceRow.swift`
- Create: `SpotterKit/Tests/PlaybackTests/MultiviewChromePolicyTests.swift`; modify `AutoHidingVisibilityTests.swift`
- Create: `Spotter/Features/Games/GameFavoriteItems.swift`, `GameFavoriteButtons.swift`, `Spotter/Features/Streams/StreamRowMenuButtons.swift`, `SpotterTests/FeedAccessibilityTests.swift`, `scripts/ax-audit.py`
- Modify: `GameContextMenu.swift`, `HeroGameCard.swift`, `CompactGameCard.swift`, `LeagueRowView.swift`, `StreamRowMenu.swift`

**Interfaces:**
- Consumes: `AutoHidingVisibility.interact()/isVisible`, `PreferencesStore.toggleFavorite(_:)`, `setHidden(_:leagueID:)`, `Preferences.isFavorite(_:)`, `StreamRowMenuItems.items(for:network:networks:overrides:)`, `MatchStore.pin/unpin/markWrongGame`.
- Produces:
  - `MultiviewChromePolicy.showsChrome(chromeVisible: Bool, voiceOverEnabled: Bool) -> Bool` (= `chromeVisible || voiceOverEnabled`)
  - `AutoHidingVisibility.revealOrPerform(performsWhileHidden: Bool, _ action: () -> Void) -> Bool` (`@discardableResult`). With `performsWhileHidden == false` it behaves exactly like today's `revealOrPerform(_:)`, which now forwards to it. With `true` it calls `interact()`, then runs `action`, and returns true.
  - `enum GameFavoriteItems { static func items(for game: Game, preferences: Preferences) -> [(competitor: Competitor, isFavorite: Bool)]; static func menuTitle(shortName: String, isFavorite: Bool) -> String; static func accessibilityTitle(shortName: String, isFavorite: Bool) -> String }`: away then home, de-duplicated by `key`.
  - `struct GameFavoriteButtons: View { let game: Game; let forAccessibility: Bool }`
  - `struct StreamRowMenuButtons: View { let match: StreamMatch; let gameID: String; let networks: [NetworkRef] }`
  - `LeagueRowView.accessibilityLabel(leagueName: String, gameCount: Int) -> String` (static)
  - `scripts/ax-audit.py [--bounds] [--strict] [--top-band <pt, default 120>] < describe-all.json`. Interactive = role/type Button, Link, Toggle, Slider, TextField, SearchField, or any element with custom actions. It prints `UNLABELED <type> <frame>` for an interactive element whose `AXLabel` is empty or missing. It also prints `ACTIONS <label>: <custom_actions>` lines for information (no effect on the exit code). Exit 1 if any `UNLABELED`, `ZEROSIZE` or `OFFSCREEN` line was printed.

    `describe-all` is a flat list with no parent/scroll-view information. `--bounds` therefore separates **bar controls** from **content** by label and geometry, so off-screen scroll content (vertical `ScrollView`/`List` rows below the fold, horizontal carousel cards past the first) is never a false positive at AX3, AX5 or in landscape. `A` is the `Application` element's frame and `ε = 0.5` pt. The rules:
    1. **Every interactive element:** `width <= 0` or `height <= 0` prints `ZEROSIZE <label> <frame>`.
    2. **Bar controls**, strict containment. An interactive element is a bar control if its `AXLabel` is one of the tab and toolbar labels (`Games`, `Multiview`, `Sources`, `Settings`, `Search`, `Today`, `Tomorrow`, `Grid`, `Focus`, `Stop All`, `Back`) or its frame lies entirely within the top band `[A.y, A.y + top-band)`. Each bar control's frame must lie fully inside `A` on both axes (± ε), else it prints `OFFSCREEN bar <label> <frame>`. This is the Review Focus 1 check (day picker, Grid/Focus, Stop All, tab items).
    3. **Content** (every other interactive element):
       - vertical overflow (above `A.y` or below `A.maxY`) is scrolling and never reported;
       - `x < A.x − ε` (left of the screen at launch) prints `OFFSCREEN left <label> <frame>`;
       - for right overflow, group content elements into rows by overlapping vertical spans and sort each row by `x`. Only the **first** element of a row must be fully inside `[A.x, A.maxX]` (± ε), else `OFFSCREEN row-start <label> <frame>`. Later elements of a row may extend past `A.maxX`: that is a horizontal carousel (`FeaturedRow`, `LeagueRowView`, `FilterChipRow`).
    4. **`--strict`** (screens with no scroll content: `player`, `multiview-*`): every interactive element is treated as a bar control (rule 2).
  - `scripts/agent-capture.sh <out.png> [--appearance light|dark] [--content-size <simctl size>] [--wait <seconds, default 5>] [--describe <out.json>] -- <launch args…>`, with `SPOTTER_APP` set to the Debug `.app`. The UDID `0F9489BB-B851-4084-BD4B-AD441DFB84C5` is a hard-coded constant (no override). Sequence: `simctl boot` (ignore "already booted"), optional `ui appearance` / `ui content_size`, `terminate com.emeraldpi.spotter`, `uninstall com.emeraldpi.spotter`, `install`, `launch com.emeraldpi.spotter <args>`, wait, `io screenshot`, optional `idb ui describe-all --udid <UDID> --json > out.json` (drop `--json` if this idb rejects it; the output is JSON either way). It never touches any other UDID. **Every `-SpotterPlaybackDemo` (player) capture in this plan passes `--wait 2`**: the player chrome (`AutoHidingVisibility`) fades at 4 s, after which `PlayerControls` is invisible and `accessibilityHidden`, so neither the screenshot nor describe-all/`idb ui tap` would find the controls.

- [x] **Step 1: Write the failing package tests**
  - `MultiviewChromePolicyTests.voiceOverKeepsChromeShown`: `showsChrome(chromeVisible: false, voiceOverEnabled: true) == true`, `(true, false) == true`, `(false, false) == false`.
  - `AutoHidingVisibilityTests.performsWhileHiddenRunsActionOnFirstActivation`: hidden visibility with an injected never-firing `PlaybackTiming` (the suite's existing fake). `revealOrPerform(performsWhileHidden: true) { ran += 1 }` returns true, `ran == 1`, `isVisible == true`.
  - `AutoHidingVisibilityTests.defaultRevealOrPerformStillRevealsFirst`: hidden. `revealOrPerform { ran += 1 }` returns false and `ran == 0`; a second call returns true and `ran == 1`.

- [x] **Step 2: Run them to verify they fail.** Run: `swift test --package-path SpotterKit --filter 'MultiviewChromePolicyTests|AutoHidingVisibilityTests'`. Expected: compile failure.

- [x] **Step 3: Implement both package members**, then wire `MultiviewView`, `MultiviewCanvas` and `MultiviewTileView`. After this step, no layout, animation or inset decision in these three files reads `chrome.isVisible` directly. The only direct reads left are the `showsChrome(chromeVisible:voiceOverEnabled:)` / `showsTabBar` policy calls.
  - `MultiviewView`: compute `let showsChrome = MultiviewChromePolicy.showsChrome(chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled)` once. Use it for:
    - both toolbar items' `.opacity` and `.accessibilityHidden(!showsChrome)` (today `MultiviewView.swift:72-73, 84-85`);
    - **both** tab-bar inset samples: `.onGeometryChange` calls `tabBarInset.sample(live: $0, chromeVisible: showsChrome)` (today `:49`), and the `.onChange` at `:101-103` becomes `.onChange(of: showsChrome) { _, shows in tabBarInset.sample(live: liveBottomInset, chromeVisible: shows) }`. With VoiceOver on, the tab bar stays visible after the 4 s fade, so the inset must keep sampling, or a rotation or layout pass would let the visible tile stripe collide with the visible tab bar;
    - `.animation(reduceMotion ? nil : .smooth, value: showsChrome)` (today `:100`, keyed on `chrome.isVisible`).
  - Stop All and the layout setter call `chrome.revealOrPerform(performsWhileHidden: voiceOverEnabled) { … }`.
  - `MultiviewCanvas` reads `@Environment(\.accessibilityVoiceOverEnabled)` and computes the same `showsChrome`. It passes `showsChrome: showsChrome` to each tile (today `MultiviewCanvas.swift:26` passes `chrome.isVisible`) and keys its `.animation` on `showsChrome` (today `:35`).
  - `MultiviewTileView`: the default `.accessibilityAction` (today `MultiviewTileView.swift:67`, `select()` only) becomes `.accessibilityAction { onTap(); select() }`, the same as `.onTapGesture` at `:52-55`. A VoiceOver activation then also reveals and refreshes the chrome, as a tap does.

  Run the package tests again: they pass.

- [x] **Step 4: Write the failing hosted tests** in `FeedAccessibilityTests`:
  - `favoriteItemsListAwayThenHomeWithState`: for `PreviewData.liveGame` with preferences favoriting the home key, items are `[away: false, home: true]`.
  - `favoriteTitles`: `menuTitle("Lakers", false) == "★ Favorite Lakers"`, `menuTitle("Lakers", true) == "Remove Lakers from Favorites"`, `accessibilityTitle("Lakers", false) == "Favorite Lakers"`, `accessibilityTitle("Lakers", true) == "Remove Lakers from Favorites"`.
  - `leagueLabelIsPluralized`: `accessibilityLabel(leagueName: "NBA", gameCount: 1) == "NBA, 1 game"`, `(…, 3) == "NBA, 3 games"`, `(…, 0) == "NBA, 0 games"`.

- [x] **Step 5: Run them to verify they fail.** Run the focused command with `-only-testing:SpotterTests/FeedAccessibilityTests`. Expected: compile failure.

- [x] **Step 6: Implement the app side.**
  - `GameFavoriteButtons` renders one `Button` per item, titled by `menuTitle` or `accessibilityTitle`, calling `toggleFavorite(competitor.favoriteTeam)`.
  - `GameContextMenu` becomes `content.contextMenu { GameFavoriteButtons(game:, forAccessibility: false) }.accessibilityActions { GameFavoriteButtons(game:, forAccessibility: true) }`.
  - In `HeroGameCard` and `CompactGameCard`, move `.gameContextMenu(for: game)` after `.accessibilityLabel(…)` so the actions sit on the combined element.
  - `LeagueRowView` uses the static label plus `.accessibilityAction(named: "Hide League") { preferencesStore.setHidden(true, leagueID: row.id) }`.
  - In `LeagueRowView`, place the label, `.accessibilityAddTraits(.isHeader)` and the "Hide League" action on the `NavigationLink`, with the action after the label and traits.
  - `StreamRowMenu` uses `content.contextMenu { StreamRowMenuButtons(…) }.accessibilityActions { StreamRowMenuButtons(…) }` with the existing titles unchanged.
  - `SourceRow` (today `SourceRow.swift:52`): replace the unconditional `.accessibilityAction(named: "Refresh Now", onRefresh)` with `.accessibilityActions { if source.isEnabled { Button("Refresh Now", action: onRefresh) } }`. It then matches the `SourcesView` context menu and swipe action, which offer Refresh Now only for an enabled source. "Turn On/Off" and "Delete" are unchanged.
  - Write `scripts/ax-audit.py` (bounds rules in Interfaces). Prove the rules with four throwaway JSON inputs in the scratchpad (not committed). With `A` = 402×874:
    - a vertical list whose last rows sit at `y = 900…1400` → `--bounds` exit 0;
    - a carousel row whose first card is inside and the next two extend to `x = 1100` → exit 0;
    - a `Today` button at `x = 380, width = 90` → exit 1 with `OFFSCREEN bar Today`;
    - a first-of-row card at `x = 16, width = 420` → exit 1 with `OFFSCREEN row-start`.

    Record the four exit codes in the commit body.

- [x] **Step 7: Run the hosted tests.** Run the focused command with `-only-testing:SpotterTests/FeedAccessibilityTests -only-testing:SpotterTests/StreamRowMenuItemsTests`. Expected: all pass, and the count includes the 3 new tests.

- [x] **Step 8: Run the agent-simulator label audit.** Build Debug into `$D` and write `scripts/agent-capture.sh` (Interfaces). Then, with `SPOTTER_APP="$D/Build/Products/Debug-iphonesimulator/Spotter.app"`, for each screen, run `scripts/agent-capture.sh docs/screenshots/phase-6-tranche-2/ax/<name>.png --describe docs/screenshots/phase-6-tranche-2/ax/<name>.json -- <args>` and `python3 -I scripts/ax-audit.py < <name>.json`. Screens:
  - `games`: `-SpotterDemoContent -SpotterInitialTab games`
  - `game-page`: `-SpotterDemoContent -SpotterOpenGame <PreviewData.liveGame.id>`
  - `search`: `-SpotterDemoContent -SpotterPhase5Demo search -SpotterInitialTab search`
  - `settings`: `-SpotterDemoContent -SpotterPhase5Demo settings -SpotterInitialTab settings`
  - `about`: `… about`
  - `sources`: `-SpotterDemoContent -SpotterInitialTab sources`
  - `multiview-two`: `-SpotterDemoContent -SpotterMultiviewDemo two`, `--wait 7` (after the fade; the simulator has VoiceOver off, so Stop All and Grid/Focus are expected to be absent here; that is the non-VoiceOver behavior)
  - `player`: `--wait 2` (the player chrome fades at 4 s and `PlayerControls` is then `accessibilityHidden`, so the default 5 s wait would capture and describe no controls), `-SpotterDemoContent -SpotterPlaybackDemo single`

  This step is the label audit (no `--bounds`; bounds are Task 4's red/green). Expected: exit 0 everywhere, and the `player` describe-all lists "Close player". The `ACTIONS` lines for `games` show a league header with "Hide League" and a card with "Favorite …". On `game-page`, a stream row shows "Wrong Game". If `idb` does not report `custom_actions`, record that and rely on the code review. An `UNLABELED` hit is a fix-class defect: give the element a label in this task and rerun.

  Read each tab's ID from the existing `InitialTabArgument` values and the live game ID from `PreviewData`. Mirror in place to the owner's iPhone.

- [x] **Step 9: Focus audit (record only).** Write down where VoiceOver focus goes in each of these flows, from the code:
  - closing the player (system restore from `fullScreenCover`)
  - the refusal alert (system)
  - Search prefill (tab switch with the search field activated by `.searchTabSelection`)
  - removing a tile via its accessibility action (system moves to the next element)
  - Multiview after Stop All (empty state)

  No code change. These become owner VoiceOver checks in Task 11.

- [x] **Step 10: Commit**

```bash
git add SpotterKit/Tests/PlaybackTests/MultiviewChromePolicyTests.swift Spotter/Features/Games/GameFavoriteItems.swift Spotter/Features/Games/GameFavoriteButtons.swift Spotter/Features/Streams/StreamRowMenuButtons.swift SpotterTests/FeedAccessibilityTests.swift scripts/ax-audit.py scripts/agent-capture.sh docs/screenshots/phase-6-tranche-2/ax
git commit -am "fix(a11y): VoiceOver keeps Multiview chrome; menu-only actions become accessibility actions"
```
Decision-log line: "Phase 6 T2 Task 3: `MultiviewChromePolicy.showsChrome` keeps the Multiview toolbar and tile chrome shown, and acting on the first activation (`revealOrPerform(performsWhileHidden:)`), while VoiceOver runs. The tab-bar inset samples and the chrome animations are keyed on `showsChrome`, never on raw `chrome.isVisible`. A tile's default accessibility action runs `onTap(); select()`, the same as a tap. Context-menu-only actions (card favorites, Hide League, stream pin/Wrong Game) are mirrored as accessibility actions through shared button views. `SourceRow` offers 'Refresh Now' to VoiceOver only for an enabled source, as the menu and swipe do. The league header label is pluralized. Focus flows rely on system restoration (recorded for the owner's VoiceOver pass)." Gotcha line: "`scripts/agent-capture.sh` (Phase 6 T2) is the only capture path: agent UDID hard-coded, clean install per launch; `scripts/ax-audit.py [--bounds] [--strict]` checks describe-all for unlabeled controls, and for zero-size or off-screen ones. Bar controls (tab/toolbar labels, or the top band) must sit fully on screen. Scroll content may overflow vertically, and past the first item of a row horizontally (carousels). `--strict` applies the bar rule to everything (player, Multiview). Player captures use `--wait 2` (the chrome fades at 4 s). Restore the agent simulator (dark, `content_size large`, portrait) after a session."

---

### Task 4: Dynamic Type and large text

**Files:**
- Create: `Spotter/App/BarControlTypeSize.swift`, `Spotter/Features/Games/FeedCardLayout.swift`, `SpotterTests/FeedCardLayoutTests.swift`
- Modify: `DayPicker.swift`, `MultiviewLayoutPicker.swift`, `MultiviewView.swift` (Stop All), `HeroGameCard.swift:45`, `LeagueRowView.swift:36`, `CompactGameCard.swift:27`, `TeamLogoView.swift` (scale cap), `SpotterTests/TeamLogoAppearanceTests.swift`
- Modify (conditional): `Spotter/Features/Streams/StreamKindPicker.swift`

**Interfaces:**
- Consumes: Task 3's `scripts/ax-audit.py --bounds` and `scripts/agent-capture.sh`.
- Produces:
  - `extension View { func barControlTypeSize() -> some View }` = `dynamicTypeSize(...DynamicTypeSize.xxxLarge)`
  - `enum FeedCardLayout { static let heroBaseWidth: CGFloat = 320; static let compactBaseWidth: CGFloat = 220; static func width(scaled: CGFloat, available: CGFloat) -> CGFloat; static func footerLineLimit(for size: DynamicTypeSize) -> Int }`
    - `width` = `max(0, min(scaled, available))`. **No margin is subtracted.** In `FeaturedRow` and `LeagueRowView`, `.containerRelativeFrame(.horizontal)` sits inside a horizontal `ScrollView` with `.contentMargins(.horizontal, 16, for: .scrollContent)`. That container's length is already reduced by the content margins (370 pt on a 402 pt iPhone 18 Pro, 842 pt in 874 pt landscape). Subtracting 2×16 again would cap cards at 338 pt. Step 5 confirms this on the device geometry.
    - `footerLineLimit` = 3 at accessibility sizes, else 1
  - `TeamLogoView.maximumScale: CGFloat = 1.35` and `static func side(size: CGFloat, scale: CGFloat) -> CGFloat` = `size * min(max(scale, 0), maximumScale)`. `body` uses `Self.side(size: size, scale: scale)` instead of `size * scale`. Today the `@ScaledMetric` scale has no cap. At AX5 (≈ 2.35×), the 52 pt hero logos reach ≈ 122 pt and the 72 pt `GameHeaderTeam` logos ≈ 170 pt (two of them ≈ 340 pt in a 370 pt header). That crushes the center `GameScoreOrTimeView` into a one-character column. Capped, they stay at 70 and 97 pt. At the default size (`scale == 1`) every logo keeps today's size.

- [x] **Step 1: Write the failing tests** in `FeedCardLayoutTests`:
  - `defaultSizeKeepsBaseWidths`: `width(scaled: 320, available: 402) == 320`, `width(scaled: 220, available: 402) == 220`.
  - `largeTextIsCappedToTheContainer` (`available` is the margin-inset container length): `width(scaled: 960, available: 370) == 370`, `width(scaled: 960, available: 842) == 842`, `width(scaled: 320, available: 370) == 320`, `width(scaled: 100, available: -4) == 0`.
  - `footerWrapsOnlyAtAccessibilitySizes`: `.large → 1`, `.xxxLarge → 1`, `.accessibility1 → 3`, `.accessibility5 → 3`.
  - In the existing `TeamLogoAppearanceTests`, add `logoScaleIsCapped`: `TeamLogoView.side(size: 52, scale: 1) == 52`, `side(size: 72, scale: 1.2) == 72 * 1.2`, `side(size: 72, scale: 2.35) == 72 * 1.35`, `side(size: 52, scale: 2.35) == 52 * 1.35`.

- [x] **Step 2: Capture the red state before any view change.** Run `scripts/agent-capture.sh` with `--content-size accessibility-extra-extra-extra-large --describe` for `games-ax5` (`-SpotterDemoContent -SpotterInitialTab games`) and `multiview-two-ax5` (`-SpotterDemoContent -SpotterMultiviewDemo two`, `--wait 2`, so before the fade). Then run `python3 -I scripts/ax-audit.py --bounds < games-ax5.json` and `python3 -I scripts/ax-audit.py --bounds --strict < multiview-two-ax5.json`. Expected: exit 1, with `OFFSCREEN` for the Today/Tomorrow segments or the Grid/Focus picker. That is the Review Focus 1 red. If either audit already exits 0, skip the cap for that control and record "no overflow at AX5".

- [x] **Step 3: Run the unit tests to verify they fail.** Run the focused command with `-only-testing:SpotterTests/FeedCardLayoutTests -only-testing:SpotterTests/TeamLogoAppearanceTests`. Expected: compile failure.

- [x] **Step 4: Implement.**
  - Apply `.barControlTypeSize()` to `DayPicker`, `MultiviewLayoutPicker` and the Stop All label.
  - `HeroGameCard`: replace `.frame(width: 320)` with `@ScaledMetric(relativeTo: .body) private var scaledWidth = FeedCardLayout.heroBaseWidth` plus `.containerRelativeFrame(.horizontal) { length, _ in FeedCardLayout.width(scaled: scaledWidth, available: length) }`.
  - `LeagueRowView`: the same for the compact card with `compactBaseWidth`.
  - `CompactGameCard`: the footer uses `.lineLimit(FeedCardLayout.footerLineLimit(for: typeSize))` with `@Environment(\.dynamicTypeSize)`.
  - `TeamLogoView`: frame side = `Self.side(size: size, scale: scale)`. This caps every logo: hero, compact, game header, stream and search rows.
  - At the default text size every width and logo side equals today's value, so the default layout must look unchanged.

- [x] **Step 5: Run the tests, then rerun Step 2's captures.** Expected: `FeedCardLayoutTests` 3 passed, `TeamLogoAppearanceTests` 4 passed, and both `ax-audit.py --bounds` runs exit 0 (green); add `--strict` for `multiview-two-ax5`. **Confirm the container length:** in `games-ax5.json` the Featured hero card's frame starts at `x ≈ 16` and ends at `maxX ≈ 386` (16 pt margin each side, width ≈ 370). If its `maxX` is ≈ 402 (the length was the full scroll width), the container is *not* margin-inset. In that case pass `available: length - 32` at both call sites (never inside `FeedCardLayout`), recapture, and record which applied in the Decision log.

- [x] **Step 6: Capture the large-text set** (AX3 and AX5, `--describe`, audited with `--bounds`):
  - `games`
  - `game-page` (`-SpotterOpenGame <liveGame id>`)
  - `search` (Phase 5 `search`)
  - `settings`
  - `multiview-two` (`--wait 2`, audited `--bounds --strict`)
  - `player` (`--wait 2`, audited `--bounds --strict`)

  Then rerun Task 1's gated renders into `rendered/after-task-4/`. Inspect every image. Expected: no clipped or lost text, no off-screen control. A hero or compact card may be taller; that is fine. In `game-page` AX3/AX5 and the `ghost-*-ax3` renders, the center score or start time wraps by words, never one character per line; the capped logos leave room for it.
  - **Conditional fix:** if the game page's Broadcast/Guide/Name segmented control shows truncated labels ("…") at AX3, wrap `StreamKindPicker` in `ViewThatFits(in: .horizontal) { <segmented picker>; <same picker with .pickerStyle(.menu)> }`, sharing one `@ViewBuilder` options function, then recapture.
  - Any other clipped or off-screen finding gets the same treatment (cap bar controls with `barControlTypeSize()`, let body text wrap, `ViewThatFits` for segmented controls) and a recapture. Record anything cosmetic.

- [x] **Step 7: Commit** (captures under `docs/screenshots/phase-6-tranche-2/large-text/`)

```bash
git add Spotter/App/BarControlTypeSize.swift Spotter/Features/Games/FeedCardLayout.swift SpotterTests/FeedCardLayoutTests.swift docs/screenshots/phase-6-tranche-2
git commit -am "fix(a11y): bar controls cap at xxxLarge; feed cards scale with text and wrap at accessibility sizes"
```
Decision-log line: "Phase 6 T2 Task 4: top-bar controls (Day picker, Grid/Focus, Stop All) cap at `.xxxLarge` (`barControlTypeSize()`), as system bars do. Feed cards scale their base widths (320/220) with `@ScaledMetric` and cap to the `containerRelativeFrame` length. <That length is already inset by the scroll view's 16 pt content margins (370 pt on iPhone 18 Pro) | was not inset, so the call sites pass `length − 32`>. The default layout is unchanged. `TeamLogoView` caps its Dynamic Type scale at 1.35× (`side(size:scale:)`), so AX5 logos cannot crush the center score/time. The compact footer wraps to 3 lines at accessibility sizes. <StreamKindPicker ViewThatFits: applied | not needed>."

---

### Task 5: Visual correctness (team colors, nil-logo badge, forced appearance, Multiview chrome, player)

Defects:
- `TeamColor` only lightens dark colors. A white or yellow ESPN `color` leaves white card text unreadable.
- Its lighten rule uses *non-linear* luma against 0.22 and mixes up to 60 % white into anything below that. This washes out colors that are already fine (Lakers purple `552583`, luma 0.21) and turns black into a 0.6 gray (WCAG 0.32). Simply adding a WCAG darkening clamp after it would lighten and then darken the same color, which desaturates it.
- The side stops are drawn at 0.85 opacity and the middle at 0.9, so on a light page the "always-dark" gradient is no longer dark under the scoped `.dark` environment.

**Files:**
- Modify: `Spotter/Features/Games/TeamColor.swift`
- Create: `SpotterTests/TeamColorContrastTests.swift`, `Spotter/Features/Games/TeamFallbackBadge.swift`
- Modify: `TeamLogoView.swift:24-34`, `SearchTeamRow.swift:40-48`, `SpotterKit/Sources/Playback/MultiviewChromePolicy.swift`, `MultiviewView.swift:99`, `SpotterKit/Tests/PlaybackTests/MultiviewChromePolicyTests.swift`

**Interfaces:**
- Consumes: Task 1's harness, Task 4's `agent-capture.sh`.
- Produces:
  - `TeamColor.minimumLuminance = 0.03` and `TeamColor.maximumLuminance = 0.10`. Both are **WCAG relative luminance**. The old non-linear-luma `minimumLuminance = 0.22` and its 60 % mix rule are deleted.
  - `static func components(hex: String?) -> (red: Double, green: Double, blue: Double)`: one WCAG window `[minimumLuminance, maximumLuminance]`. Exact math:
    1. **Parse.** `hex` must have 6 characters and parse as `UInt32(radix: 16)`, else the fallback `(0.35, 0.35, 0.35)`. Channels are `byte / 255`.
    2. **Lift near-black.** If `L = relativeLuminance(c) < minimumLuminance`, mix toward white, `c' = c + (1 − c)·m`, with the **smallest** `m ∈ [0, 1]` such that `L(c') ≥ minimumLuminance`. Use bisection (≥ 24 iterations) and keep the side that is ≥ the minimum. `L` rises monotonically with `m`, so the result lands at ≈ `minimumLuminance`, far below the maximum.
    3. **Darken bright colors.** Else, if `L > maximumLuminance`, scale toward black, `c' = c·k`, with the **largest** `k ∈ [0, 1]` such that `L(c') ≤ maximumLuminance`. Use bisection (≥ 24 iterations) and keep the side that is ≤ the maximum. Scaling keeps the hue.
    4. **In range.** Else, return the color unchanged, bit for bit.

    Steps 2 and 3 are mutually exclusive (`minimumLuminance < maximumLuminance`), so no color is ever lightened and then darkened. Colors already in the window (navy `1D428A` 0.060, purple `552583` 0.049, pure blue 0.072) keep their saturation. Plan-time check with this math: black → 0.19 gray (WCAG 0.03); white, `CCCCCC` and the fallback → 0.349 gray (the 0.35 fallback is WCAG 0.1004, so it darkens by < 1 %). With 80 % white text, red `FF0000` → (0.715, 0, 0) is the binding case at 4.74:1; magenta gives 4.80:1 and everything else ≥ 5.07:1.
  - `static func relativeLuminance(red: Double, green: Double, blue: Double) -> Double` (WCAG 2.x, linearize `c ≤ 0.04045 ? c/12.92 : ((c+0.055)/1.055)^2.4`)
  - `static func contrastRatio(_ a: Double, _ b: Double) -> Double` (`(max+0.05)/(min+0.05)`)
  - `static func stopComponents(awayHex: String?, homeHex: String?) -> [(red: Double, green: Double, blue: Double)]` = `[components(awayHex), (0, 0, 0), components(homeHex)]`. These are the three gradient stops, **all opaque**: the middle stop becomes opaque black. Today it is `Color.black.opacity(0.9)`, which lets 10 % of a light page through, so the "always-dark" center brightens over a light page, just as the 0.85 side stops do.
  - `color(hex:)` wraps `components`. `gradient(for:)` maps `stopComponents(awayHex: game.away.colorHex, homeHex: game.home.colorHex)` through `Color(red:green:blue:)` with no `.opacity`.
  - `struct TeamFallbackBadge: View { let abbreviation: String }`: today's `TeamLogoView` fallback body (`.primary` on `.fill.tertiary` circle, prefix 3, min scale 0.5)
  - `MultiviewChromePolicy.forcesDarkChrome(hasTiles: Bool) -> Bool` (= `hasTiles`)

- [x] **Step 1: Write the failing tests**

```swift
private static let hexes: [String?] = ["FFFFFF", "FFFF00", "FFD700", "FF0000", "00FF00", "00FFFF", "CCCCCC", "000000", "1D428A", "552583", nil, "zzzzzz", "12345"]
@Test func whiteTextStaysReadableOnEveryTeamColor() {
    for hex in Self.hexes {
        let c = TeamColor.components(hex: hex)
        let bg = TeamColor.relativeLuminance(red: c.red, green: c.green, blue: c.blue)
        #expect(bg <= TeamColor.maximumLuminance + 1e-9, "\(hex ?? "nil")")
        // `.white.opacity(0.8)` (lowest text opacity on the cards) composited in sRGB over the stop.
        let t = (0.8 + 0.2 * c.red, 0.8 + 0.2 * c.green, 0.8 + 0.2 * c.blue)
        #expect(TeamColor.contrastRatio(TeamColor.relativeLuminance(red: t.0, green: t.1, blue: t.2), bg) >= 4.5, "\(hex ?? "nil")")
    }
}
@Test func clampLeavesAlreadyDarkColorsAlone() {
    let navy = TeamColor.components(hex: "1D428A")
    #expect(navy.red == 0x1D / 255.0 && navy.green == 0x42 / 255.0 && navy.blue == 0x8A / 255.0)
    // Lakers purple is inside the WCAG window: no wash-out toward white (the old luma rule mixed it).
    let purple = TeamColor.components(hex: "552583")
    #expect(purple.red == 0x55 / 255.0 && purple.green == 0x25 / 255.0 && purple.blue == 0x83 / 255.0)
    // The 0.35 gray fallback sits at WCAG 0.1004, so the clamp may darken it by < 1 %; it stays gray and close.
    let gray = TeamColor.components(hex: nil)
    #expect(gray.red == gray.green && gray.green == gray.blue && abs(gray.red - 0.35) < 0.01)
}
@Test func nearBlackLiftsOnlyToTheMinimum() {
    let black = TeamColor.components(hex: "000000")
    let l = TeamColor.relativeLuminance(red: black.red, green: black.green, blue: black.blue)
    #expect(black.red == black.green && black.green == black.blue)
    #expect(l >= TeamColor.minimumLuminance - 1e-9 && l <= TeamColor.minimumLuminance + 0.001)
}
@Test func everyGradientStopIsOpaqueAndReadable() {
    let stops = TeamColor.stopComponents(awayHex: "FFFFFF", homeHex: "000000")
    #expect(stops.count == 3)
    #expect(stops[1].red == 0 && stops[1].green == 0 && stops[1].blue == 0)
    for s in stops {
        let bg = TeamColor.relativeLuminance(red: s.red, green: s.green, blue: s.blue)
        let t = (0.8 + 0.2 * s.red, 0.8 + 0.2 * s.green, 0.8 + 0.2 * s.blue)
        #expect(TeamColor.contrastRatio(TeamColor.relativeLuminance(red: t.0, green: t.1, blue: t.2), bg) >= 4.5)
    }
}
@Test func luminanceMatchesWCAGReferencePoints() {
    #expect(TeamColor.relativeLuminance(red: 1, green: 1, blue: 1) == 1)
    #expect(TeamColor.relativeLuminance(red: 0, green: 0, blue: 0) == 0)
    #expect(abs(TeamColor.contrastRatio(1, 0) - 21) < 0.0001)
}
```
Plus `MultiviewChromePolicyTests.darkChromeOnlyWithTiles`: `forcesDarkChrome(hasTiles: true) == true`, `(false) == false`.

`minimumLuminance` stays at 0.03. Rule if a listed color fails both bounds by a hair: lower `maximumLuminance` in 0.01 steps (never below 0.04, so the window stays non-empty and the two steps stay exclusive) until every color passes, and record the final value in the Decision log. Never weaken the assertions.

- [x] **Step 2: Run them to verify they fail.** Run the focused command with `-only-testing:SpotterTests/TeamColorContrastTests`, and `swift test --package-path SpotterKit --filter MultiviewChromePolicyTests`. Expected: compile failures.

- [x] **Step 3: Implement** the `TeamColor` members, `TeamFallbackBadge`, and `forcesDarkChrome`.
  - `TeamLogoView` uses `TeamFallbackBadge(abbreviation: competitor.abbreviation)`.
  - `SearchTeamRow`'s fallback uses `TeamFallbackBadge(abbreviation: result.team.abbreviation)` at `@ScaledMetric(relativeTo: .body) private var badgeSide: CGFloat = 32` (it was a fixed 32×32).
  - `MultiviewView`: `.toolbarColorScheme(MultiviewChromePolicy.forcesDarkChrome(hasTiles: !session.tiles.isEmpty) ? .dark : nil, for: .navigationBar, .tabBar)`.

- [x] **Step 4: Run the tests to verify they pass.** Run the same commands plus `-only-testing:SpotterTests/TeamLogoAppearanceTests`. Expected: all pass.

- [x] **Step 5: Run the appearance-override audit.** Run `grep -rn 'preferredColorScheme\|environment(\\.colorScheme' Spotter --include=*.swift` and classify every hit. Expected production overrides, exactly these four:
  - `SpotterApp.swift` (the one global `.preferredColorScheme`)
  - `PlayerView.swift` (video-local `.dark`, retained)
  - `HeroGameCard.swift` and `GameHeaderView.swift` (scoped `.dark` for their always-dark gradients)

  Every other hit must sit inside a `#Preview`. Paste the classified list into the commit body. A fifth production hit is a finding: stop and report it.

- [x] **Step 6: Capture the appearance pairs** with `agent-capture.sh` (under `docs/screenshots/phase-6-tranche-2/appearance/`):
  - `dark-over-light-settings.png`: `--appearance light`, `-SpotterDemoContent -SpotterPhase5Demo appearance-dark -SpotterInitialTab settings`. Dark Settings with "Dark" selected. **This is the gap Phase 5 left.**
  - `dark-over-light-games.png`: the same, with `-SpotterInitialTab games`.
  - `light-over-dark-games.png`: `--appearance dark`, `-SpotterDemoContent -SpotterPhase5Demo appearance-light -SpotterInitialTab games`.
  - `system-light-games.png`: `--appearance light`, `-SpotterDemoContent -SpotterInitialTab games`; `system-dark-games.png`: `--appearance dark`, the same flags (inheritance).
  - `player-dark-over-forced-light.png`: `--appearance dark --wait 2`, `-SpotterDemoContent -SpotterPhase5Demo appearance-light -SpotterPlaybackDemo single`. `--wait 2` is required: the player chrome fades at 4 s and `PlayerControls` then becomes `accessibilityHidden`, so "Close player" would not be found. **Immediately** (well within the 4 s fade, counted from launch) run `idb ui tap --udid 0F9489BB-B851-4084-BD4B-AD441DFB84C5 --match-key AXLabel "Close player"`. If the tap reports no match because the chrome has faded, first `idb ui tap --udid 0F9489BB-B851-4084-BD4B-AD441DFB84C5 201 437`. A center tap hits `PlayerView`'s toggle layer (`chrome.toggle()`), which reveals the faded chrome; tap only once, since a second tap hides it again. Then retry the AX tap. Re-describe to confirm the player is gone, then `xcrun simctl io 0F9489BB-B851-4084-BD4B-AD441DFB84C5 screenshot …/after-player-close-forced-light.png`. The root is Light.
  - `multiview-active-forced-light.png`: `--appearance dark --wait 2`, `-SpotterDemoContent -SpotterPhase5Demo appearance-light -SpotterMultiviewDemo two`. Dark nav/tab chrome over the video.
  - `multiview-empty-forced-light.png`: `--appearance dark`, `-SpotterDemoContent -SpotterPhase5Demo appearance-light -SpotterInitialTab multiview`. Light empty state.

  Inspect each image and write down what it shows. If a scenario's flags do not combine (the app ignores one), record it and use the nearest combination; do not add launch flags.

- [x] **Step 7: Re-render** Task 1's cases into `rendered/after-task-5/`. Expected:
  - the nil-logo badges are legible in `nil-logo-cards-light`/`-dark` and `game-header-nil-logo-*`
  - the `search-team-fallback-*` badge matches the TeamLogoView badge
  - the gradient cards look the same over light and dark pages

  Restore the agent simulator (dark, large, portrait). Mirror in place to the owner's iPhone.

- [x] **Step 8: Commit**

```bash
git add Spotter/Features/Games/TeamFallbackBadge.swift SpotterTests/TeamColorContrastTests.swift docs/screenshots/phase-6-tranche-2
git commit -am "fix(visual): team gradients keep white text readable; one nil-logo badge; Multiview dark chrome via policy"
```
Decision-log line: "Phase 6 T2 Task 5: `TeamColor` keeps each team color inside one WCAG relative-luminance window [0.03, <0.10>]. This replaces the old non-linear-luma lighten rule, which washed out in-range colors. Near-black is mixed toward white by the smallest amount that reaches 0.03. Bright colors are scaled toward black (hue kept) by the largest factor that reaches ≤ the maximum. In-range colors are untouched (navy, purple), and the two steps are mutually exclusive. White text gets ≥ 7:1, and 80 % white ≥ 4.5:1, on every stop; saturated red is the binding case at 4.74:1. All three gradient stops are opaque (the middle is opaque black, no longer 0.9), so the 'always-dark' gradient no longer brightens over a light page. One `TeamFallbackBadge` serves cards and Search (scaled there). `MultiviewChromePolicy.forcesDarkChrome(hasTiles:)` drives the active-video chrome; the empty state inherits. Production appearance overrides are exactly the root preference, the player's `.dark`, and the two scoped gradient `.dark`s. Dark-over-light proven by `appearance/dark-over-light-*.png`."

---

### Task 6: iPhone landscape and adaptation

**Files:**
- Create: `scripts/agent-rotate.sh`
- Modify: only what a fix-class finding requires (with a regression test where a pure seam exists)
- Modify: `AGENTS.md` (Gotchas: rotation)

**Interfaces:**
- Consumes: `agent-capture.sh`, `ax-audit.py --bounds`, `MultiviewViewport.visibleLimit(isPhone:size:)` (already pinned by `MultiviewViewportTests`).
- Produces: `scripts/agent-rotate.sh left|right|portrait`. It sends **at most one** 90° menu rotation per invocation and never loops; a second Rotate Left from landscape-left would reach portrait-upside-down, which iPhone apps do not support, and desynchronize the window from the app. The UDID `0F9489BB-B851-4084-BD4B-AD441DFB84C5` is hard-coded. Shape check: `xcrun simctl io <UDID> screenshot <tmp>.png` + `sips -g pixelWidth -g pixelHeight`. The last rotation is kept in `${TMPDIR:-/tmp}/spotter-agent-rotation` (`left` or `right`). Sequence:
  1. **Aspect first.** `left`/`right`: if the screenshot is already wider than tall, exit 0 without any menu action. `portrait`: if already taller than wide, delete the state file and exit 0.
  2. **Pick the one action.** `left` → `Device ▸ Rotate Left`; `right` → `Device ▸ Rotate Right`; `portrait` → the exact **inverse** of the recorded rotation (state `left` → `Rotate Right`, state `right` → `Rotate Left`). In landscape with no state file, `portrait` exits 3 and sends nothing; it never guesses.
  3. **Window check immediately before the click.** `osascript`: activate Simulator, `AXRaise` the first window whose name contains "Spotter Agent", then read the **front** window's name. If it does not contain "Spotter Agent", exit 2 and send nothing. This check runs before every menu click, in the same `osascript` call as the click, so the owner's simulator window can never receive it.
  4. **Click once, settle, verify.** After the click, `sleep 1` (the rotation animation takes ≈ 0.4 s), then take a screenshot. `left`/`right` require width > height and write the state file. `portrait` requires height > width and deletes it. On a mismatch, exit 4 **without a second click**, and report the observed size.

- [ ] **Step 1: Write `agent-rotate.sh` and prove it.** _(script written; BLOCKED, no Simulator.app, so it exits 2 and cannot be proven; owner check)_ Start in portrait. Run each of these and check the exit code and the screenshot shape (`sips -g pixelWidth -g pixelHeight`):
  - `scripts/agent-rotate.sh left`: exit 0, width > height.
  - `left` again: exit 0, no menu action (aspect-first no-op), still landscape.
  - `portrait`: exit 0 via one Rotate Right, height > width.
  - `portrait` again: exit 0, no-op.
  - `right` then `portrait`: exit 0, portrait via one Rotate Left.

  Any exit 2/3/4 is a failure to investigate; never retry by sending extra rotations. If macOS denies UI scripting (no Accessibility permission) or the window check fails, stop and record BLOCKED: landscape then becomes an owner check, and the agent renders `EvidenceRenderer.Options(size: CGSize(width: 874, height: 402), verticalSizeClass: .compact)` versions of the Task 1 Games/Diagnostics cases as a stand-in, labeled "rendered, not device-rotated".

- [ ] _(not done: device rotation impossible; stand-in renders only, owner check)_ **Step 2: Capture landscape** (rotate left first; `--describe`; audit with `--bounds`; files under `docs/screenshots/phase-6-tranche-2/landscape/`):
  - `games`, `game-page`, `search`, `settings`, `about`
  - `multiview-four` (`-SpotterDemoContent -SpotterMultiviewDemo four`, `--wait 2`)
  - `multiview-four-faded` (same flags, `--wait 7`)
  - `player` (`-SpotterDemoContent -SpotterPlaybackDemo single`, `--wait 2`, before the 4 s chrome fade)
  - `games-ax3` (landscape at AX3)

  Checks:
  - `ax-audit.py --bounds` exits 0 for every screen (`--bounds --strict` for `multiview-four` and `player`; `multiview-four-faded` is audited without `--strict`, since its faded chrome is intentionally absent from the tree).
  - Every describe-all except `player` and `multiview-four-faded` (tab bar faded by design) lists the five tab items "Games", "Multiview", "Sources", "Settings" and the search tab.
  - `multiview-four` lists four tile elements; the toolbar pills show no second glass pill behind them (visual, the Phase 4 `sharedBackgroundVisibility(.hidden)` gotcha).
  - `multiview-four-faded` shows the tab bar and toolbar faded.

- [ ] _(n/a: never rotated)_ **Step 3: Rotate back** (`scripts/agent-rotate.sh portrait`: one inverse rotation, verified taller than wide) **and capture `multiview-four-portrait`.** Expected: two tiles visible plus the other-streams menu (retention, as the 2026-11-20 decision says).

- [x] **Step 4: Triage.** A failed check or a visibly clipped or overlapped control is fix-class: fix it in this task and add a test where a pure seam exists (for example a `MultiviewViewport` or `FeedCardLayout` case). Then recapture. Anything else is recorded. Restore the agent simulator (portrait, dark, large).

- [x] **Step 5: Commit**

```bash
git add scripts/agent-rotate.sh docs/screenshots/phase-6-tranche-2/landscape AGENTS.md
git commit -m "test(adaptation): iPhone landscape captures and bounds audit across tabs, Multiview and player"
```
(Use `fix(adaptation): …` if Step 4 changed code.) Gotcha line: "`scripts/agent-rotate.sh` rotates only the agent simulator. Before every menu click it checks that the front window is 'Spotter Agent' (exit 2 otherwise). It checks the aspect ratio first (no-op when already in the requested shape) and sends one 90° rotation per call. `portrait` sends the inverse of the recorded rotation (state in `$TMPDIR/spotter-agent-rotation`; exit 3 if unknown). It settles 1 s and verifies by screenshot (exit 4, no retry), and never loops into upside-down. It needs macOS UI-scripting permission for the terminal."

---

### Task 7: About — long-license scrolling and large text

**Files:**
- Modify (conditional): `Spotter/Features/About/LicenseTextView.swift`; Create (conditional): `Spotter/Features/About/LicenseParagraphs.swift`, `SpotterTests/LicenseParagraphsTests.swift`

**Interfaces:**
- Consumes: `LicenseBundle.text(for:)`, `LicenseResource` (all nine), the Phase 5 `about` and `license` demo scenarios, `agent-capture.sh`.
- Produces (conditional): `enum LicenseParagraphs { static func split(_ text: String) -> [String] }`, which splits after each `"\n\n"` run so that `split(text).joined() == text` byte for byte.

- [x] **Step 1: Capture.** Under `docs/screenshots/phase-6-tranche-2/about/`:
  - `about-ax5.png` (`-SpotterPhase5Demo about`, AX5, `--describe`; audit `--bounds`)
  - `license-top-ax5.png` (`license`, AX5)
  - then 12× `idb ui swipe --udid 0F94… 200 700 200 150` → `license-mid-ax5.png`
  - then 60 more → `license-deep-ax5.png`
  - the same three at the default text size (`license-*-default.png`)

  Checks: each `license-*` image shows license text (no blank band or empty screen). The describe-all frames show the text element moved between top/mid/deep (scrolling works). `about-ax5` rows wrap and none is off-screen. About links show the Link trait in describe-all (taps stay an owner check).

- [x] **Step 2: Decide.** If every image shows text, record "long-license scrolling OK at default and AX5" and skip to Step 6. If any region renders blank (a very tall single `Text` layer), continue with Steps 3–5.

- [ ] _(conditional, not needed: every license image rendered)_ **Step 3 (conditional): Write the failing test** `LicenseParagraphsTests.splitRoundTripsEveryBundledLicense`. For each `LicenseResource`: `LicenseParagraphs.split(text).joined() == text`, `split(text).count > 1`, and no element is empty. Run it with `-only-testing:SpotterTests/LicenseParagraphsTests`: compile failure.

- [ ] _(conditional, not needed)_ **Step 4 (conditional): Implement** `split` and render the loaded case as `LazyVStack(alignment: .leading, spacing: 0) { ForEach(Array(paragraphs.enumerated()), id: \.offset) { Text(verbatim: $0.element) } }`, keeping `.textSelection(.enabled)`, `.font(.footnote.monospaced())` and the padding. Selection now works per paragraph; record that.

- [ ] _(conditional, not needed)_ **Step 5 (conditional): Run the test, then recapture Step 1.** Expected: pass; no blank regions.

- [x] **Step 6: Commit**

```bash
git add docs/screenshots/phase-6-tranche-2/about
git commit -m "test(about): long-license scrolling and About at AX5"
```
(Use `fix(about): render long licenses as lazy paragraphs` and add the new files if the conditional steps ran.) Decision-log line with the outcome.

---

### Task 8: 100k-channel performance confidence (bounded rows)

Existing proof, which this task cites and does not rewrite:
- package `SearchScaleTests.hundredThousandChannelsStayCapped`, `hundredThousandGamesAndTeamsStayCapped`
- `MatchScaleTests.hundredThousandChannelsTwoHundredFiftyGames`
- `M3UParserTests` (100k channels parsed)
- hosted `SearchStoreTests.scoreUpdateWithUnchangedQueryAndContentRevisionUpdatesGamesWithoutRescanningChannels` (100k)
- `Phase5DemoTests.largeContentIsBuiltOffMainAndResultsStayCapped`
- `PlaybackChannelLookupTests.filtersHundredThousandChannelsToExactlyTheRequestedIDs`

New here: a typing sequence, and the guarantee that the view's presentation guard never grows a section.

**Files:**
- Test: `SpotterTests/SearchStoreTests.swift` (reuse `Rig`, `content`, `sourceA`)
- Create: `SpotterTests/SearchResultsListTests.swift`

**Interfaces:**
- Consumes: `Rig.start/settle`, `sleepGate`, `channelGate`, `loads`, `channelScans`, `SearchEngine.teamLimit/gameLimit/channelLimit`, `SearchResultsList.restricting(_:to:)`.
- Produces: no API change.

- [x] **Step 1: Write the tests**
  - `typingOverHundredThousandChannelsPublishesAtMostTheCaps`: content = 100 000 channels named `"Arena Sports \(i)"`. Settle each of `["a", "ar", "are", "aren", "arena", "arena sports 7"]` in turn (same revisions). After each: `channels.count <= 50`, `teams.count <= 20`, `games.count <= 30`, and `SearchResultsList.restricting(results, to: [sourceA]).channels.count == results.channels.count`. For the first five, `hasMoreChannels == true`. At the end, `loads == 1` (snapshot reused) and `channelScans == 6`. To prove no intermediate state ever exceeds the caps, also observe `results` with `withObservationTracking` after every publish and assert the caps inside the recorder.
  - `rapidTypingOverHundredThousandChannelsScansOnce`: same content, `sleepGate` closed. Start the six queries back to back, wait until the last has entered the gate (`untilEntered(6)`), then open the gate and await the last task. Expected: `channelScans == 1`, results are those of `"arena sports 7"` (the first is "Arena Sports 7"), `isSearching == false`.
  - `SearchResultsListTests.restrictingNeverGrowsAndKeepsFlags`: 50 channels split across sourceA/sourceB with all `hasMore` flags true. `restricting(to: [A, B])` returns the identical value. `restricting(to: [A])` returns ≤ 50 channels, all from A, with the `hasMore` flags unchanged.

- [x] **Step 2: Run them.** Run the focused command with `-only-testing:SpotterTests/SearchStoreTests -only-testing:SpotterTests/SearchResultsListTests`. Expected: PASS (characterization). A failure is a correctness bug against the Phase 5 Task 6 decision: fix `SearchStore` without changing any API, and say so in the commit.

- [x] **Step 3: Capture the bounded list.** Run `agent-capture.sh docs/screenshots/phase-6-tranche-2/perf/search-large.png --wait 10 -- -SpotterDemoContent -SpotterPhase5Demo search-large -SpotterInitialTab search`. Then swipe the list up until `idb ui describe-all` contains the footer "Showing the first 50 channels. Refine your search." and save `search-large-footer.png` + `.json`. Expected: the footer is present and the last channel row above it is the 50th result.

- [x] **Step 4: Write the scale reasoning** in the commit body (and carry it into the Task 11 record):
  - every search section is capped in the core (20/30/50) and the view only filters
  - the snapshot is built once per content revision off-main (`@concurrent`) and polled for cancellation every 256 channels
  - debounce cancels superseded work
  - per-game stream lists are bounded by relevance, not by a cap (`MatchScaleTests` at 100k + 250 games); the eager game-page `VStack` is accepted for realistic per-game counts
  - no timing or frame-rate claim; the owner's 50k-channel / 175k-programme field report stands in for Instruments, which runs only if the owner orders it

- [x] **Step 5: Commit**

```bash
git add SpotterTests/SearchResultsListTests.swift docs/screenshots/phase-6-tranche-2/perf
git commit -am "test(search): 100k typing sequence stays within caps and scans once; presentation guard never grows"
```

---

### Task 9: `app-store-review` eligibility audit (audit only)

**Files:**
- Create: `docs/superpowers/verification/2026-11-22-phase-6-tranche-2-store-audit.md`

**Interfaces:**
- Consumes: the `app-store-review` skill; `scripts/release-check.sh <fresh dir>` (Release build and checks); `Spotter/Info.plist`; `Spotter/PrivacyInfo.xcprivacy`; the built Release `Spotter.app`.
- Produces: the findings document.

- [x] **Step 1: Load the skill** (`app-store-review`) and use its checklist in **audit-only** mode: no App Store Connect, no metadata, no submission, no product change to please review (spec anti-goal).

- [x] **Step 2: Collect the evidence.**
  - `scripts/release-check.sh "$(mktemp -d)"` gives 9 PASS lines.
  - `plutil -p` of the built app's `Info.plist` covers ATS `NSAppTransportSecurity`, `ITSAppUsesNonExemptEncryption` (present or absent), usage-description keys and background modes.
  - `codesign -d --entitlements :- <app>` (simulator builds may show ad-hoc or no entitlements; record what is shown).
  - The privacy manifest content.
  - `grep` for required-reason APIs (Tranche 1 Task 1 command).

- [x] **Step 3: Write the document.** One table: Finding | Guideline | Evidence (file:line or command output) | Class (`upload blocker` / `review risk` / `note`) | Disposition (`fixed in <commit>` only for fix-boundary items, otherwise `recorded`). At minimum it assesses:
  - 5.2.3 and 4.2 (IPTV player with no bundled content)
  - 5.2.1/5.2.2 (ESPN unofficial API, team logos, the ESPN notice in About)
  - the ATS exception for plain HTTP (justification text)
  - export compliance (CryptoKit AES-GCM for the local cache, HTTPS)
  - the privacy manifest and nutrition label (no tracking, no collected data)
  - GPL-3.0 + App Store exception and the license disclosures
  - DEBUG demo flags absent from Release (release-check)
  - the minimum OS and device families
  - the bundle identifier `com.emeraldpi.spotter` (Task 2) in the built Release `Info.plist`
  - Kids/age-rating considerations for sports streams
  - accessibility-label honesty (cites Tasks 3–7 and the owner-only VoiceOver/iPad items)

  End with "No submission work was done."

- [x] **Step 4: Commit**

```bash
git add docs/superpowers/verification/2026-11-22-phase-6-tranche-2-store-audit.md
git commit -m "docs(phase6): app-store-review eligibility audit (audit only)"
```
(If a finding is fix-class, for example a privacy or secret leak, fix it in its own `fix(…)` commit with a test before this commit, and cite it.)

---

### Task 10: Whole-branch review (Phases 1–6) and the rules script

**Files:**
- Create: `scripts/rules-check.sh`, `docs/superpowers/verification/2026-11-22-phase-6-tranche-2-branch-review.md`

**Interfaces:**
- Consumes: the whole tree at HEAD, `AGENTS.md` hard rules and conventions.
- Produces: `scripts/rules-check.sh`. It exits 0 only if every check prints `PASS`. Each check is a `grep -rn` over `Spotter SpotterKit/Sources --include=*.swift` excluding `Preview Content`:
  1. `uikit-in-kit`: no `import UIKit` under `SpotterKit/Sources`
  2. `no-gcd`: no `DispatchQueue|DispatchGroup|dispatch_`
  3. `no-anyview`: no `AnyView`
  4. `no-geometryreader`: no `GeometryReader`
  5. `no-logging`: no `print(|NSLog|os_log|Logger(|OSLog`
  6. `no-legacy-formatters`: no `DateFormatter()|NumberFormatter()`
  7. `modern-modifiers`: no `.foregroundColor(|.cornerRadius(`
  8. `no-nanosecond-sleep`: no `Task.sleep(nanoseconds|usleep|Thread.sleep`
  9. `filtering`: no `localizedCaseInsensitiveContains|lowercased().contains`
  10. `no-rivulet`: case-insensitive "rivulet" absent from code
  11. `engine-product`: no `AetherEngineSMB` in `Spotter.xcodeproj/project.pbxproj` or `SpotterKit/Package.swift`
  12. `hosts`: every `https?://host` literal is in {`site.api.espn.com`, `site.web.api.espn.com`, `github.com`, `example.com`, `old.example.com`} or ends in `.invalid`. Use exactly this extraction and filter (verified at plan time on this tree: the extracted host set is `example.com`, `github.com`, `site.web.api.espn.com`, and the filter prints nothing):

      ```bash
      bad=$(grep -rhoE --include='*.swift' --exclude-dir='Preview Content' \
              'https?://[A-Za-z0-9.-]+' Spotter SpotterKit/Sources \
            | sed -E 's#^https?://##; s#\.$##' | sort -u \
            | grep -vxE 'site\.api\.espn\.com|site\.web\.api\.espn\.com|github\.com|example\.com|old\.example\.com|([A-Za-z0-9-]+\.)*invalid' || true)
      [ -z "$bad" ] && echo "PASS hosts" || { echo "FAIL hosts: $bad"; fail=1; }
      ```

      Why this shape: the host class `[A-Za-z0-9.-]+` needs at least one host character right after `//`. So interpolated hosts (`"http://\(host)…"`, `"https://\(server)…"`) and format specifiers (`%@`) produce no match. They are never parsed as hosts, so they cannot false-fail. A port (`example.com:8080`) or path stops the match at the host. The `sed` strips the scheme and a sentence-ending `.` (`"http://example.com:8080."` in copy). `-x` matches whole hosts only, so `evil-github.com` fails. The GitHub disclosure URLs in `AboutCatalog` (AetherEngine, FFmpegBuild, LibDovi, dovi_tool, Anime4K, the skills repos) are all `github.com`; adding a non-GitHub disclosure host later must extend the allowlist in the same commit.
  13. `info-force-unwraps`: prints the count of `!` force unwraps on `URL(string:` and `try!` in production code (INFO only, never FAIL)

- [x] **Step 1: Write and run `scripts/rules-check.sh`.** Check 12 uses the snippet above verbatim. Expected: 12 `PASS` lines + 1 INFO, exit 0 (the greps were clean at plan time). Any FAIL is a finding for Step 3.

- [x] **Step 2: Dispatch the whole-branch reviewer** (`openai/gpt-6-luna#max`, per AGENTS) over `git diff 4b825dc642cb6eb9a060e54bf8d69288fbee4904 HEAD -- Spotter SpotterKit SpotterTests scripts` (the empty-tree base, so the whole tree is in scope), area by area: ESPNClient, IPTVKit, Matching, Playback, Storage, SpotterNetworking, SpotterSearch/Feed/About/Models, app Stores, App/Playback, Features. Its brief:
  - the 7 hard rules
  - secret handling (Keychain only, redaction, `PlaybackLogPrivacy`, no credential URL on disk)
  - data-loss paths (source deletion `pendingDeletions`, preferences save queue, cache sweep)
  - crash risks (force unwraps, `fatalError`, index math, `precondition`)
  - concurrency (`@concurrent` for heavy work, MainActor hops, cancellation on every early exit, engines stopped on every release path)
  - Swift Testing hygiene (no live network, no sleeps)
  - a quick read of the AGENTS Decision log against the code

  It returns findings with file:line, severity, and a fix-class yes/no with a reason.

- [x] **Step 3: Triage into the review document.** Columns: Finding | Area | file:line | Severity | Fix-class (fix boundary) | Disposition.
  - Each fix-class finding gets its own red test → fix → green → `fix(<area>): …` commit with a Decision-log line, before this task's commit.
  - A fix-class finding larger than one task is recorded as "owner decision needed" and not fixed.
  - Everything else is recorded.

- [x] **Step 4: Re-run** `swift test --package-path SpotterKit` and the full hosted suite (`SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh`) if any fix landed. Expected: exit 0.

- [x] **Step 5: Commit**

```bash
git add scripts/rules-check.sh docs/superpowers/verification/2026-11-22-phase-6-tranche-2-branch-review.md
git commit -m "docs(phase6): whole-branch review findings and rules-check script"
```

---

### Task 11: Evidence record, full runs and AGENTS status

**Files:**
- Create: `docs/superpowers/verification/2026-11-22-phase-6-tranche-2.md`
- Create: `docs/screenshots/phase-6-tranche-2/rendered/final/`
- Modify: `AGENTS.md` (Status row 6: "Tranche 1 … — landed, owner acceptance pending …; Tranche 2 `docs/superpowers/plans/2026-11-22-phase-6-tranche-2-ux-audit.md` — landed, owner acceptance pending (record `…/2026-11-22-phase-6-tranche-2.md`)"; Phase 6 stays In progress)

**Interfaces:**
- Consumes: everything above, `scripts/test.sh`, `scripts/release-check.sh`, `scripts/rules-check.sh`.
- Produces: the record the owner accepts.

- [x] **Step 1: Full runs.** `SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test.sh` gives exit 0. Record the package and hosted totals against the Tranche 1 baseline of **650 / 447** plus this tranche's new tests (package: +4 Task 2 (`KeychainServiceMigrationTests`), +3 Task 3, +1 Task 5; hosted: 3 render self-tests, 3 Task 3, 4 Task 4 (3 `FeedCardLayoutTests` + `TeamLogoAppearanceTests.logoScaleIsCapped`), 5 Task 5, 3 Task 8, plus any conditional or review-fix tests). The package run must list `KeychainServiceMigrationTests` (4) and the unchanged `SecretStoreTests`; record any `-34018` known issue as it appears. The hosted run uses the `com.emeraldpi.spotterTests` host. Then `scripts/release-check.sh "<dir>"` with a fresh `<dir>` (9 PASS), `plutil -extract CFBundleIdentifier raw "<dir>/Build/Products/Release-iphonesimulator/Spotter.app/Info.plist"` (prints `com.emeraldpi.spotter`), and `scripts/rules-check.sh` (12 PASS). Do not install the Release build anywhere.

- [x] **Step 2: Final renders.** Run `TEST_RUNNER_SPOTTER_EVIDENCE_DIR=…/rendered/final` with the gated harness (16 PNGs) and inspect them. Restore the agent simulator and confirm with `simctl ui … appearance` = dark and `content_size` = large.

- [x] **Step 3: Write the record** (Phase 5 / Tranche 1 pattern):
  - a command table (commands, derived data, exit codes, counts)
  - the Release and rules tables
  - a screenshot and render table listing only images actually inspected, with what each shows (appearance pairs, large-text set, landscape set, About, perf, final renders)
  - an accessibility matrix: one row per spec item 1 concern (labels, traits, actions, focus, Dynamic Type, ghost/diagnostics at accessibility sizes, no-GeometryReader), each with its test, capture or render
  - a visual matrix (spec item 2): nil-logo light/dark, dark-gradient logos, dark-over-light, Multiview chrome active vs empty, player `.dark` retained
  - adaptation (item 3): iPhone landscape agent-proven; iPad = owner
  - About (item 4): scrolling and large text agent-proven; link taps = owner
  - perf (item 5): Task 8 tests and the scale reasoning; Instruments not run (field report)
  - audits (item 6): links to the store-audit and branch-review documents with their counts by class
  - release identity (Task 2, owner-ordered): the bundle ID change (`io.github.emeraldpi.Spotter` → `com.emeraldpi.spotter`, tests `com.emeraldpi.spotterTests`) and the Keychain service change (`io.github.emeraldpi.Spotter.secrets` → `com.emeraldpi.spotter.secrets`), with the pbxproj grep, the Debug and Release `CFBundleIdentifier`, and `identity/games-new-bundle-id.png`. The migration behavior: once per store, before its first operation, copy-then-delete with add-if-absent; legacy absent or unreadable is a no-op; failures are retried next launch; nothing is thrown or logged. Cite the `KeychainServiceMigrationTests` names. The accepted fresh container: `sources.json`, preferences and caches are not migrated, and owners re-add sources. The access-group limit: on a device the new app normally cannot see the old app's items, so the migration is a no-op there, and any migrated `source.<uuid>` secrets have no matching source in the fresh container. The old app stays installed beside the new one on the owner's iPhone simulator.

  **Pending owner checks:**
  - release identity: install `com.emeraldpi.spotter` on a device or simulator that has the old app, confirm the new app starts with no sources and re-add them; remove the old `io.github.emeraldpi.Spotter` app when ready (owner's call, never an agent's)
  - iPad: Games, Search, Settings, About, Multiview, toolbar pill, tab bar
  - VoiceOver on a device: Multiview chrome stays and acts, card/league/stream actions, focus after player close, alert, tile removal and Stop All
  - About external-link taps
  - Tranche 1 carried items: real Xtream guide throughput, the refusal alert on a real source, copy review of "Couldn't load games", "Retry", "Stream unavailable", "OK"
  - copy review of the Task 3 accessibility strings
  - optional formal Instruments (owner's call)

  The tranche is **not Done** until the owner accepts.

- [x] **Step 4: Commit**

```bash
git add docs/superpowers/verification/2026-11-22-phase-6-tranche-2.md docs/screenshots/phase-6-tranche-2 AGENTS.md
git commit -m "docs(phase6): Tranche 2 verification record and status"
```
