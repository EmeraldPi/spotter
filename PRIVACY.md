# Spotter Privacy Policy

Effective: 2026-12-02

Spotter is a free, open-source app for iPhone, iPad, and Apple TV. It is designed so there is almost nothing to say in a privacy policy:

- **No Spotter accounts. No analytics. No crash SDKs. No backend.** (Optional iCloud sync uses your own Apple ID; see below.)
- **Data Not Collected** — this matches the app's `PrivacyInfo.xcprivacy` (`NSPrivacyTracking = false`, no collected data types) and the App Store privacy nutrition label.
- **No tracking**, so Spotter never shows the App Tracking Transparency prompt.

## What leaves your device

Only the requests you ask Spotter to make:

1. **Sports schedule** — Spotter fetches game listings from ESPN's unofficial API. ESPN sees a normal HTTPS request including your device's IP address, as with any website you visit.
2. **Your IPTV and guide servers** — when you add a source (M3U URL or Xtream Codes login, optional XMLTV guide URL), Spotter contacts only those servers to download channels and guide listings. Those servers see your IP address and the credentials you entered. You may use plain-HTTP hosts; that allowance exists only for servers you configure.
3. **Logos** — team logos come from the logo URLs ESPN returns (loaded with the shared URL cache). Channel logos come only from `tvg-logo` URLs listed in your own playlists, loaded through a private in-memory loader (no shared cache, no cookies).

4. **Your own iCloud (sync, on by default when iCloud is available)** — see "iCloud sync" below. This goes only to Apple's iCloud, under your Apple ID; it never goes to the developer or any other party.

Spotter provides no content; you bring your own IPTV service.

## What stays on your device

- **Preferences** (favorites, hidden leagues, league order, appearance, refresh intervals) and **source lists** (names, URLs — never passwords) are stored as files on your device.
- **Secrets** (Xtream passwords and credential-bearing URLs) are stored in the iOS/tvOS Keychain (`com.emeraldpi.spotter.secrets`, unlocked after first unlock) and never written to preferences files, caches, or logs. With iCloud sync on, a copy also goes to your own iCloud as described below.
- **Channel and guide caches** are encrypted on disk with a per-install key. M3U playlists are streamed and never written to disk; only guide bodies (which hold no credentials) pass through a swept work directory.
- **Channel logos** are kept in memory only (up to ~300 entries / ~1 MB) and forgotten when the app restarts.

Deleting a source removes its channels and guide data and queues its secrets and cache for cleanup (with iCloud sync on, the deletion also reaches your other devices and iCloud). Disabling a source stops all requests to that provider.

## iCloud sync

Spotter can keep your preferences, sources and match overrides the same across your iPhone, iPad, and Apple TV. It is **on by default** when you are signed in to iCloud, and it uses only your own iCloud account; the developer runs no server and cannot see your data.

**What syncs**

- **Preferences and match overrides** — favorites, hidden leagues, league order, appearance, refresh intervals, and your pinned channels and "Wrong game" choices — through iCloud key-value storage.
- **Source details** — names, server hosts, usernames, enabled state and priority order — through iCloud key-value storage. URLs that contain credentials are never put there.
- **Source credentials** — Xtream passwords and credential-bearing playlist or guide URLs. These are stored in **your own iCloud**: in a private CloudKit record whose secret content is a CloudKit encrypted field, and, between iPhone and iPad, in iCloud Keychain. Apple protects them in transit and at rest. Apple's guarantee that only you hold the keys applies only if you have turned on **Advanced Data Protection** for iCloud; without it they are protected by Apple's standard iCloud encryption, so Apple can technically access them under its own policies; the developer cannot. This is how an Apple TV gets your sources without retyping them.

Nothing else syncs: no viewing history, no channel lists, no guide data, no logs.

**Turning it off** — use the iCloud Sync switch in Spotter's Settings. It is per device. Turning it off keeps everything already on that device, stops that device from reading or writing iCloud, and deletes nothing from iCloud: copies that already synced stay in your iCloud (and on your other devices) until you remove them there or delete the source on a device that has sync on. With sync off, deleting a source removes it from that device only.

**Signed out of iCloud** — Spotter keeps working entirely on the device. Signing in as a different Apple ID never copies one account's data into another.

## One system API disclosure

Spotter reads the device's system boot time solely to run a monotonic clock for schedule polling (`NSPrivacyAccessedAPICategorySystemBootTime`, reason `35F9.1`). It is not used for identification or tracking.

## Children

Spotter has no accounts, chat, or user-generated content and collects no personal data from anyone, including children.

## Changes

If this policy ever changes, the updated file will ship in the same public repository before any App Store build that relies on it.

## Contact

Questions: open an issue at <https://github.com/EmeraldPi/spotter/issues>.
