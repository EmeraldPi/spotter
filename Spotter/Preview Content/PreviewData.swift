#if DEBUG
import Foundation
import ESPNClient
import IPTVKit
import SpotterModels
import Storage

/// Games decoded from bundled ESPN fixtures, re-dated around "now" so previews always show today's/tomorrow's slate.
enum PreviewData {
    static let games: [Game] = {
        let nba = decode("header-nba")
        let soccer = decode("header-soccer-discovery")
        let base = Calendar.current.startOfDay(for: .now)
        var result: [Game] = []
        for (index, game) in (nba.prefix(6) + soccer.prefix(5)).enumerated() {
            // Spread across today (+3h … ) and tomorrow.
            let offset: TimeInterval = index < 8 ? Double(index) * 2400 + 3600 * 14 : 86400 + 3600 * 15 + Double(index) * 1800
            result.append(game.rescheduled(to: base.addingTimeInterval(offset)))
        }
        if result.count > 1 {
            result[0] = result[0].rescheduled(to: .now.addingTimeInterval(-3600), live: (88, 82, "Q3 4:12", "4:12 - 3rd Quarter"))
            result[6 % result.count] = result[6 % result.count].rescheduled(to: .now.addingTimeInterval(-3000), live: (1, 1, "62'", "62' - 2nd Half"))
        }
        return result
    }()

    static var liveGame: Game { games[0] }
    static var scheduledGame: Game { games.first { $0.status.state == .scheduled } ?? games[1] }

    static let preferences = Preferences(
        favoriteTeams: [games[1].home.favoriteTeam])

    @MainActor static func scheduleStore() -> ScheduleStore { ScheduleStore(previewGames: games) }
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
    func rescheduled(to date: Date, live: (Int, Int, String, String)? = nil) -> Game {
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
            away: scored(away, live?.0), home: scored(home, live?.1), broadcasts: broadcasts)
    }
}

private struct PreviewSourceLoading: SourceLoading {
    func loadChannels(_ configuration: SourceConfiguration, sourceID: SourceID) async throws -> ChannelLoad {
        throw SourceProblem.unreachable
    }

    func loadGuide(urls: [URL], window: GuideWindow) async throws -> GuideLoad {
        throw SourceProblem.guideUnavailable
    }
}
#endif
