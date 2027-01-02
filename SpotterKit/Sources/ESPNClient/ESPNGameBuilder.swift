import Foundation
import SpotterModels

/// Source-neutral competitor fields shared by the header and scoreboard decoders.
struct ESPNCompetitorFields {
    var id: String?
    var homeAway: String?
    var displayName: String?
    var name: String?
    var shortDisplayName: String?
    var abbreviation: String?
    var location: String?
    var color: String?
    var alternateColor: String?
    var score: String?
    var logo: String?
    var logoDark: String?
}

/// Applies the mapping rules common to both ESPN endpoints.
enum ESPNGameBuilder {
    /// Merges rows sharing one game id (UFC lists one row per bout): the earliest row's start date, and the last
    /// row's competitors, names and status (the main event). Order of first appearance is kept. Tennis matches
    /// already have distinct ids (`eventID~competitionID`) so they never merge.
    static func mergeDuplicates(_ games: [Game]) -> [Game] {
        var order: [String] = []
        var groups: [String: [Game]] = [:]
        for game in games {
            if groups[game.id] == nil { order.append(game.id) }
            groups[game.id, default: []].append(game)
        }
        return order.compactMap { id in
            guard let rows = groups[id], let last = rows.last else { return nil }
            guard let earliest = rows.map(\.startDate).min(), earliest != last.startDate else { return last }
            return Game(
                id: last.id, league: last.league, startDate: earliest, name: last.name,
                shortName: last.shortName, status: last.status, away: last.away, home: last.home,
                broadcasts: last.broadcasts)
        }
    }

    static func makeLeague(sport: Sport, slug: String, name: String?, abbreviation: String?) -> League {
        let name = nonEmpty(name) ?? slug
        return League(
            id: "\(sport.rawValue)/\(slug)", sport: sport, slug: slug, name: name,
            abbreviation: nonEmpty(abbreviation) ?? name)
    }

    /// ESPN's sport-wide tennis feed files every match under ATP, so women's draws move to WTA. Mixed draws (United Cup)
    /// keep the payload's league: ESPN's own per-tour lists leave them out.
    static func tourLeague(_ league: League, competitionType: String?) -> League {
        guard league.sport == .tennis, league.slug != "wta", competitionType?.hasPrefix("womens-") == true else {
            return league
        }
        return makeLeague(sport: .tennis, slug: "wta", name: "WTA", abbreviation: "WTA")
    }

    static func makeGame(
        id: String?, league: League, date: String?, name: String?, shortName: String?, state: String?,
        shortDetail: String?, detail: String?, competitors: [ESPNCompetitorFields], broadcasts: [Broadcast]
    ) -> Game? {
        guard let id = nonEmpty(id), let startDate = ESPNDateParser.parse(date), competitors.count == 2 else {
            return nil
        }
        let hasHomeAway = competitors.allSatisfy { $0.homeAway != nil }
        let homeIndex: Int
        if hasHomeAway {
            guard let index = competitors.firstIndex(where: { $0.homeAway?.lowercased() == "home" }) else {
                return nil
            }
            homeIndex = index
        } else {
            homeIndex = 1
        }
        guard let home = makeCompetitor(competitors[homeIndex], league: league, isHome: true),
            let away = makeCompetitor(competitors[1 - homeIndex], league: league, isHome: false)
        else { return nil }
        let title = nonEmpty(name) ?? "\(away.displayName) at \(home.displayName)"
        return Game(
            id: id, league: league, startDate: startDate, name: title,
            shortName: nonEmpty(shortName) ?? title,
            status: GameStatus(
                state: GameState(espnState: state), shortDetail: shortDetail ?? "", detail: detail ?? ""),
            away: away, home: home, broadcasts: broadcasts)
    }

    static func makeCompetitor(_ fields: ESPNCompetitorFields, league: League, isHome: Bool) -> Competitor? {
        guard let teamID = nonEmpty(fields.id) else { return nil }
        let displayName =
            nonEmpty(fields.displayName) ?? nonEmpty(fields.name) ?? nonEmpty(fields.abbreviation) ?? ""
        let shortName =
            nonEmpty(fields.name) ?? nonEmpty(fields.shortDisplayName) ?? nonEmpty(fields.abbreviation)
            ?? displayName
        return Competitor(
            key: TeamKey(leagueID: league.id, teamID: teamID), displayName: displayName, shortName: shortName,
            abbreviation: nonEmpty(fields.abbreviation) ?? shortName, location: nonEmpty(fields.location),
            colorHex: hex(fields.color), alternateColorHex: hex(fields.alternateColor),
            logoURL: url(fields.logo), logoDarkURL: url(fields.logoDark), score: nonEmpty(fields.score),
            isHome: isHome)
    }

    /// Tennis: ESPN reuses one event id for every match of a tournament day; each row is its own match.
    static func tennisGameID(eventID: String?, competitionID: String?) -> String? {
        guard let base = nonEmpty(eventID), let competition = nonEmpty(competitionID) else { return nil }
        return "\(base)~\(competition)"
    }

    static func makeBroadcast(_ dto: HeaderBroadcastDTO) -> Broadcast? {
        let name = nonEmpty(dto.name) ?? nonEmpty(dto.shortName) ?? nonEmpty(dto.callLetters)
        guard let name else { return nil }
        let medium: BroadcastMedium =
            switch dto.type?.lowercased() {
            case "tv": .tv
            case "streaming": .streaming
            case "web": .web
            default: .unknown
            }
        return Broadcast(
            name: name, shortName: nonEmpty(dto.shortName) ?? name,
            callLetters: dto.callLetters, slug: dto.slug, medium: medium, isNational: dto.isNational ?? false,
            priority: dto.priority ?? Int.max)
    }

    static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        return string
    }

    private static func hex(_ string: String?) -> String? {
        nonEmpty(string.map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 })
    }

    private static func url(_ string: String?) -> URL? {
        nonEmpty(string).flatMap { URL(string: $0) }
    }
}
