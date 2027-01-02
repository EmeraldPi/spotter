import Foundation
import SpotterModels

/// Decodes `site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=…` responses for one sport. League
/// slugs and names come from the payload itself. Never request this endpoint without `sport=`.
public enum ESPNPersonalizedDecoder {
    public static func decode(_ data: Data, sport: Sport) throws -> [Game] {
        guard let response = try? JSONDecoder().decode(PersonalizedResponseDTO.self, from: data),
            let sports = response.sports
        else { throw ESPNError.badResponse }

        var games: [Game] = []
        for sportDTO in sports.elements where sportDTO.slug == sport.rawValue {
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

    private static func makeGame(_ event: PersonalizedEventDTO, league: League) -> Game? {
        let competitors = (event.competitors?.elements ?? []).map { dto in
            ESPNCompetitorFields(
                id: dto.id?.value, homeAway: dto.homeAway, displayName: dto.displayName, name: nil,
                shortDisplayName: dto.shortDisplayName, abbreviation: dto.abbreviation, location: dto.location,
                color: dto.color, alternateColor: dto.alternateColor, score: dto.score?.value, logo: dto.logo,
                logoDark: dto.logoDark)
        }
        var gameID = event.id?.value
        if league.sport == .tennis {
            // A plain event id would collapse a tournament day's matches into one game.
            guard let tennisID = ESPNGameBuilder.tennisGameID(
                eventID: gameID, competitionID: event.competitionId?.value)
            else { return nil }
            gameID = tennisID
        }
        let type = event.fullStatus?.type
        return ESPNGameBuilder.makeGame(
            id: gameID, league: league, date: event.date, name: event.name, shortName: event.shortName,
            state: type?.state ?? event.status,
            shortDetail: type?.shortDetail ?? event.summary, detail: type?.detail ?? event.summary,
            competitors: competitors,
            broadcasts: (event.broadcasts?.elements ?? []).compactMap(ESPNGameBuilder.makeBroadcast))
    }
}
