# Phase 6 Tranche 2 — Adversarial Plan Review

**Plan:** `docs/superpowers/plans/2026-11-22-phase-6-tranche-2-ux-audit.md`
**Spec:** `docs/superpowers/specs/2026-11-22-phase-6-hardening-design.md` (§5 Tranche 2 items 1–6)
**Reviewer:** `opencode-go/gemini-4-argon`
**Date:** 2026-11-22
**Verdict:** **APPROVE WITH CHANGES**

The plan respects the verification matrix (agent proves iPhone dark/light, large text, landscape, and code/tests; owner covers iPad, device VoiceOver, and About external-link taps), locks `scripts/agent-capture.sh` to the dedicated agent simulator UDID `0F9489BB-B851-4084-BD4B-AD441DFB84C5`, preserves the Done rule and fix boundary, and moves behavioral changes into pure testable seams. However, several concrete technical flaws and ambiguities in the plan must be fixed before execution so tasks do not fail, miss coverage, or violate constraints.

---

## Findings (ranked by importance)

### 1. [HIGH] `MultiviewCanvas` and `MultiviewTileView` omit `.accessibilityHidden` when tile chrome is hidden, and `MultiviewTileView.onTapGesture` still bypasses VoiceOver activation
- **What is wrong:**
  1. In Task 2 Step 3, `MultiviewCanvas` passes `showsChrome: MultiviewChromePolicy.showsChrome(chromeVisible: chrome.isVisible, voiceOverEnabled: voiceOverEnabled)` to `MultiviewTileView`. Inside `MultiviewTileView.swift:40`, `showsChrome` only drives `.opacity(showsChrome ? 1 : 0)` on the `MultiviewTileChrome` VStack and the audible border—it never sets `.accessibilityHidden(!showsChrome)` (and `MultiviewTileView` sets `.accessibilityElement(children: .ignore)` on the outer container anyway). More importantly, `MultiviewCanvas` does not pass `voiceOverEnabled` to its own `.animation(reduceMotion ? nil : .smooth, value: chrome.isVisible)` or to `MultiviewView`'s `tabBarInset.sample(live: $0, chromeVisible: chrome.isVisible)` (lines 49 and 103 of `MultiviewView.swift`), which still sample `chrome.isVisible` directly rather than `showsChrome`. If VoiceOver is enabled after `chrome.isVisible` becomes `false`, `showsTabBar` keeps the tab bar visible while `tabBarInset` stops sampling because `chrome.isVisible` is false!
  2. Task 2's rationale states: *"A tile's VoiceOver default action does not reveal the chrome, so VoiceOver users lose both controls."* In `MultiviewTileView.swift:67`, `.accessibilityAction { select() }` only calls `select()`, whereas `.onTapGesture` (line 53) calls `onTap(); select()`. Even with `showsChrome` keeping chrome visible while VoiceOver is enabled, if VoiceOver is toggled off or if `.accessibilityAction` is invoked, `onTap()` is still omitted from `.accessibilityAction`.
- **Why it matters:** When `chrome.isVisible` fades to `false` after 4 s under VoiceOver, the tab bar remains visible (`MultiviewChromePolicy.showsTabBar`), and the tile chrome remains visible (`showsChrome == true`), so the bottom stripe must stay lifted above the tab bar. If `tabBarInset.sample` in `MultiviewView` checks `chrome.isVisible` instead of `showsChrome`, a rotation or layout pass while `chrome.isVisible == false` under VoiceOver will fail to update `tabBarInset`, causing the visible tile stripe to collide with the visible tab bar.
- **What to change:**
  - In `MultiviewView`, pass `chromeVisible: showsChrome` (not `chrome.isVisible`) into `tabBarInset.sample(live:chromeVisible:)` in both `.onGeometryChange` and `.onChange(of: showsChrome)`, and drive `.animation(reduceMotion ? nil : .smooth, value: showsChrome)` on `showsChrome` in both `MultiviewView` and `MultiviewCanvas`.
  - In `MultiviewTileView`, have `.accessibilityAction` call `onTap(); select()` for parity with `.onTapGesture`.

