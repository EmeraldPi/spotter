#if DEBUG
import Foundation
import ESPNClient
import IPTVKit
import Matching
import SpotterModels
import Storage

/// Games decoded from bundled ESPN fixtures, re-dated around "now" so previews always show today's/tomorrow's slate.
enum PreviewData {
    static let games: [Game] = makeGames(startOfToday: Calendar.current.startOfDay(for: .now), calendar: .current)

    /// The demo's fixed "now": 21:00 on the day starting at `startOfToday` (three hours before the day's end; calendar
    /// intervals, so a DST change, even one that skips midnight, moves no game). Both live games start before it and are still live under the ghost guard
    /// (NBA 5 h, soccer 4 h) until after midnight, and always after 17:20, so a league row never reorders with the clock.
    static func demoNow(startOfToday: Date, calendar: Calendar) -> Date {
        // The day's own end, not "first valid time + 1 day": where DST skips midnight today starts at 01:00 and that
        // sum would land at 01:00 tomorrow.
        let end = calendar.dateInterval(of: .day, for: startOfToday)?.end
            ?? calendar.date(byAdding: .day, value: 1, to: startOfToday)!
        return end.addingTimeInterval(-3 * 3600)
    }

    /// The demo slate for the day starting at `startOfToday`. Pure: the two live games are anchored to the day, not
    /// to the wall clock.
    static func makeGames(startOfToday base: Date, calendar: Calendar) -> [Game] {
        let nba = decode("header-nba")
        let soccer = decode("header-soccer-discovery")
        let anchor = demoNow(startOfToday: base, calendar: calendar)
        var result: [Game] = []
        for (index, game) in (nba.prefix(6) + soccer.prefix(5)).enumerated() {
            // Spread across today (from 14:00 local, 40-minute steps) and tomorrow (from 19:00 local, 30-minute steps).
            // Local wall-clock times, never elapsed hours from the start of the day: a 22- or 25-hour DST day must not
            // move a game relative to the demo clock (21:00 local).
            let minutes = index < 8 ? 14 * 60 + index * 40 : 15 * 60 + index * 30
            result.append(game.rescheduled(to: localTime(minutes: minutes, dayOffset: index < 8 ? 0 : 1, from: base, calendar: calendar)))
        }
        if let first = result.first {
            // The live demo game is on national TV so it has broadcast matches.
            result[0] = first.rescheduled(to: first.startDate, broadcasts: demoBroadcasts + first.broadcasts)
        }
        if result.count > 1 {
            result[0] = result[0].rescheduled(
                to: anchor.addingTimeInterval(-3600), live: (88, 82, "Q3 4:12", "4:12 - 3rd Quarter"),
                broadcasts: result[0].broadcasts)
            result[6 % result.count] = result[6 % result.count].rescheduled(to: anchor.addingTimeInterval(-3000), live: (1, 1, "62'", "62' - 2nd Half"))
        }
        return result
    }

