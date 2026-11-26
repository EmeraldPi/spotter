# Spotter Privacy Policy

Effective: 2026-11-26

Spotter is a free, open-source app for iPhone, iPad, and Apple TV. It is designed so there is almost nothing to say in a privacy policy:

- **No accounts. No analytics. No crash SDKs. No backend.**
- **Data Not Collected** — this matches the app's `PrivacyInfo.xcprivacy` (`NSPrivacyTracking = false`, no collected data types) and the App Store privacy nutrition label.
- **No tracking**, so Spotter never shows the App Tracking Transparency prompt.

## What leaves your device

Only the requests you ask Spotter to make:

1. **Sports schedule** — Spotter fetches game listings from ESPN's unofficial API. ESPN sees a normal HTTPS request including your device's IP address, as with any website you visit.
2. **Your IPTV and guide servers** — when you add a source (M3U URL or Xtream Codes login, optional XMLTV guide URL), Spotter contacts only those servers to download channels and guide listings. Those servers see your IP address and the credentials you entered. You may use plain-HTTP hosts; that allowance exists only for servers you configure.
3. **Logos** — team logos come from the logo URLs ESPN returns (loaded with the shared URL cache). Channel logos come only from `tvg-logo` URLs listed in your own playlists, loaded through a private in-memory loader (no shared cache, no cookies).

Spotter provides no content; you bring your own IPTV service.

## What stays on your device

- **Preferences** (favorites, hidden leagues, league order, appearance, refresh intervals) and **source lists** (names, URLs — never passwords) are stored as files on your device.
- **Secrets** (Xtream passwords and credential-bearing URLs) are stored only in the iOS/tvOS Keychain (`com.emeraldpi.spotter.secrets`, unlocked after first unlock) and never written to preferences files, caches, or logs.
- **Channel and guide caches** are encrypted on disk with a per-install key. M3U playlists are streamed and never written to disk; only guide bodies (which hold no credentials) pass through a swept work directory.
- **Channel logos** are kept in memory only (up to ~300 entries / ~1 MB) and forgotten when the app restarts.

Deleting a source removes its channels and guide data and queues its secrets and cache for cleanup. Disabling a source stops all requests to that provider.

## One system API disclosure

Spotter reads the device's system boot time solely to run a monotonic clock for schedule polling (`NSPrivacyAccessedAPICategorySystemBootTime`, reason `35F9.1`). It is not used for identification or tracking.

## Children

Spotter has no accounts, chat, or user-generated content and collects no personal data from anyone, including children.

## Changes

If this policy ever changes, the updated file will ship in the same public repository before any App Store build that relies on it.

## Contact

Questions: open an issue at <https://github.com/EmeraldPi/spotter/issues>.