### 2. [HIGH] `TeamColor` darkening clamp breaks hue on out-of-gamut lightened colors and ignores `minimumLuminance` vs `maximumLuminance` contradiction
- **What is wrong:**
  Look at `Spotter/Features/Games/TeamColor.swift:7-22` today:
  - `TeamColor` currently has `private static let minimumLuminance = 0.22`. When a color has `luminance < 0.22` (e.g., `"000000"`, `"1D428A"`, `"552583"`), lines 15–21 **mix the color toward white** (`red + (1 - red) * mix`) to *raise* its luminance toward `0.22`!
  - For example, for `"1D428A"` (Warriors navy: `r=0.114, g=0.259, b=0.541`), the linear-coefficient sum `0.2126*r + 0.7152*g + 0.0722*b` is `0.248 >= 0.22`, so it is untouched. Wait: `"1D428A"`'s *true* WCAG relative luminance (with gamma linearization `((c+0.055)/1.055)^2.4`) is `0.2126*0.0123 + 0.7152*0.0545 + 0.0722*0.254 = 0.0599 <= 0.10`.
  - Now look at `"000000"` (black) or `"552583"` (Lakers purple: `r=0.333, g=0.145, b=0.514`):
    - For `"000000"`, today's lighten rule mixes with white by `mix = min(0.6, 0.22 * 2.5 + 0.1) = 0.6`, producing `(0.6, 0.6, 0.6)`, whose WCAG relative luminance is **0.318**!
    - Then Task 4's new clamp (`if WCAG luminance > 0.10, multiply channels by k`) scales `(0.6, 0.6, 0.6)` back down to `(0.349, 0.349, 0.349)` (WCAG luminance `0.10`).
    - For `"552583"` (Lakers purple), today's `0.2126*r + 0.7152*g + 0.0722*b` is `0.2117 < 0.22`, so it first mixes toward white (`mix = 0.121`, washing out the saturation), and if it exceeds `0.10` it gets scaled down toward black (desaturated dark purple).
    - Even worse, today's line 14 computes `let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue` on **non-linearized sRGB channels** against `minimumLuminance = 0.22`, whereas Task 4 adds `relativeLuminance` (properly linearized WCAG) and clamps to `maximumLuminance = 0.10`! In sRGB, `0.35` gray has non-linear luma `0.35` (above `0.22`) and linearized WCAG luminance `0.1004` (at `0.10`).
- **Why it matters:** Having `minimumLuminance = 0.22` (non-linear luma, mixing toward white) followed by `maximumLuminance = 0.10` (linearized WCAG luminance, multiplying toward black) is conceptually contradictory and washes out dark team colors (like black or dark purple) by mixing white into them and then multiplying by `k < 1`. And the comment in `TeamColor.swift:16` ("Mix toward white until the color is visible against black") exists only so dark team colors aren't pure black on the card gradient.
- **What to change:**
  - State the exact math for `TeamColor.components(hex:)` explicitly in Task 4 so the implementer doesn't guess how `minimumLuminance` and `maximumLuminance` interact. If the existing lighten step is kept for dark colors, document that step 1 uses the existing formula (so dark colors lift off pure black) and step 2 scales by `k ∈ [0, 1]` when `relativeLuminance > maximumLuminance`, **or** replace the two-formula confusion with a single well-defined WCAG relative-luminance window (e.g., lifting near-black colors without washing out hues that are already in range, then clamping to `≤ maximumLuminance`).
  - Also verify the contrast math in `TeamColorContrastTests`: on `HeroGameCard` and `GameHeaderView`, `TeamColor.gradient(for:)` is a `LinearGradient` from away color (leading) through `Color.black.opacity(0.9)` (center) to home color (trailing). Note that in `TeamColor.swift:26`, the middle stop is `Color.black.opacity(0.9)` (still 0.9 opacity!). On a light background (`#FFFFFF`), a 0.9-opacity black center stop lets 10% white bleed through (`rgb(0.1, 0.1, 0.1)`, luminance `0.01`, which is fine), **unless** Task 4 also makes the middle stop opaque or tests it. Make the middle stop `Color(white: 0.06)` or `Color.black` (opaque) too, or explicitly state why 0.9 opacity over light background is acceptable.