    /// `minutes` after local midnight on the calendar day `dayOffset` days after `base`'s (a time a DST gap skips lands
    /// on the next valid one).
    private static func localTime(minutes: Int, dayOffset: Int, from base: Date, calendar: Calendar) -> Date {
        let day = calendar.date(byAdding: .day, value: dayOffset, to: base)!
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)!
    }

    private static let demoBroadcasts = [
        Broadcast(name: "ESPN", shortName: "ESPN", callLetters: "ESPN", slug: "espn", medium: .tv, isNational: true, priority: 1),
        Broadcast(name: "ABC", shortName: "ABC", callLetters: "ABC", slug: "abc", medium: .tv, isNational: true, priority: 2),
        Broadcast(
            name: "FanDuel Sports Ohio", shortName: "FanDuel Ohio", callLetters: nil, slug: nil, medium: .tv,
            isNational: false, priority: 3),
    ]

    static var liveGame: Game { games[0] }
    static var scheduledGame: Game { games.first { $0.status.state == .scheduled } ?? games[1] }

    static let preferences = Preferences(
        favoriteTeams: [games[1].home.favoriteTeam])

    /// The demo schedule store. The slate and its pinned feed clock come from ONE captured day, so they can never
    /// disagree across midnight; `transform` (e.g. logo removal) touches the games only, never the clock.
    @MainActor static func scheduleStore(now: Date = .now, transform: (Game) -> Game = { $0 }) -> ScheduleStore {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        return ScheduleStore(
            previewGames: makeGames(startOfToday: start, calendar: calendar).map(transform),
            feedNow: demoNow(startOfToday: start, calendar: calendar))
    }
    @MainActor static func preferencesStore(_ prefs: Preferences = Preferences()) -> PreferencesStore {
        PreferencesStore(previewPreferences: prefs)
    }

    @MainActor static func sourcesStore(
        sources: [Source] = [], statuses: [SourceID: SourceStatus] = [:], refreshing: Set<SourceID> = []
    ) -> SourcesStore {
        let root = URL.temporaryDirectory.appending(path: "SpotterPreview-\(UUID().uuidString)", directoryHint: .isDirectory)
        let library = SourceLibrary(
            secrets: InMemorySecretStore(),
            sourcesFile: root.appending(path: "sources.json"),
            cacheRoot: { id in root.appending(path: id.rawValue.uuidString, directoryHint: .isDirectory) })
        let store = SourcesStore(library: library, loading: PreviewSourceLoading())
        store.seedForPreview(sources: sources, statuses: statuses, refreshing: refreshing)
        return store
    }

    // MARK: Demo matches

    static let demoSourceA = Source(
        id: .new(), name: "Home Xtream", kind: .xtream, xtreamServer: URL(string: "http://demo.invalid:8080"),
        xtreamUsername: "demo", addedAt: .now)
    static let demoSourceB = Source(id: .new(), name: "Sports Playlist", kind: .m3u, addedAt: .now)

    /// Channels and guide data that genuinely match `liveGame` (and nothing else).
    static let demoContent: [SourceContent] = {
        let start = liveGame.startDate
        func channel(_ source: Source, _ name: String, group: String?, guide: String? = nil) -> Channel {
            Channel(
                id: ChannelID(sourceID: source.id, key: name), sourceID: source.id, name: name,
                normalizedName: ChannelNameNormalizer.normalize(name), group: group,
                quality: ChannelNameNormalizer.quality(of: name), isBackup: ChannelNameNormalizer.isBackup(name),
                streamURL: URL(string: "http://demo.invalid/live/\(name.replacing(" ", with: "-"))")!, guideChannelID: guide)
        }
        let a = [
            channel(demoSourceA, "ESPN FHD", group: "US Sports", guide: "espn.us"),
            channel(demoSourceA, "ESPN HD", group: "US Sports", guide: "espn.us"),
            channel(demoSourceA, "ESPN HD Backup", group: "US Sports"),
            channel(demoSourceA, "ABC HD", group: "US Entertainment"),
            channel(demoSourceA, "FanDuel Sports Ohio HD", group: "Regional Sports"),
            channel(demoSourceA, "NBA League Pass 3: Grizzlies vs Cavaliers HD", group: "NBA League Pass", guide: "nba3"),
        ]
        let b = [
            channel(demoSourceB, "ESPN", group: "Sports"),
            channel(demoSourceB, "ABC 5 Cleveland", group: "Local"),
            channel(demoSourceB, "Sports 7 4K", group: " ", guide: "sports7"),
            channel(demoSourceB, "PPV 3: Memphis Grizzlies @ Cleveland Cavaliers", group: "PPV Events"),
        ]
        let programmes = [
            Programme(
                guideChannelID: "espn.us", start: start, stop: start.addingTimeInterval(3 * 3600),
                title: "NBA Basketball: Memphis Grizzlies at Cleveland Cavaliers"),
            Programme(
                guideChannelID: "nba3", start: start, stop: start.addingTimeInterval(3 * 3600),
                title: "Grizzlies at Cavaliers"),
            Programme(
                guideChannelID: "sports7", start: start.addingTimeInterval(-600), stop: start.addingTimeInterval(3 * 3600),
                title: "NBA Tonight: Grizzlies @ Cavaliers"),
        ]
        return [
            SourceContent(
                sourceID: demoSourceA.id, sourceName: demoSourceA.name, order: 0, channels: a,
                guideChannelIDs: ["espn.us", "nba3"], programmes: programmes.filter { $0.guideChannelID != "sports7" }),
            SourceContent(
                sourceID: demoSourceB.id, sourceName: demoSourceB.name, order: 1, channels: b,
                guideChannelIDs: ["sports7"], programmes: programmes.filter { $0.guideChannelID == "sports7" }),
        ]
    }()

    /// Real matcher output for every preview game.
    static let matchResults: [String: GameMatches] = MatchEngine.match(
        games, index: MatchIndex(sources: demoContent, revision: 0), overrides: MatchOverrides(),
        now: demoNow(startOfToday: Calendar.current.startOfDay(for: .now), calendar: .current))

    /// A demo game none of the demo channels show.
    static var noMatchGame: Game { games.first { matchResults[$0.id]?.streamCount == 0 && !$0.isLive } ?? games[1] }

    @MainActor static func matchStore(results: [String: GameMatches]? = nil) -> MatchStore {
        MatchStore(previewResults: results ?? matchResults)
    }

    @MainActor static func demoSourcesStore() -> SourcesStore {
        sourcesStore(
            sources: [demoSourceA, demoSourceB],
            statuses: [
                demoSourceA.id: SourceStatus(channelCount: demoContent[0].channels.count, channelsRefreshedAt: .now),
                demoSourceB.id: SourceStatus(channelCount: demoContent[1].channels.count, channelsRefreshedAt: .now),
            ], refreshing: [])
    }

    /// Several sources: healthy Xtream, M3U with a guide problem, one refreshing, one off, one failing.
    static let sampleSources: (sources: [Source], statuses: [SourceID: SourceStatus], refreshing: Set<SourceID>) = {
        let now = Date.now
        let xtream = Source(
            id: .new(), name: "Home Xtream", kind: .xtream, xtreamServer: URL(string: "http://example.com:8080"),
            xtreamUsername: "user", addedAt: now)
        let m3u = Source(id: .new(), name: "Sports Playlist", kind: .m3u, addedAt: now)
        let loading = Source(id: .new(), name: "New Provider", kind: .m3u, addedAt: now)
        let off = Source(id: .new(), name: "Backup", kind: .m3u, isEnabled: false, addedAt: now)
        let broken = Source(id: .new(), name: "Old Xtream", kind: .xtream, xtreamServer: URL(string: "http://old.example.com"), xtreamUsername: "me", addedAt: now)
        let statuses: [SourceID: SourceStatus] = [
            xtream.id: SourceStatus(
                channelCount: 1234, linkedChannelCount: 900, programmeCount: 5000,
                channelsRefreshedAt: now.addingTimeInterval(-3600), guideRefreshedAt: now.addingTimeInterval(-3600),
                accountExpiresAt: now.addingTimeInterval(86400 * 40), maxConnections: 2),
            m3u.id: SourceStatus(
                channelCount: 312, programmeCount: 2400, channelsRefreshedAt: now.addingTimeInterval(-7200),
                guideRefreshedAt: now.addingTimeInterval(-7200), guideProblem: .guideUnavailable),
            loading.id: .empty,
            off.id: SourceStatus(channelCount: 80, channelsRefreshedAt: now.addingTimeInterval(-86400 * 3)),
            broken.id: SourceStatus(
                channelCount: 50, programmeCount: 1200, channelsRefreshedAt: now.addingTimeInterval(-86400),
                guideRefreshedAt: now.addingTimeInterval(-86400), channelsProblem: .unauthorized),
        ]
        return ([xtream, m3u, loading, off, broken], statuses, [loading.id])
    }()

    private static func decode(_ name: String) -> [Game] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let games = try? ESPNHeaderDecoder.decode(data)
        else { return [] }
        return games
    }
}

