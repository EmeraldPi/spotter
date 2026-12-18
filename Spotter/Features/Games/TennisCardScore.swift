import Foundation
import SpotterModels

/// Compact cards only. Each ESPN line is relative to the player it belongs to.
struct TennisCardScore {
    struct Column: Equatable {
        enum Player { case away, home }
        let away: Int
        let home: Int
        let tie: Int?

        var winner: Player? {
            switch (max(away, home), min(away, home)) {
            case (6, 0...4), (7, 5...6): away > home ? .away : .home
            default: nil
            }
        }

        var spoken: String {
            "\(away) to \(home)" + (tie.map { ", tiebreak loser \($0) points" } ?? "")
        }
    }

    let sets: [Column]
    let activeSet: Int?
    let live: Bool
    let footer: String
    let summary: String

    init?(_ game: Game, now: Date, delayed: Bool = false) {
        guard game.league.sport == .tennis, game.showsScore else { return nil }
        let detail = game.liveDetailText(at: now, abbreviated: true, isUpdateDelayed: delayed)
        live = !delayed && game.isLive(at: now) && !["retired", "ret", "walkover", "w/o"].contains(detail.lowercased())
        let ordinals = ["1st", "2nd", "3rd", "4th", "5th"]
        let number = live ? (1...5).first { detail == ordinals[$0 - 1] || detail == "Set \($0)" } : nil
        footer = number.map { "Set \($0)" } ?? detail
        sets = Self.columns(away: game.away.score, home: game.home.score)
        activeSet = number == sets.count && sets.last?.winner == nil ? number : nil

        let players = "\(game.away.shortName) versus \(game.home.shortName)"
        let scores = sets.isEmpty ? ["Score unavailable"] : sets.map(\.spoken)
        let status = (live ? ["live"] : []) + (footer.isEmpty ? [] : [footer])
        summary = ([players] + scores + status).joined(separator: ", ")
    }

    private static func columns(away: String?, home: String?) -> [Column] {
        guard let line = away ?? home, let columns = parse(line, reverse: away == nil) else { return [] }
        if away != nil, let home, parse(home, reverse: true) != columns { return [] }
        return columns
    }

    // Reject the whole line on gaps: dropping a token would move later sets left.
    private static func parse(_ line: String, reverse: Bool) -> [Column]? {
        let tokens = line.split(whereSeparator: \.isWhitespace)
        guard (1...5).contains(tokens.count) else { return nil }
        var columns: [Column] = []
        for token in tokens {
            guard let match = token.wholeMatch(of: /([0-7])-([0-7])(?:\(([0-9]{1,2})\))?/),
                  let first = Int(match.1), let second = Int(match.2) else { return nil }
            let column = Column(away: reverse ? second : first, home: reverse ? first : second,
                                tie: match.3.flatMap { Int($0) })
            if max(first, second) == 7 && column.winner == nil { return nil }
            if column.tie != nil && first + second != 13 { return nil }
            if columns.last != nil && columns.last?.winner == nil { return nil }
            columns.append(column)
        }
        return columns
    }
}