### 3. [HIGH] `EvidenceRenderer` off-screen `UIWindow` lifecycle and environment leakage across test runs
- **What is wrong:**
  1. Task 1 specifies: *"`render` attaches a `UIWindow` to the host app's first connected `UIWindowScene`... Hide the window and drop it before returning."* In UIKit on iOS 26, merely setting `window.isHidden = true` and dropping the local reference inside an async `@MainActor` function does **not** immediately detach `window.windowScene = nil` or tear down the `UIHostingController`'s `@State` / `.task` modifiers before the next render starts if autoreleasepool/runloop retains the window. Furthermore, calling `window.makeKeyAndVisible()` (if the implementer translates "makes the window visible" that way) steals the key window from the test host's scene and leaves a deallocated/hidden key window behind.
  2. Several `EvidenceRenderCase` views (`GamesView`, `HeroGameCard`, `CompactGameCard`, `GameHeaderView`) instantiate `TeamLogoView` (which uses `AsyncImage`) or `.liveScoreLease` or `.task`. Even though `nilLogoGame` and `GhostGuardPreviewData` have `logoURL: nil`, `GamesView` also reads `@Environment(PlaybackCoordinator.self)` via child views or modifiers if any route is pushed, and `EvidenceRenderCaseView` must inject **all** required `@Environment` stores (`ScheduleStore`, `PreferencesStore`, `SourcesStore`, `MatchStore`, `PlaybackCoordinator`, `\.channelLogoCache`) or SwiftUI will crash at render time when a subview reads an uninjected `@Environment(Store.self)`.
  3. Task 1 says *"Unit tests make no live network requests and never use wall-clock sleeps... may yield to the main actor but never sleeps"* and *"yields to the main actor twice, and draws with `UIGraphicsImageRenderer` + `drawHierarchy(in:afterScreenUpdates: true)`."* However, if `TEST_RUNNER_SPOTTER_EVIDENCE_DIR` is passed in the shell environment during `xcodebuild test`, verify that `EvidenceRenderer.outputDirectory` reads `ProcessInfo.processInfo.environment["SPOTTER_EVIDENCE_DIR"]` (since `xcodebuild` strips the `TEST_RUNNER_` prefix when forwarding to the test runner process) and does **not** remain set for subsequent commands.
- **Why it matters:**
  - If `window.isHidden = false` is used instead of `makeKeyAndVisible()`, together with `defer { window.rootViewController = nil; window.isHidden = true; window.windowScene = nil }`, the host scene stays clean across all 19 render tests. Without `defer` cleanup, a failing assertion in a test leaks a visible hosting window into subsequent hosted tests!
  - If `EvidenceRenderCaseView` forgets even one `@Environment` object on a `GamesView` case, the test crashes with a runtime missing-environment fatal error.
- **What to change:**
  - Specify in Task 1 that `EvidenceRenderer.render` must:
    1. Use `window.isHidden = false` (never `makeKeyAndVisible()`),
    2. Clean up in a `defer` block (`window.rootViewController = nil; window.isHidden = true; window.windowScene = nil`),
    3. Read `ProcessInfo.processInfo.environment["SPOTTER_EVIDENCE_DIR"]` (ignoring empty strings) while the CLI invocation passes `TEST_RUNNER_SPOTTER_EVIDENCE_DIR=...` inline per command (never `export`ed into the shell session).
  - Specify the complete modifier bundle `EvidenceRenderCaseView` applies to every case: `.environment(scheduleStore)`, `.environment(preferencesStore)`, `.environment(sourcesStore)`, `.environment(matchStore)`, `.environment(PlaybackCoordinator.preview())`, `.environment(\.channelLogoCache, ChannelLogoCache())`.

