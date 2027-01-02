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
                    let eventLeague = ESPNGameBuilder.tourLeague(league, competitionType: event.competitionType?.slug)
                    if let game = makeGame(event, league: eventLeague) { games.append(game) }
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
        let broadcasts = (event.broadcasts?.elements ?? []).compactMap(ESPNGameBuilder.makeBroadcast)
        var gameID = event.id?.value
        // Tennis: each row is its own match; a row without a competition id keeps the plain event id.
        if league.sport == .tennis,
            let tennisID = ESPNGameBuilder.tennisGameID(
                eventID: gameID, competitionID: event.competitionId?.value)
        {
            gameID = tennisID
        }
        return ESPNGameBuilder.makeGame(
            id: gameID, league: league, date: event.date, name: event.name, shortName: event.shortName,
            state: type?.state ?? event.status,
            shortDetail: type?.shortDetail ?? event.summary, detail: type?.detail ?? event.summary,
            competitors: competitors, broadcasts: broadcasts)
    }
}
