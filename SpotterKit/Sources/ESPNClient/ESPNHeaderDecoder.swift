import Foundation
import SpotterModels

/// Decodes `site.web.api.espn.com/apis/v2/scoreboard/header` responses.
public enum ESPNHeaderDecoder {
    public static func decode(_ data: Data) throws -> [Game] {
        guard let response = try? JSONDecoder().decode(HeaderResponseDTO.self, from: data),
            let sports = response.sports
        else { throw ESPNError.badResponse }

        var games: [Game] = []
        for sportDTO in sports.elements {
            guard let sport = sportDTO.slug.flatMap(Sport.init(rawValue:)) else { continue }
            for leagueDTO in sportDTO.leagues?.elements ?? [] {
                guard let slug = ESPNGameBuilder.nonEmpty(leagueDTO.slug) else { continue }
                let league = ESPNGameBuilder.makeLeague(
                    sport: sport, slug: slug, name: leagueDTO.name, abbreviation: leagueDTO.abbreviation)
                for event in leagueDTO.events?.elements ?? [] {
                    if let game = makeGame(event, league: league) { games.append(game) }
                }
            }
        }
        return ESPNGameBuilder.mergeDuplicates(games)
    }

    private static func makeGame(_ event: HeaderEventDTO, league: League) -> Game? {
        let competitors = (event.competitors?.elements ?? []).map { dto in
            ESPNCompetitorFields(
                id: dto.id?.value, homeAway: dto.homeAway, displayName: dto.displayName, name: dto.name,
                shortDisplayName: dto.shortDisplayName, abbreviation: dto.abbreviation, location: dto.location,
                color: dto.color, alternateColor: dto.alternateColor, score: dto.score?.value, logo: dto.logo,
                logoDark: dto.logoDark)
        }
        let type = event.fullStatus?.type
        let broadcasts = (event.broadcasts?.elements ?? []).compactMap(makeBroadcast)
        var gameID = event.id?.value
        // Tennis: ESPN reuses one event id for every match of a tournament day; each row is its own match.
        if league.sport == .tennis, let base = ESPNGameBuilder.nonEmpty(gameID),
            let competition = ESPNGameBuilder.nonEmpty(event.competitionId?.value)
        {
            gameID = "\(base)~\(competition)"
        }
        return ESPNGameBuilder.makeGame(
            id: gameID, league: league, date: event.date, name: event.name, shortName: event.shortName,
            state: type?.state ?? event.status,
            shortDetail: type?.shortDetail ?? event.summary, detail: type?.detail ?? event.summary,
            competitors: competitors, broadcasts: broadcasts)
    }

    private static func makeBroadcast(_ dto: HeaderBroadcastDTO) -> Broadcast? {
        let name = ESPNGameBuilder.nonEmpty(dto.name) ?? ESPNGameBuilder.nonEmpty(dto.shortName)
            ?? ESPNGameBuilder.nonEmpty(dto.callLetters)
        guard let name else { return nil }
        let medium: BroadcastMedium =
            switch dto.type?.lowercased() {
            case "tv": .tv
            case "streaming": .streaming
            case "web": .web
            default: .unknown
            }
        return Broadcast(
            name: name, shortName: ESPNGameBuilder.nonEmpty(dto.shortName) ?? name,
            callLetters: dto.callLetters, slug: dto.slug, medium: medium, isNational: dto.isNational ?? false,
            priority: dto.priority ?? Int.max)
    }
}