### 4. [MEDIUM-HIGH] Task 2's `ax-audit.py --bounds` check will produce false positives on scrollable lists (`ScrollView` / `List`)
- **What is wrong:**
  Task 2 defines `scripts/ax-audit.py`:
  *"Interactive = role/type Button, Link, Toggle, Slider, TextField, SearchField, or any element with custom actions. It prints `UNLABELED <type> <frame>` for an interactive element whose `AXLabel` is empty or missing, and with `--bounds` prints `OFFSCREEN <label> <frame>` when its frame is not inside the `Application` element's frame. Exit 1 if anything was printed."*
  Then Tasks 3, 5, and 6 run `python3 -I scripts/ax-audit.py --bounds` on `games`, `game-page`, `search`, `settings`, `about`, and `multiview-two` at AX3, AX5, and landscape!
- **Why it matters:**
  In `idb ui describe-all`, iOS accessibility returns elements in horizontal `ScrollView`s (`FilterChipRow`, `FeaturedRow`, `LeagueRowView` horizontal carousels) and vertical `ScrollView`s / `List`s (`GamesView`, `GameDetailView`, `SearchView`, `SettingsView`, `AboutView`) whose frames extend below the bottom of the screen (`y + height > app.height`), above the top, or to the right of the viewport (`x + width > app.width` in horizontal carousels)!
  Especially at AX3, AX5, or in iPhone landscape (height = 402 pt), cards and rows in `games`, `game-page`, `search`, `settings`, and `about` will naturally extend beyond the 402 pt vertical viewport or 402/874 pt horizontal carousel viewport. Under a naive "frame is not inside the `Application` element's frame" check, `ax-audit.py --bounds` will exit 1 on **every single scrollable screen**!
- **What to change:**
  Define the `--bounds` geometric check in `scripts/ax-audit.py` accurately so it catches actual layout overflows/clipping without flagging off-screen scroll content:
  - What Review Focus 1 and Task 3 actually need to catch is:
    1. **Zero or negative width/height** (`width <= 0` or `height <= 0`),
    2. **Horizontal overflow of non-horizontally-scrolling controls** (or toolbar/navigation-bar controls whose `x < app.x` or `x + width > app.x + app.width`),
    3. Or elements whose horizontal span does not intersect the application's horizontal bounds `[app.x, app.x + app.width]` (excluding items inside horizontal scroll carousels, or checking that at least the first item in a horizontal carousel is within `[app.x, app.x + app.width]`).
  - Explicitly distinguish navigation-bar / toolbar bounds checking (where *every* control must stay completely inside `[app.x, app.x + app.width]` and `[app.y, app.y + app.height]`) from scrollable content (where vertical scrolling beyond `app.y + app.height` and horizontal carousel items beyond the first card are normal).