private extension Game {
    func rescheduled(to date: Date, live: (Int, Int, String, String)? = nil, broadcasts: [Broadcast]? = nil) -> Game {
        let status = live.map { GameStatus(state: .live, shortDetail: $0.2, detail: $0.3) }
            ?? GameStatus(state: .scheduled, shortDetail: "", detail: "")
        func scored(_ c: Competitor, _ score: Int?) -> Competitor {
            Competitor(
                key: c.key, displayName: c.displayName, shortName: c.shortName, abbreviation: c.abbreviation,
                location: c.location, colorHex: c.colorHex, alternateColorHex: c.alternateColorHex,
                logoURL: c.logoURL, logoDarkURL: c.logoDarkURL, score: score.map(String.init), isHome: c.isHome)
        }
        return Game(
            id: id, league: league, startDate: date, name: name, shortName: shortName, status: status,
            away: scored(away, live?.0), home: scored(home, live?.1), broadcasts: broadcasts ?? self.broadcasts)
    }
}

private struct PreviewSourceLoading: SourceLoading {
    func loadChannels(
        _ configuration: SourceConfiguration, sourceID: SourceID, progress: (@Sendable (LoadProgress) -> Void)?
    ) async throws -> ChannelLoad {
        throw SourceProblem.unreachable
    }

    func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad {
        throw SourceProblem.guideUnavailable
    }
}
#endif
