import Foundation
import SpotterModels

/// Decodes `site.api.espn.com/apis/site/v2/sports/{sport}/{league}/scoreboard` responses.
public enum ESPNScoreboardDecoder {
    public static func decode(_ data: Data, sport: Sport) throws -> [Game] {
        guard let response = try? JSONDecoder().decode(ScoreboardResponseDTO.self, from: data),
            let events = response.events,
            let leagueDTO = response.leagues?.elements.first,
            let slug = ESPNGameBuilder.nonEmpty(leagueDTO.slug)
        else { throw ESPNError.badResponse }

        let league = ESPNGameBuilder.makeLeague(
            sport: sport, slug: slug, name: leagueDTO.name, abbreviation: leagueDTO.abbreviation)
        var seen = Set<String>()
        var games: [Game] = []
        for event in events.elements {
            guard let game = makeGame(event, league: league), seen.insert(game.id).inserted else { continue }
            games.append(game)
        }
        return games
    }

    private static func makeGame(_ event: ScoreboardEventDTO, league: League) -> Game? {
        guard let competition = event.competitions?.elements.first else { return nil }
        let competitors = (competition.competitors?.elements ?? []).map { dto in
            ESPNCompetitorFields(
                id: dto.team?.id?.value ?? dto.id?.value, homeAway: dto.homeAway,
                displayName: dto.team?.displayName, name: dto.team?.name,
                shortDisplayName: dto.team?.shortDisplayName, abbreviation: dto.team?.abbreviation,
                location: dto.team?.location, color: dto.team?.color, alternateColor: dto.team?.alternateColor,
                score: dto.score?.value, logo: dto.team?.logo, logoDark: nil)
        }
        let type = event.status?.type ?? competition.status?.type
        return ESPNGameBuilder.makeGame(
            id: event.id?.value, league: league, date: event.date, name: event.name, shortName: event.shortName,
            state: type?.state, shortDetail: type?.shortDetail, detail: type?.detail,
            competitors: competitors, broadcasts: broadcasts(for: competition))
    }

    private static func broadcasts(for competition: ScoreboardEventDTO.Competition) -> [Broadcast] {
        if let geo = competition.geoBroadcasts?.elements {
            return geo.enumerated().compactMap { index, dto in
                guard let name = ESPNGameBuilder.nonEmpty(dto.media?.shortName) else { return nil }
                let medium: BroadcastMedium =
                    switch dto.type?.shortName?.lowercased() {
                    case "tv": .tv
                    case "streaming": .streaming
                    case "web": .web
                    default: .unknown
                    }
                return Broadcast(
                    name: name, shortName: name, callLetters: nil, slug: nil, medium: medium,
                    isNational: dto.market?.type?.lowercased() == "national", priority: index)
            }
        }
        var result: [Broadcast] = []
        for legacy in competition.broadcasts?.elements ?? [] {
            for name in legacy.names ?? [] where !name.isEmpty {
                result.append(
                    Broadcast(
                        name: name, shortName: name, callLetters: nil, slug: nil, medium: .unknown,
                        isNational: legacy.market?.lowercased() == "national", priority: result.count))
            }
        }
        return result
    }
}