### 5. [MEDIUM-HIGH] Task 3 `FeedCardLayout` + `.containerRelativeFrame(.horizontal)` inside a horizontal `ScrollView` changes card sizing even at default Dynamic Type if not scoped carefully, and `HeroGameCard` / `CompactGameCard` have internal single-line truncations at AX3/AX5
- **What is wrong:**
  1. In Task 3 Step 4:
     - `HeroGameCard`: *"replace `.frame(width: 320)` with `@ScaledMetric(relativeTo: .body) private var scaledWidth = FeedCardLayout.heroBaseWidth` plus `.containerRelativeFrame(.horizontal) { length, _ in FeedCardLayout.width(scaled: scaledWidth, available: length) }`."*
     - `LeagueRowView`: *"the same for the compact card with `compactBaseWidth`."*
     - Notice what `LeagueGamesView.swift:22` does! `LeagueGamesView` (the pushed full-league list when you tap a `LeagueRowView` header) also renders `CompactGameCard(game: game)` inside a vertical `List(row.games)` (where `LeagueRowView` applied `.frame(width: 220)` at the call site, not inside `CompactGameCard`). So keeping the width modifier on `LeagueRowView`'s call site (and on `HeroGameCard`) leaves `LeagueGamesView` full-width—that part is good—**except** `FeaturedRow` and `LeagueRowView` both have `.contentMargins(.horizontal, 16, for: .scrollContent)`.
     - Inside a `ScrollView(.horizontal)` with `.contentMargins(.horizontal, 16, for: .scrollContent)`, what is the `length` passed to `.containerRelativeFrame(.horizontal) { length, _ in ... }`? In SwiftUI on iOS 26, `containerRelativeFrame` inside a `ScrollView` with `.contentMargins` passes the **content container length** (`scrollViewWidth - 32`, i.e. `402 - 32 = 370` on iPhone 18 Pro!), **not** `402`!
     - If `length` is already `370` (because of the 2×16 pt `.contentMargins`), and `FeedCardLayout.width(scaled:available:)` subtracts `2 * horizontalMargin` (another 32 pt!) from `available`, then `available - 32` is `370 - 32 = 338`! Even worse, on a 375 pt or 320 pt container, `320` base width could be clipped or double-margined.
  2. Inside `HeroGameCard`, `CompactGameCard`, `GameHeaderView`, and `WatchButton`, check what happens at AX3/AX5:
     - `HeroGameCard.swift:31-37`: `HStack { HeroTeamColumn(away); Spacer(); GameScoreOrTimeView(...); Spacer(); HeroTeamColumn(home) }`. At AX5, two 52×scale logos (`52 * ~2.35 = 122 pt` each = 244 pt) plus the score or time in the middle inside a 338–370 pt card leaves < 90 pt for the score/time and team abbreviations! And `TeamLogoView` scales its `size` linearly with `@ScaledMetric(relativeTo: .body) private var scale = 1` without a cap (`size * scale`), so in `GameHeaderTeam` (`size: 72`), at AX5 each logo becomes ~170 pt wide (340 pt for two logos in a 370 pt header!), crushing `GameScoreOrTimeView` in `GameHeaderView.swift:18-23` into a 1-character column!
     - `WatchButton.swift:15`: `Text("\(match.channel.name) · \(match.sourceName)").font(.caption).lineLimit(1)` — hard-coded `.lineLimit(1)` truncates the channel/source subtitle at AX3/AX5.
- **Why it matters:**
  - Double-subtracting the 16 pt horizontal margin when `.contentMargins(.horizontal, 16, for: .scrollContent)` already insets the scroll container shrinks the maximum card width unnecessarily.
  - Uncapped `@ScaledMetric` on 52 pt and 72 pt team logos at AX3/AX5 will crush the middle score/time column in `HeroGameCard` and `GameHeaderView`, causing vertical single-character wrapping of start times (e.g. `"S\na\nt\n7\n:\n3\n0"`) in the Task 1/Task 3 `ghost-*-ax3` renders and `game-page` AX3/AX5 captures!
- **What to change:**
  - In Task 3, verify whether `containerRelativeFrame(.horizontal)` inside `ScrollView` with `.contentMargins(.horizontal, 16, for: .scrollContent)` already receives the margin-inset width (`370` on a `402` pt screen). If `length` is already inset by `.contentMargins`, `FeedCardLayout.width(scaled:available:)` should clamp to `available` (or `horizontalMargin` should be `0` when the scroll container already applies `.contentMargins`), while keeping the pure math test aligned with the actual container value.
  - Cap logo scaling in `TeamLogoView` (e.g. `min(side, size * 1.35)` or cap its `@ScaledMetric` / `.dynamicTypeSize`) or switch `GameHeaderView` / `HeroGameCard` layout at accessibility sizes so 72 pt and 52 pt logos do not blow up to 170 pt and crush the center score/time text at AX3/AX5.

