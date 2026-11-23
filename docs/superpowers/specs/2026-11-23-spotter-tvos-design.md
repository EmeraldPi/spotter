# Spotter for tvOS — Design

Date: 2026-11-23
Status: Draft (awaiting owner approval; reviewer check pending)
Parent spec: `docs/superpowers/specs/2026-11-17-spotter-design.md` (§8 tvOS notes)
Roadmap: `docs/superpowers/plans/2026-11-17-spotter-roadmap.md` (Phase 7)

## 1. Intent

Spotter on Apple TV answers the same question as on the phone — **"what games are on today or tomorrow, and which of my IPTV streams is showing them?"** — on the living-room screen, driven by the Siri Remote instead of touch. It is a **full port**: every phone tab (Games, Multiview, Sources, Settings, Search, About) exists on TV, backed by the same `SpotterKit` and the same app-layer stores. The UI mirrors the phone's organization screen-for-screen so a phone user already knows where everything is; only the interaction idiom changes (focus + click instead of tap, scroll, drag, long-press).

Why now: Phases 1–6 are done and owner-accepted. The architecture was held tvOS-ready from day one (`SpotterKit` declares `.tvOS(.v26)`, nothing in it imports UIKit), AetherEngine 7.70.0 declares `.tvOS(.v18)`, and the tvOS 27.2 simulator runtime is installed on the build machine — so the two historical blockers are gone.

## 2. Goals, non-goals, anti-goals

**Goals (v1 TV)**
- New `SpotterTV` app target in `Spotter.xcodeproj`, deployment target **tvOS 26.0**, reusing `SpotterKit` unchanged and the app-layer stores (`ScheduleStore`, `SourcesStore`, `MatchStore`, `SearchStore`, `PreferencesStore`) via target membership.
- Games home: Today/Tomorrow, Live + sport filters, Featured row, league rows, league full list, hide league, favorite team — all focus-navigable.
- Game page: header, Watch, Broadcast/Guide/Name tabs, stream rows, pin/exclude overrides, "Search Channels" prefill.
- Single-stream player with the same recovery, Try-next and unavailable-state behavior as the phone.
- Multiview up to **4 tiles** (TV is always a big screen), Grid/Focus, score overlays, swap/remove/retry, Stop All.
- Sources: add/edit/validate/refresh/enable/delete for M3U and Xtream, guide override, same Keychain + encrypted-cache rules.
- Search (teams/games/channels), Settings (favorites, hidden leagues, league order, appearance, refresh intervals), Diagnostics, About with the identical license bundle.
- Builds, runs and captures on the agent Apple TV simulator; Release recipe extended to the TV target.

**Non-goals (TV v1)**
- Top Shelf, Siri universal search, TV app Siri suggestions. Later list, like widgets on iOS.
- Picture in Picture beyond what AetherEngine provides by default (same stance as iOS).
- iCloud sync of sources/preferences between phone and TV (already on the iOS later list; TV starts with a fresh container and the user re-adds sources — same precedent as the bundle-ID change).
- A shared-UI refactor: TV screens are written fresh in `SpotterTV/` even where they resemble phone screens.

**Out of scope permanently** (inherited): Xtream VOD/series, DVR/recording/catch-up, full EPG grid guide, analytics/crash SDKs, any network traffic beyond ESPN / user IPTV-EPG servers / ESPN and playlist-listed logo URLs.

**Anti-goals**
- TV work breaking the iOS app: the `Spotter` target is untouched except where a file is *provably* shared, and every shared-file change must keep both targets green.
- Copying Rivulet code or AetherEngine `Examples/` into TV sources (same clean-room rule).
- A TV port that only works with new logic forks in `SpotterKit`: matching, decoding, caching and playback policy stay platform-neutral.

## 3. Constraints

