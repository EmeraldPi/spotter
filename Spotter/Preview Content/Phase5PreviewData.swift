#if DEBUG
import Darwin
import Foundation
import Matching
import Playback
import SpotterModels

/// Deterministic seeds for the Phase 5 demos and previews. Pure values and fixtures: nothing here reads production
/// storage, opens a source or makes a request. Stream hosts are `.invalid`.
enum Phase5PreviewData {
    /// Channels per demo source in the `search-large` scenario (two sources → 100 000 filler channels).
    static let largePerSource = 50_000

    /// The searched channel content for a scenario. Everything except `search-large` is the small demo library;
    /// `search-large` is built off the main actor.
    @concurrent static func content(for scenario: Phase5DemoScenario) async -> [SourceContent] {
        switch scenario {
        case .searchLarge: await largeContent(perSource: largePerSource)
        default: PreviewData.demoContent
        }
    }

    /// The demo library plus `perSource` filler channels per demo source, all under the demo source IDs so they are
    /// inside the enabled/available set. `onBuild` reports whether construction ran on the main thread.
    @concurrent static func largeContent(
        perSource: Int, onBuild: @Sendable (Bool) -> Void = { _ in }
    ) async -> [SourceContent] {
        onBuild(pthread_main_np() != 0)
        return PreviewData.demoContent.map { base in
            var channels = base.channels
            channels.reserveCapacity(base.channels.count + perSource)
            for index in 0..<perSource {
                let name = "Arena Sports \(index)"
                channels.append(Channel(
                    id: ChannelID(sourceID: base.sourceID, key: "arena-\(index)"), sourceID: base.sourceID,
                    name: name, normalizedName: name.lowercased(), group: "Arena", quality: .fhd,
                    streamURL: URL(string: "http://demo.invalid/arena/\(index)")!))
            }
            return SourceContent(
                sourceID: base.sourceID, sourceName: base.sourceName, order: base.order, channels: channels,
                guideChannelIDs: base.guideChannelIDs, programmes: base.programmes)
        }
    }

    /// Source IDs a demo may play: the injected Search sources, plus the separate fake playback source only when an
    /// existing playback/multiview demo flag is active. Never broadly open.
    static func availableSourceIDs(playbackDemoActive: Bool) -> Set<SourceID> {
        var ids: Set<SourceID> = [PreviewData.demoSourceA.id, PreviewData.demoSourceB.id]
        if playbackDemoActive { ids.insert(PlaybackPreviewData.source) }
        return ids
    }

    /// The preferences the shared root store starts from.
    static func preferences(for scenario: Phase5DemoScenario) -> Preferences {
        var seed = PreviewData.preferences
        switch scenario {
        case .favorites:
            var teams: [FavoriteTeam] = []
            for game in PreviewData.games.prefix(4) {
                for competitor in [game.away, game.home] where !teams.contains(where: { $0.key == competitor.key }) {
                    teams.append(competitor.favoriteTeam)
                }
            }
            seed.favoriteTeams = Array(teams.prefix(5))
        case .hidden:
            // One league that is in the schedule, one that is not: both must be listed (raw ID for the absent one).
            let present = PreviewData.games.last.map(\.league.id) ?? "soccer/eng.1"
            seed.hiddenLeagueIDs = [present, "football/nfl"]
        case .order:
            var seen = Set<String>()
            let ids = PreviewData.games.map(\.league.id).filter { seen.insert($0).inserted }
            seed.leagueOrder = ids.reversed()
        case .appearanceLight: seed.appearance = .light
        case .appearanceDark: seed.appearance = .dark
        case .search, .prefill, .searchEmpty, .searchLarge, .settings, .about, .license: break
        }
        return seed
    }

    /// The Search query a scenario opens with (empty: nothing to open).
    static func query(for scenario: Phase5DemoScenario) -> String {
        switch scenario {
        case .search: "Cavaliers"
        case .prefill: "\(PreviewData.liveGame.away.shortName) \(PreviewData.liveGame.home.shortName)"
        case .searchEmpty: "zzzzzz"
        case .searchLarge: "Arena Sports 7"
        case .settings, .favorites, .hidden, .order, .appearanceLight, .appearanceDark, .about, .license: ""
        }
    }

    /// The Settings routes already pushed at startup; nil and ordinary scenarios start at the root list.
    static func settingsPath(for scenario: Phase5DemoScenario?) -> [SettingsRoute] {
        switch scenario {
        case .favorites: [.favorites]
        case .hidden: [.hiddenLeagues]
        case .order: [.leagueOrder]
        case .about: [.about]
        case .license: [.about, .disclosure(id: "aetherengine"), .license(resource: .aetherEngine)]
        default: []
        }
    }

    /// The live demo game with no logo URLs, to check badge/gradient contrast without any network.
    static var nilLogoGame: Game {
        func bare(_ c: Competitor) -> Competitor {
            Competitor(
                key: c.key, displayName: c.displayName, shortName: c.shortName, abbreviation: c.abbreviation,
                location: c.location, colorHex: c.colorHex, alternateColorHex: c.alternateColorHex,
                logoURL: nil, logoDarkURL: nil, score: c.score, isHome: c.isHome)
        }
        let game = PreviewData.liveGame
        return Game(
            id: game.id, league: game.league, startDate: game.startDate, name: game.name,
            shortName: game.shortName, status: game.status, away: bare(game.away), home: bare(game.home),
            broadcasts: game.broadcasts)
    }
}
#endif