### 6. [MEDIUM] Task 4 Step 6 launch-argument combinations and player dismissal via `idb`
- **What is wrong:**
  1. Look at Task 4 Step 6:
     - `player-dark-over-forced-light.png`: `--appearance dark`, `appearance-light -SpotterPlaybackDemo single`.
     - Then: `idb ui tap --udid 0F94… --match-key AXLabel "Close player"` and `simctl io … screenshot after-player-close-forced-light.png`.
     - Check how `PlayerView` works! In `PlayerView.swift:12-16`, `chrome = AutoHidingVisibility()` starts visible on `.onAppear { chrome.interact() }` and hides after **4 seconds**! `scripts/agent-capture.sh` defaults to `--wait 5` (5 seconds!). After 5 seconds, `chrome.isVisible` is **`false`**, and `PlayerControls` has `.accessibilityHidden(!showsControls)` (`!false == true`)!
     - Because VoiceOver is not running in the simulator, after 5 seconds `"Close player"` is hidden from the accessibility hierarchy (`accessibilityHidden(true)`), so `idb ui tap --match-key AXLabel "Close player"` will **fail to find `"Close player"`**!
  2. Also in Task 4 Step 6:
     - `multiview-empty-forced-light.png`: `appearance-light -SpotterInitialTab multiview`. (Needs full flag `-SpotterDemoContent -SpotterPhase5Demo appearance-light -SpotterInitialTab multiview`).
- **Why it matters:** If `agent-capture.sh` waits 5 s (the default) before capturing `player-dark-over-forced-light.png`, the player controls will already have faded out at 4 s, both hiding the player controls from the screenshot and causing `idb ui tap --match-key AXLabel "Close player"` to fail because `.accessibilityHidden(true)` removes the button from the AX tree.
- **What to change:**
  - In Task 2 (`player` AX audit), Task 3 (`player` large-text capture), Task 4 (`player-dark-over-forced-light.png`), and Task 5 (`player` landscape capture), pass `--wait 2` (before the 4 s auto-hide fade) so `PlayerControls` are visible in both the screenshot and the `idb ui describe-all` / `idb ui tap` tree!
  - Write out the full flags for every `agent-capture.sh` invocation in Task 4 Step 6 (`-SpotterDemoContent -SpotterPhase5Demo appearance-light ...`).

### 7. [MEDIUM] Task 5 `scripts/agent-rotate.sh` window-matching and fallback discipline
- **What is wrong:**
  Task 5 proposes `scripts/agent-rotate.sh left|right|portrait` using `osascript` to activate Simulator, `AXRaise` the first window whose name contains `"Spotter Agent"`, verify the front window's name contains `"Spotter Agent"`, and click `Device ▸ Rotate Left/Right`.
  - Two subtleties with Simulator.app on macOS:
    1. A Simulator window title is typically `<Device Name> — <iOS Version>` (e.g. `Spotter Agent (iPhone 18 Pro)`), **but** when System Settings > Accessibility > UI Scripting is enabled, sending `Device ▸ Rotate Left` once from portrait goes to landscape-left, whereas sending `Device ▸ Rotate Left` when *already* in landscape-left goes to **upside-down (portrait upside-down)**, which on iPhone does not rotate the app UI (`UIInterfaceOrientationPortraitUpsideDown` is not supported on iPhone) and leaves the window orientation desynchronized from the app's viewport!
    2. Even more importantly, `scripts/agent-rotate.sh portrait` says: *"rotates until a test screenshot of UDID `0F94…` is taller than wide."* If it sends `Rotate Right` or `Rotate Left` in a loop without waiting ~1 s for the springboard/app rotation animation to settle, `simctl io screenshot` can sample mid-rotation or rotate past portrait into landscape-right.
- **Why it matters:** Rotating into upside-down or sampling before the 0.4 s rotation animation settles will leave the simulator in the wrong orientation or fail the width/height check. Also, the owner's simulator may be open in another Simulator window—the front-window name check (`"Spotter Agent"`) is essential and must be checked immediately before *every* menu click in a loop.
- **What to change:**
  - In `scripts/agent-rotate.sh`:
    - Before rotating to `left` or `right`, check the current screenshot aspect ratio first (if `left` is requested and width > height already, do nothing; if `portrait` is requested and height > width already, do nothing).
    - To return from `left` to `portrait`, send `Device ▸ Rotate Right` once (the exact inverse of `Rotate Left`), sleep 1 s, and verify `height > width` via `simctl io 0F9489BB-B851-4084-BD4B-AD441DFB84C5 screenshot`. Never loop 90° rotations into upside-down.
    - Re-verify the frontmost Simulator window title contains `"Spotter Agent"` before every menu action.

