# Spotter

> What games are on today and tomorrow — and which of *your* channels is showing them?

Spotter is a free, open-source app for iPhone, iPad, and Apple TV. It lists sports games happening **today and tomorrow** from ESPN's unofficial API, matches each game to your own IPTV channels (M3U or Xtream Codes, with XMLTV guides) by **broadcast network**, **guide listing**, or **channel name**, and plays the streams with AetherEngine — including a 4-tile **Multiview**.

**Spotter provides no content; bring your own IPTV service.**

| Games | Game page | Multiview on TV |
| --- | --- | --- |
| ![Games list showing today's games with stream counts](docs/screenshots/phase-3/games-with-counts.png) | ![Game page with teams, score, and matched streams](docs/screenshots/phase-3/game-page.png) | ![Four-tile Multiview on Apple TV](docs/screenshots/phase-7/final/multiview-four.png) |

## How it works

1. **See what's on.** Today and tomorrow's games across the leagues ESPN exposes — live first, then upcoming, with scores and start times. Works before you add any source.
2. **Find your stream.** Each game is matched to your channels three ways: the broadcast network (e.g. ESPN, ABC), what's in your XMLTV guide right now, and event-style channel names ("Lakers @ Celtics"). Pin a channel with *Always use* or hide a miss with *Wrong game*.
3. **Watch.** One tap plays the best match. Add more tiles to watch up to four games at once — one tile audible, tap a tile to move sound there.

## Highlights

- **Games first:** Featured carousel, per-league rows, Today/Tomorrow picker, live/sport filters, favorites with ★, hidden leagues, custom league order.
- **Three-way matching:** Broadcast (national/local split) → Guide → Name, with HD preferred, source order respected, and user overrides that stick.
- **Playback:** single-player with *Try next stream*, plus Grid/Focus Multiview (2-up on iPhone portrait, 4-up on landscape, iPad, and TV).
- **Search:** teams, games, and your channels in one place — channel results play instantly.
- **TV-first remote design:** focus-driven cards, click-to-select audio, accessible rows and settings throughout.
- **Private by design:** no accounts, no analytics, no crash SDKs, no backend. Requests go only to ESPN, your IPTV/EPG servers, and logo URLs from your own playlists. Secrets live in the Keychain; the channel cache is encrypted.
- **Open:** GPL-3.0 (v3 only) with an App Store / DRM exception. Full license texts bundled in Settings → About.

## Requirements

- Xcode 27.2 (Swift 6.4, Swift 6 language mode, strict concurrency)
- iOS 26.0 or later · tvOS 26.0 or later
- An IPTV provider of your own (M3U URL or Xtream Codes login, optional XMLTV guide)

## Build and test

```bash
# Package unit tests (fast, no simulator) — run before every commit touching SpotterKit
swift test --package-path SpotterKit

# Build the app for the simulator
xcodebuild -project Spotter.xcodeproj -scheme Spotter \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

# Or both, as CI does (iOS)
scripts/test.sh

# tvOS (agent Apple TV simulator only; see AGENTS.md). Builds the app and runs the hosted
# unit tests. There are no tvOS UI tests (owner policy): TV UI behavior is checked manually.
SPOTTER_DERIVED_DATA=$(mktemp -d) scripts/test-tv.sh
```

See [AGENTS.md](AGENTS.md) for the full agent/contributor workflow, simulator rules, and the project decision log.

## Project layout

```
Spotter.xcodeproj         iOS app project (file-system-synchronized groups)
Spotter/                  iOS/iPadOS SwiftUI app target
SpotterTV/                tvOS SwiftUI app target (shares Spotter/ files by membership)
SpotterKit/               local Swift package: SpotterModels, ESPNClient, IPTVKit,
                          Matching, Storage, Playback (+ Swift Testing suites)
docs/superpowers/         specs and plans
scripts/                  build/test helpers
```

## Contributing

Issues and pull requests are welcome. Read [AGENTS.md](AGENTS.md) first — it covers the clean-room rules (never copy Rivulet code), the AetherEngine-from-docs rule, privacy rules, and the Superpowers workflow. Run `swift test --package-path SpotterKit` before every commit touching `SpotterKit`.

## License

GPL-3.0 (version 3 only) with an App Store / DRM exception. See [LICENSE](LICENSE).

## Credits

- [AetherEngine](https://github.com/superuser404notfound/AetherEngine) for playback.
- Sports data comes from ESPN's unofficial API. Spotter is not affiliated with, endorsed by, or sponsored by ESPN.
- Agent skills: [swift-ios-skills](https://github.com/dpearson2699/swift-ios-skills) and [ios-simulator-skill](https://github.com/conorluddy/ios-simulator-skill).
- Built with [Superpowers](https://github.com/obra/superpowers).
