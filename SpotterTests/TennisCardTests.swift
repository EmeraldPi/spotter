import Foundation
import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

@MainActor @Suite struct TennisCardTests {
    private let now = Date(timeIntervalSince1970: 1_795_262_400)

    private func match(_ away: String?, _ home: String?, _ detail: String = "Final",
                       state: GameState = .final, sport: Sport = .tennis, tour: String = "wta") -> Game {
        let league = League(id: "\(sport.rawValue)/\(tour)", sport: sport, slug: tour, name: tour, abbreviation: tour)
        func player(_ name: String, _ score: String?, isHome: Bool) -> Competitor {
            Competitor(key: TeamKey(leagueID: league.id, teamID: name), displayName: name, shortName: name,
                       abbreviation: String(name.prefix(3)), location: nil, colorHex: nil, alternateColorHex: nil,
                       logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
        }
        return Game(id: "tennis~1", league: league, startDate: now, name: tour, shortName: tour,
                    status: GameStatus(state: state, shortDetail: detail, detail: detail),
                    away: player(tour == "atp" ? "Alexander Zverev" : "G. Minnen", away, isHome: false),
                    home: player(tour == "atp" ? "Stefanos Tsitsipas" : "Lisa Pigato", home, isHome: true), broadcasts: [])
    }

    @Test func reportedFinal() {
        let game = match("7-5 6-4", "5-7 4-6")
        let score = TennisCardScore(game, now: now)
        #expect(score?.summary == "G. Minnen versus Lisa Pigato, 7 to 5, 6 to 4, Final")
        #expect(score?.sets.map(\.winner) == [.away, .away])
    }

    @Test func liveSet() {
        let game = match("6-4 2-3", "4-6 3-2", "2nd", state: .live)
        let score = TennisCardScore(game, now: now)
        #expect(score?.footer == "Set 2")
        #expect(score?.activeSet == 2)
        #expect(score?.sets.map(\.winner) == [.away, nil])
        #expect(score?.summary == "G. Minnen versus Lisa Pigato, 6 to 4, 2 to 3, live, Set 2")
        let delayed = TennisCardScore(game, now: now, delayed: true)
        #expect(delayed?.footer == "Update delayed")
        #expect(delayed?.activeSet == nil)
        let expired = TennisCardScore(game, now: now.addingTimeInterval(9 * 3600))
        #expect(expired?.summary == "G. Minnen versus Lisa Pigato, 6 to 4, 2 to 3")
        #expect(expired?.activeSet == nil)
    }

    @Test func splitSetsAndTiebreaks() {
        let game = match("6-7(5) 6-3 4-6", "7-6(5) 3-6 6-4")
        let score = TennisCardScore(game, now: now)
        #expect(score?.sets.map(\.winner) == [.home, .away, .home])
        #expect(score?.sets.first?.tie == 5)
        let live = match("6-6", "6-6", "1st", state: .live)
        #expect(TennisCardScore(live, now: now)?.footer == "Set 1")
        #expect(TennisCardScore(live, now: now)?.sets.first?.winner == nil)
        let retired = TennisCardScore(match(nil, "6-3 4-2", "Retired"), now: now)
        #expect(retired?.footer == "Retired")
        #expect(retired?.sets.map(\.winner) == [.home, nil])
        #expect(TennisCardScore(match(nil, nil, "Retired", state: .live), now: now)?.live == false)
    }

    @Test func unreliableScores() {
        for game in [match(nil, nil), match("2", "1"), match("6-3", "4-6"), match("6-0 ? 3-6", nil)] {
            #expect(TennisCardScore(game, now: now)?.sets.isEmpty == true)
        }
        #expect(TennisCardScore(match(nil, nil, state: .scheduled), now: now) == nil)
        #expect(TennisCardScore(match("2", "1", sport: .soccer), now: now) == nil)
    }

    @Test func cardProof() async throws {
        let games = [match("7-5 6-4", "5-7 4-6"), match("6-4 2-3", "4-6 3-2", "2nd", state: .live),
                     match("6-7(5) 6-3 4-6", nil), match("6-3 3-6 7-6(4) 2-6 6-4", nil, tour: "atp")]
        let scores = games.compactMap { TennisCardScore($0, now: now) }
        #expect(scores.map { $0.sets.count } == [2, 2, 3, 5])
        guard let dir = EvidenceRenderer.outputDirectory else { return }
        for dark in [false, true] {
            let content = VStack(spacing: 12) {
                ForEach(scores.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 8) {
                        TennisCardRows(game: games[index], score: scores[index], awayFavorite: index == 3, homeFavorite: false)
                        Text(scores[index].footer).font(.caption).foregroundStyle(scores[index].activeSet == nil ? Color.secondary : .red)
                    }
                    .padding(12).frame(width: dark ? 320 : 220).background(.fill.tertiary, in: .rect(cornerRadius: 16))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.background)
            let image = try await EvidenceRenderer.render(content, options: .init(style: dark ? .dark : .light,
                contentSize: dark ? .extraExtraExtraLarge : .large))
            #expect(!EvidenceRenderer.isBlank(image))
            try image.pngData()?.write(to: dir.appending(path: dark ? "tennis-dark.png" : "tennis.png"))
        }
    }
}