### 8. [MEDIUM] Task 2 `GameFavoriteItems` edge case when `away.key == home.key` or `shortName` is empty, and `StreamRowMenu` modifier ordering
- **What is wrong:**
  1. Task 2 says `GameFavoriteItems.items(for:preferences:)` returns *"away then home, de-duplicated by `key`"*, and `menuTitle(shortName:isFavorite:)` / `accessibilityTitle(shortName:isFavorite:)` take `shortName: String`. In Tranche 1 Task 5 (`SearchPrefill`), we specifically saw that `Competitor.shortName` can be blank/whitespace in some payloads (falling back to `displayName` then `abbreviation`). Look at `GameContextMenu.swift:12` today: it interpolates `team.shortName`. That's fine to preserve for existing games, or even better, if `shortName` is used, keep it consistent with `GameContextMenu` today.
  2. Look at `HeroGameCard.swift:51-54` and `CompactGameCard.swift:33-36`:
     ```swift
     .buttonStyle(.plain)
     .gameContextMenu(for: game)
     .accessibilityElement(children: .combine)
     .accessibilityLabel(...)
     ```
     Task 2 Step 6 correctly notes: *"In `HeroGameCard` and `CompactGameCard`, move `.gameContextMenu(for: game)` after `.accessibilityLabel(…)` so the actions sit on the combined element."*
     Now check `LeagueRowView.swift:24-30` and `StreamRow.swift:60-62`:
     - In `LeagueRowView.swift:24-30`, `.contextMenu` is currently *before* `.accessibilityLabel` and `.accessibilityAddTraits(.isHeader)`. In Task 2 Step 6, make sure `.accessibilityAction(named: "Hide League")` is placed *after* `.accessibilityLabel` / `.accessibilityAddTraits(.isHeader)` on the `NavigationLink`.
     - In `StreamRow.swift:60-62`, `.streamRowMenu(for: match, gameID: gameID, networks: networks)` is already *after* `.accessibilityElement(children: .ignore)` and `.accessibilityLabel(accessibilityText)`, which is why `.accessibilityActions` inside `StreamRowMenu` will attach to the outer accessibility element. Good!
     - However, check `SourceRow.swift:45-54` in `SourcesView.swift`: when `source.isEnabled == false`, `SourcesView.swift:46` hides `"Refresh Now"` from the `.contextMenu` (`if source.isEnabled { Button("Refresh Now"...) }`), whereas `SourceRow.swift:52` unconditionally attaches `.accessibilityAction(named: "Refresh Now", onRefresh)` even when `!source.isEnabled`!
- **Why it matters:** Attaching `"Refresh Now"` as an active VoiceOver custom action on a disabled source (when the visual swipe action and context menu both omit it for disabled sources) is an accessibility consistency bug on the Sources screen.
- **What to change:**
  - In `SourceRow.swift:52`, gate the `"Refresh Now"` accessibility action on `source.isEnabled` (e.g. using `.accessibilityActions { if source.isEnabled { Button("Refresh Now", action: onRefresh) } ... }`) to match the context menu and swipe action in `SourcesView`.

### 9. [LOW-MEDIUM] Task 9 `scripts/rules-check.sh` grep patterns have edge-case false negatives/positives
- **What is wrong:**
  In Task 9:
  - Check 8 (`no-nanosecond-sleep`): `Task.sleep(nanoseconds|usleep|Thread.sleep`. This misses `sleep(` (POSIX C `sleep`) and `Task.sleep(until:`.
  - Check 9 (`filtering`): `localizedCaseInsensitiveContains|lowercased().contains`. Good.
  - Check 12 (`hosts`): *"every `https?://host` literal is in {`site.api.espn.com`, `site.web.api.espn.com`, `github.com`, `example.com`, `old.example.com`} or ends in `.invalid`"*. Note that `SpotterKit/Sources/SpotterAbout/AboutCatalog.swift` or license/disclosure URLs may contain `https://` URLs (e.g. `ffmpeg.org`, `videolan.org`, `gnu.org`, `spdx.org`, or skill URLs) if disclosures point outside `github.com`! If any disclosure `sourceURL` or `additionalSourceURLs` in `AboutCatalog.swift` uses another host, Check 12 will fail unless that host is allowlisted or Check 12’s allowlist matches the actual `AboutCatalog` hosts.
