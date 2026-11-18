# Spotter

Spotter is a free, open-source iPhone and iPad app (tvOS later) that lists sports games happening today and tomorrow from ESPN's unofficial API, matches each game to your own IPTV channels (M3U or Xtream Codes, with XMLTV guides) by broadcast network, guide listing, or channel name, and plays the streams with AetherEngine, including a 4-tile Multiview.

**Spotter provides no content; bring your own IPTV service.**

## Requirements

- Xcode 27.2 (Swift 6.4, Swift 6 language mode)
- iOS 26.0 or later

## Build and test

```bash
# Package unit tests (fast, no simulator)
swift test --package-path SpotterKit

# Build the app for the simulator
xcodebuild -project Spotter.xcodeproj -scheme Spotter \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build

# Both, as CI does
scripts/test.sh
```

## License

GPL-3.0 (version 3 only) with an App Store / DRM exception. See [LICENSE](LICENSE).

## Credits

- [AetherEngine](https://github.com/superuser404notfound/AetherEngine) for playback.
- Sports data comes from ESPN's unofficial API. Spotter is not affiliated with, endorsed by, or sponsored by ESPN.
- Agent skills: [swift-ios-skills](https://github.com/dpearson2699/swift-ios-skills) and [ios-simulator-skill](https://github.com/conorluddy/ios-simulator-skill).
- Built with [Superpowers](https://github.com/obra/superpowers).