- Toolchain: Xcode 27.2, Swift 6.4, Swift 6 language mode, strict concurrency. tvOS 26.0 deployment target.
- AetherEngine from `docs/api.md` only, product `AetherEngine` only, no `AetherEngineSMB`, no optional traits, FFmpeg stays dynamically linked. Verify at implementation start that `AetherPlayerSurface` and the load/recovery API used by `PlaybackController` compile and run for tvOS (the package declares the platform; the UI surface is the residual risk).
- Bundle ID: same `com.emeraldpi.spotter` for both targets (universal purchase, one listing; keychains are per-device anyway). Owner confirms at plan sign-off.
- Secrets in Keychain only, same service `com.emeraldpi.spotter.secrets`, same `AfterFirstUnlockThisDeviceOnly` (valid on tvOS, which has no device lock). `sources.json` holds no secrets. No URLCache/cookies for source traffic; channel logos only through the private no-cache loader.
- ATS: the TV target needs the same partial `Info.plist` exception for plain HTTP (timeline: same file pattern as `Spotter/Info.plist`).
- Privacy manifest: same posture (no tracking, no collected data). The `SystemBootTime` reason (35F9.1) for the schedule clock applies on tvOS too.
- One type per file, small structs, no computed-property sub-views, Swift Testing with fixtures, no live network in unit tests, conventional commits — all inherited.
- Simulator discipline inherited and extended: clean installs and captures use ONLY the agent simulators — iPhone `0F9489BB-B851-4084-BD4B-AD441DFB84C5` and Apple TV `8D12AB7B-BBAA-418F-BE22-3F2A0879688C` (Apple TV 4K 3rd-gen, tvOS 27.2, created 2026-11-23 via `xcrun simctl create`; runtime installed via `xcodebuild -downloadPlatform tvOS`). Never uninstall/erase owner simulators.

## 4. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **Chosen** | **Separate `SpotterTV` target + `SpotterTV/` sources, reusing `SpotterKit` and the app stores by target membership** | The spec's architecture section reserved `SpotterTV/` for exactly this. `SpotterKit` needs zero changes (it already declares tvOS and avoids UIKit). TV bugs can't sink the iOS app. Costs one more target's worth of app-layer SwiftUI, but the screens need focus rethinks anyway. |
| Rejected | Universal target with `#if os(tvOS)` branches | Threads TV conditionals through every phone-optimized screen (glass tab bar, idiom checks, sheets, swipe actions, drag reorder). Every TV fix risks the accepted iOS app; review burden on every later iOS change. |
| Rejected | Shared-UI package refactor first | Large churn with no payoff: phone screens are touch-first (carousels tuned for swipe, drag reorder, tap/long-press) and the TV versions differ in navigation structure, so most screens get written fresh regardless. Revisit only if a second TV-era refactor earns it. |

Owner decisions already taken in brainstorming: full port (not lean-back), Multiview audio is **click-to-select** (arrowing only highlights; clicking moves sound — §6.4), Phase 7 plans are drafted by Opus (`anthropic/opus`) and reviewed by GPT Astra (`openai/gpt-6.2-astra`), TV builds stay **agent-sim-only** (no owner-TV mirror; revisited only if the owner says so), and the owner Apple TV is available for **non-gating** smoke testing (owner validated four concurrent real streams on iPhone 2026-11-23).

## 5. Architecture

```
Spotter.xcodeproj         Spotter (iOS) + SpotterTV (tvOS) + SpotterTests (iOS host)
Spotter/                  iOS SwiftUI (unchanged unless a file is provably shared)
SpotterTV/                tvOS SwiftUI: SpotterTVApp, TV tab shell, TV screens (new)
Spotter/Stores/           shared by membership: Schedule/Sources/Match/Search/Preferences stores
Spotter/App/Playback/    shared by membership: PlaybackCoordinator, PlaybackDriver, viewport, audio session
Spotter/Features/*        shared by membership ONLY where the view is focus-clean as-is
                          (pure rows/cards); adapted copies live in SpotterTV/ otherwise
SpotterKit/               unchanged (already tvOS-ready; no new targets expected)
```