- **Why it matters:**Task 9 says *"Expected: 12 `PASS` lines + 1 INFO, exit 0 (the greps were clean at plan time)."* If `rules-check.sh` was already verified against the tree at plan time, keep the exact regex that passed at plan time and include the exact script body or regexes in Task 9 so the coding subagent doesn't write a slightly different regex that trips on string interpolation (like `https://\(host)` in `XtreamServer` or ` "%@"` in `GhostGuardPreviewData`).
- **What to change:**
  - Include the exact `grep` regex for Check 12 in Task 9 (specifically excluding `%@` / `\(` format/interpolation placeholders and matching only `[A-Za-z0-9.-]+` hostnames) so the coding subagent reproduces the plan-time green run verbatim.

---

## Summary of Required Edits to the Plan

1. **Task 1 (`EvidenceRenderer`):** Require `window.isHidden = false` (not `makeKeyAndVisible()`), a `defer` block that detaches `rootViewController` and `windowScene`, reading `SPOTTER_EVIDENCE_DIR` (non-empty) inside the test target while passing `TEST_RUNNER_SPOTTER_EVIDENCE_DIR` inline per `xcodebuild` command (never exported), and injecting all six root `@Environment` dependencies in `EvidenceRenderCaseView`.
2. **Task 2 (`MultiviewView` / `MultiviewTileView` / `SourceRow` / `ax-audit.py`):**
   - Pass `showsChrome` (not `chrome.isVisible`) to `tabBarInset.sample` and `.animation` in `MultiviewView`/`MultiviewCanvas`, and call `onTap()` inside `MultiviewTileView`'s default `.accessibilityAction`.
   - Gate `SourceRow`'s `"Refresh Now"` accessibility action on `source.isEnabled`.
   - Refine `scripts/ax-audit.py --bounds` so it strictly enforces bounds on top-bar/tab-bar controls and horizontal container intersection without false-failing on off-screen items in vertical `ScrollView`/`List`s or horizontal carousels.
3. **Task 3 (`FeedCardLayout` / `TeamLogoView`):**
   - Avoid double-subtracting the 16 pt horizontal margin if `.containerRelativeFrame(.horizontal)` inside `.contentMargins(.horizontal, 16, for: .scrollContent)` already passes the inset container width (`370` pt on a `402` pt screen).
   - Cap `TeamLogoView` scaling (or adapt `HeroGameCard` / `GameHeaderView` at accessibility sizes) so 52 pt and 72 pt logos do not expand to ~170 pt at AX3/AX5 and crush the center score/time column.
4. **Task 4 (`TeamColor` and Player captures):**
   - Clarify the interaction between `TeamColor`'s existing lighten step (`minimumLuminance`) and the new WCAG `maximumLuminance` clamp, and make the center gradient stop opaque (`Color.black` or `Color(white: 0.05)`) or justify keeping `0.9` opacity.
   - Pass `--wait 2` on all `player` captures (`Task 2`, `Task 3`, `Task 4`, `Task 5`) so the 4 s auto-hide timer hasn't hidden `PlayerControls` before the screenshot or `idb ui tap --match-key AXLabel "Close player"`.
5. **Task 5 (`agent-rotate.sh`):** Check aspect ratio before rotating, use `Rotate Right` (inverse of `Rotate Left`) to return to portrait rather than looping 90° rotations through upside-down, and re-verify the frontmost window title contains `"Spotter Agent"` before every menu click.
6. **Task 9 (`rules-check.sh`):** Provide the exact host-extraction regex for Check 12 so interpolation/format strings (`\(...)`, `%@`) do not cause false failures.
