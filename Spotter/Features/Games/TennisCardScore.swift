import Foundation
import SpotterModels

/// Every tennis score on screen. Each ESPN line is relative to the player it belongs to.
struct TennisCardScore {
    struct Column: Equatable {
        enum Player { case away, home }
        let away: Int
        let home: Int
        /// The loser's points in a 7-6 set.
        let tie: Int?
        /// A match tiebreak played instead of a last set: `away` and `home` are its points.
        var isDecidingTiebreak = false

        var winner: Player? {
            if isDecidingTiebreak { return away > home ? .away : .home }
            return Self.setWinner(away: away, home: home)
        }

        static func setWinner(away: Int, home: Int) -> Player? {
            switch (max(away, home), min(away, home)) {
            case (6, 0...4), (7, 5...6): away > home ? .away : .home
            default: nil
            }
        }

        var spoken: String {
            (isDecidingTiebreak ? "deciding tiebreak " : "") + "\(away) to \(home)" + (tie.map { ", tiebreak loser \($0) points" } ?? "")
        }
    }

    let sets: [Column]
    let activeSet: Int?
    let live: Bool
    let footer: String
    let summary: String

    /// The result once, from the away player's side: "3-6 7-6 5-7".
    var line: String { sets.map { "\($0.away)-\($0.home)" }.joined(separator: " ") }

    init?(_ game: Game, now: Date, delayed: Bool = false) {
        guard game.league.sport == .tennis, game.showsScore else { return nil }
        let detail = game.liveDetailText(at: now, abbreviated: true, isUpdateDelayed: delayed)
        live = !delayed && game.isLive(at: now) && !["retired", "ret", "walkover", "w/o"].contains(detail.lowercased())
        let number = live ? Self.setNumber(in: detail) : nil
        footer = number.map { "Set \($0)" } ?? detail
        sets = Self.columns(away: game.away.score, home: game.home.score)
        activeSet = number == sets.count && sets.last?.winner == nil ? number : nil

        let players = "\(game.away.shortName) versus \(game.home.shortName)"
        let scores = sets.isEmpty ? ["Score unavailable"] : sets.map(\.spoken)
        let status = (live ? ["live"] : []) + (footer.isEmpty ? [] : [footer])
        summary = ([players] + scores + status).joined(separator: ", ")
    }

    /// ESPN's live detail is the set's ordinal ("3rd").
    static func setNumber(in detail: String) -> Int? {
        let ordinals = ["1st", "2nd", "3rd", "4th", "5th"]
        return (1...5).first { detail == ordinals[$0 - 1] || detail == "Set \($0)" }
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
            guard let column = column(token, reverse: reverse) else { return nil }
            if columns.last != nil && columns.last?.winner == nil { return nil }
            columns.append(column)
        }
        return columns
    }

    /// One set. A tiebreak is either the loser's points, "7-6(5)", or both players', "7-6(7-5)".
    /// Points that contradict the games make the set unreadable.
    private static func column(_ token: Substring, reverse: Bool) -> Column? {
        guard let match = token.wholeMatch(of: /([0-7])-([0-7])(?:\(([0-9]{1,2})(?:-([0-9]{1,2}))?\))?/),
              let first = Int(match.1), let second = Int(match.2) else { return nil }
        func oriented(_ first: Int, _ second: Int, tie: Int? = nil, deciding: Bool = false) -> Column {
            Column(away: reverse ? second : first, home: reverse ? first : second, tie: tie, isDecidingTiebreak: deciding)
        }
        let isWon = Column.setWinner(away: first, home: second) != nil
        if max(first, second) == 7 && !isWon { return nil }
        guard let points = match.3.flatMap({ Int($0) }) else { return oriented(first, second) }
        guard let otherPoints = match.4.flatMap({ Int($0) }) else {
            return first + second == 13 ? oriented(first, second, tie: points) : nil
        }
        switch first + second {
        case 12 where first == second: return oriented(first, second)
        case 1, 13:
            guard points != otherPoints, (points > otherPoints) == (first > second) else { return nil }
            return first + second == 1
                ? oriented(points, otherPoints, deciding: true)
                : oriented(first, second, tie: min(points, otherPoints))
        default: return nil
        }
    }
}