- **Sharing mechanism:** Xcode file-system-synchronized groups with per-file target membership — the same mechanism already used for the `Info.plist` membership exception. No new package, no copy-paste forks: a file is either shared by membership or has a TV-specific counterpart, never both with drift.
- **Branch ruling (builder-check resolution, my call):** minimal, seam-localized platform branches are allowed in provably-shared files — e.g. an explicit tvOS path in `MultiviewViewport`, availability branches around `.tabBarMinimizeBehavior` / `.tabViewSearchActivation`, a tvOS path for the idle-timer call. Each such branch must keep **both** targets green and ride the existing iOS suites as regression. What stays banned is whole-screen `#if os()` duplication and new cross-target abstractions; anything bigger than a seam gets a TV-specific counterpart file instead.
- **Known app-layer leaks to fix at the seam** (verified 2026-11-23, not exhaustive): `UIDevice.current.userInterfaceIdiom == .phone` in `RootTabView.applyPlaybackContext` (TV takes the large-screen path — always allow 4 tiles); `UIApplication.shared.isIdleTimerDisabled` in `PlaybackRuntime` (verify tvOS behavior, keep video-alive semantics); `UIImage` in `ChannelLogo*` (compiles on tvOS as-is); `.tabBarMinimizeBehavior` / `.tabViewSearchActivation` modifiers (verify tvOS availability, branch where absent).
- **Suggested implementation slices** (tasking belongs to the plan, not this doc): 7A target scaffolding + TV tab shell + Games home; 7B game page + single player; 7C Multiview; 7D Sources + Search + Settings/About/Diagnostics; 7E hardening (focus/AX audit, performance, evidence, release recipe, branch review).

## 6. UI (tvOS)

- **Tabs:** plain SwiftUI `TabView` (renders the system top tab bar on tvOS — verify on the agent TV sim). Same five tabs as the phone: Games, Multiview, Sources, Settings + Search as its own tab. No search-field activation API: the Search tab owns a visible search field (Siri Remote keyboard + dictation + iPhone Remote keyboard come free with the system keyboard).
- **Games home:** same organization — day picker, Live + sport filter chips (focusable buttons), Featured row, league rows, league full list. Horizontal carousels map to focus movement; each row is a `focusSection`. Long-press menus (★ team, Hide League) become touchpad long-press `contextMenu`s (verify on sim; identical items).
- **Game page:** header, Watch (initial focus lands here), Broadcast/Guide/Name segmented tabs as focusable buttons, stream rows (click = play, context menu = pin/exclude/+. add-to-multiview as a focusable row button alongside the menu). No-matches state keeps the prefilled-Search handoff.
- **Reorder without drag** (favorites, league order): per-row Move Up / Move Down / Remove actions in place of drag handles; order persists through the same identity-based store APIs. No new gestures to learn.
- **Sources forms:** same fields and validation as iOS (M3U URL / Xtream server+user+pass, guide override), same progress states, same status rows. TV keyboard entry only — no QR/camera (no camera on Apple TV), no companion entry (no iCloud sync); the iPhone Remote keyboard covers the worst of it.
- **Settings/About/Diagnostics:** same content — appearance picker (system/dark/light via the one root `.preferredColorScheme`), integer-hour refresh steppers, Diagnostics link + verbose toggle, About with runtime `EngineInfo` version and the identical `SpotterAbout` license bundle (verify resource inclusion in the TV target).
- **Appearance:** TV follows the same preference; the always-dark video chrome rules carry over (player + active Multiview force dark, empty states inherit).

## 7. Playback + Multiview (tvOS deltas)

- **Single player:** same coordinator flow (restrict → lookup → reconcile → load; `.sourceUnavailable` refusal path unchanged). Presentation: verify `.fullScreenCover` on tvOS, else a pushed full-screen surface — builder spikes this in 7B. Controls are focusable buttons (play/pause, mute, Try Next, Add to Multiview, Close); the Siri Remote Play/Pause button should also toggle (verify routing). No scrubber (live). Interactive dismiss maps to Menu.
- **Multiview (owner-decided): click-to-select audio.** Focus highlight shows teams/score overlay; clicking a tile moves audio there (volume-only, stable primary — the Phase 4 model is unchanged, only the gesture driving `selectAudio` differs). Hidden/unfocused tiles behave exactly as on phone (engines stopped, assignments retained). Tile menu (swap/remove/retry) via context menu; Stop All and Grid/Focus toggles as focusable toolbar buttons.
- **Viewport:** tvOS always takes the large-screen path — max 4 tiles, no 2-tile portrait rule, no orientation changes. `MultiviewViewport` gains an explicit tvOS branch (no `userInterfaceIdiom` sniffing).
- **Limits carried over:** two-concurrent-real-stream validation ceiling, Xtream 509 behavior, no automatic retries on rate-limit, polling leases only with visible demand — all platform-independent, all unchanged.

## 8. Persistence, privacy, packaging

- Same files, same rules: `sources.json` (no secrets), `preferences.json`, encrypted channel/guide caches, Keychain service `com.emeraldpi.spotter.secrets`. Fresh TV install starts empty; the user re-adds sources.
- `SpotterAbout` license bundle ships in the TV target; `AboutCatalog` pins and `EngineInfo` runtime comparison apply unchanged (TV build must show the same engine version).
- DEBUG launch args mirror the phone set where useful for captures (`-SpotterDemoContent` at minimum); TV-only demo scenarios only if a slice needs them. Release builds contain no demo strings (extend `release-check.sh`).
- Scripts: `agent-capture.sh` needs a TV path (agent TV UDID, focus-aware navigation instead of taps — verify `idb` tvOS support; fallback `simctl io screenshot` is recorded as acceptable with reduced audit power). `test.sh` destination guard stays iOS-only; TV build/test commands are new. `rules-check.sh` gains the TV mechanical checks.

## 9. Testing

- `SpotterKit`: no new suites expected (no logic changes); the package tests run unchanged and must stay green.
- New TV-suite coverage only for TV-only seams: viewport branch, click-to-select audio calls, reorder-without-drag persistence mapping, presentation seam (cover vs push). Everything else reuses store/core suites.
- Simulator: build + run on the agent Apple TV for every slice, `idb describe-all` tree checks where supported, `ax-audit` focus/label pass, screenshots per slice. Render-harness (`EvidenceRenderCase`) reuse only if it runs under a tvOS host — else device captures only (builder confirms).
- **Focus/AT audit baseline (my call, owner corrects):** VoiceOver, Full Keyboard Access, Reduce Motion and Differentiate Without Color on the agent TV sim, against the current Siri Remote (USB-C, touchpad). Older d-pad remotes ride the focus engine's default behavior — no separate pass. If a hardware gate exists (open owner input below), hardware VoiceOver feel and Siri Remote feel join the owner's pass the way the iOS VoiceOver pass did.
- **Open owner inputs (decided at design approval, plan reads them here):** (a) whether simulator-only evidence gates TV v1 or a real-Apple-TV hardware pass does — and on which model, provisioned how; (b) whether TV builds mirror to an owner Apple TV install-only like the iPhone rule, or stay agent-sim-only (a wrong guess here repeats the Phase 3 data-loss mode, so the plan touches no owner TV container until this is answered); (c) the exact Phase 7 planner/reviewer model IDs.
- No live network in unit tests. Real-stream validation ceiling (two concurrent streams) applies to TV acceptance exactly as it did on phone.

## 10. Risks

1. `AetherPlayerSurface` on tvOS — package declares the platform, surface behavior unverified. Mitigation: 7B starts with a spike that loads one live stream on the agent TV sim; if the surface needs engine-side work, Phase 7 stops and the owner is told (no app-layer thrash first).
2. `idb` TV automation may not exist — then focus navigation can't be scripted and acceptance leans on scripted screenshots + owner pass. Recorded fallback, not a blocker.
3. Four concurrent real decodes on Apple TV hardware — the owner's iPhone validated 4 real streams (2026-11-23), but tvOS thermal/CPU headroom is unproven. Mitigation: non-gating hardware smoke slice on the owner's Apple TV (agent-sim-only stays the install rule); if 4-up strains the box, the plan falls back to fewer tiles rather than relitigating the design.
3. Focus-edge cases (carousel wrap, sheet focus trap in the replacement chooser, Menu-button dismissal paths) — the 7E audit owns these; the owner's VoiceOver/focus pass is the gate, as on iOS.

## 11. Left to the plan / builder

- Exact slice tasking, file lists, and per-slice evidence (plan file's job).
- Whether `fullScreenCover`, `contextMenu` long-press, `.searchable`, and Play/Pause routing behave on tvOS 27.2 as assumed (spike-and-branch in 7A/7B; assumptions marked above).
- TV Preview Content shape (mirror phone scenarios or a minimal seed set).
- TV app icon, Top Shelf icon treatment, display name.
- Bundle-ID confirmation (proposed: same `com.emeraldpi.spotter`) and any upload-time answers the TV listing needs (no submission work in v1, same as iOS).
