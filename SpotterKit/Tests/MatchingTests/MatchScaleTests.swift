import Foundation
import SpotterModels
import Testing

@testable import Matching

@Suite struct MatchScaleTests {
    struct Lcg {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    /// Letters-only synthetic word (digits split tokens), e.g. 17 → "qzbr".
    static func word(_ prefix: String, _ n: Int) -> String {
        var value = n
        var letters = ""
        repeat {
            letters.append(Character(UnicodeScalar(UInt8(97 + value % 26))))
            value /= 26
        } while value > 0
        return prefix + letters
    }

    @Test(.timeLimit(.minutes(2))) func hundredThousandChannelsTwoHundredFiftyGames() async {
        let sourceIDs = (0..<3).map { _ in SourceID.new() }
        let games = 250
        let start = Fixture.referenceDate
        var rng = Lcg(state: 42)
        let vocabulary = (0..<3000).map { Self.word("fl", $0) }

        var planted: [Game] = []
        for i in 0..<games {
            let startDate = start.addingTimeInterval(Double(i) * 600)
            let away = Self.word("qza", i) + " " + Self.word("qzb", i)
            let home = Self.word("qzc", i) + " " + Self.word("qzd", i)
            planted.append(
                game(
                    id: "g\(i)", start: startDate, away: competitor(away, abbreviation: Self.word("QA", i).uppercased()),
                    home: competitor(home, abbreviation: Self.word("QH", i).uppercased()),
                    broadcasts: [broadcast("ESPN")]))
        }

        var contents: [SourceContent] = []
        for (s, id) in sourceIDs.enumerated() {
            var channels: [Channel] = []
            var programmes: [Programme] = []
            let guideCount = s == 2 ? 3334 : 3333
            for c in 0..<33_333 {
                let linked = c < guideCount ? "guide\(c)" : nil
                channels.append(channel("Channel \(Self.word("fl", c % 3000)) \(c)", key: "c\(c)", source: id, guideChannelID: linked))
            }
            // Planted matches.
            channels.append(channel("ESPN", key: "espn", source: id))
            if s == 0 {
                for i in 0..<games {
                    let g = planted[i]
                    channels.append(channel("\(g.away.displayName) vs \(g.home.displayName)", key: "name\(i)", source: id))
                }
            }
            if s == 1 {
                for i in 0..<games {
                    let g = planted[i]
                    channels.append(channel("Guided \(i)", key: "guided\(i)", source: id, guideChannelID: "planted\(i)"))
                    programmes.append(
                        programme(
                            "\(g.away.displayName) at \(g.home.displayName)", guideChannelID: "planted\(i)",
                            start: g.startDate))
                }
            }
            for p in 0..<100_000 {
                let guideID = "guide\(rng.next(guideCount))"
                let offset = Double(rng.next(40_000)) - 3_000
                let title = "\(vocabulary[rng.next(3000)]) \(vocabulary[rng.next(3000)]) \(vocabulary[rng.next(3000)])"
                _ = p
                programmes.append(
                    programme(title, guideChannelID: guideID, start: start.addingTimeInterval(offset), duration: 3600))
            }
            let guideIDs = Set((0..<guideCount).map { "guide\($0)" } + (s == 1 ? (0..<games).map { "planted\($0)" } : []))
            contents.append(
                SourceContent(
                    sourceID: id, sourceName: "S\(s)", order: s, channels: channels, guideChannelIDs: guideIDs,
                    programmes: programmes))
        }

        let clock = ContinuousClock()
        var index = MatchIndex.empty
        let build = await clock.measure { index = await MatchEngine.buildIndexOffMain(contents, revision: 1) }
        var result: [String: GameMatches] = [:]
        let now = start.addingTimeInterval(-3600)
        let match = await clock.measure {
            result = await MatchEngine.matchOffMain(planted, index: index, overrides: MatchOverrides(), now: now)
        }
        print("SCALE build=\(build) match=\(match) channels=\(index.channels.count)")

        #expect(result.count == games)
        for i in 0..<games {
            let m = result["g\(i)"]!
            #expect(m.national.count == 3, "ESPN on each source for g\(i)")
            #expect(m.guide.map(\.channel.name) == ["Guided \(i)"])
            #expect(m.name.map(\.channel.name) == ["\(planted[i].away.displayName) vs \(planted[i].home.displayName)"])
        }
        #expect(build + match < .seconds(20))
    }

    static let cities = [
        "New York", "Los Angeles", "San Francisco", "Kansas City", "Boston", "Chicago", "Miami", "Dallas", "Houston",
        "Denver", "Seattle", "Atlanta", "Detroit", "Phoenix", "Cleveland", "Tampa Bay", "Las Vegas", "Philadelphia",
        "Minnesota", "Baltimore",
    ]
    static let nicknames = [
        "Lakers", "Clippers", "Warriors", "Kings", "Knicks", "Nets", "Celtics", "Bulls", "Heat", "Magic", "Hawks",
        "Hornets", "Wizards", "Pistons", "Pacers", "Cavaliers", "Bucks", "Raptors", "Suns", "Jazz", "Nuggets",
        "Thunder", "Spurs", "Rockets", "Mavericks", "Grizzlies", "Pelicans", "Blazers", "Timberwolves", "Sixers",
        "Giants", "Jets", "Eagles", "Cowboys", "Packers", "Bears", "Lions", "Vikings", "Saints", "Falcons",
        "Panthers", "Buccaneers", "Rams", "Seahawks", "Cardinals", "Chiefs", "Raiders", "Chargers", "Broncos",
        "Ravens", "Steelers", "Browns", "Bengals", "Texans", "Colts", "Jaguars", "Titans", "Dolphins", "Bills",
        "Patriots",
    ]

    static func fullChannel(
        _ name: String, key: String, source: SourceID, quality: StreamQuality = .unknown, backup: Bool = false,
        guide: String? = nil
    ) -> Channel {
        Channel(
            id: ChannelID(sourceID: source, key: key), sourceID: source, name: name, normalizedName: name.lowercased(),
            quality: quality, isBackup: backup, streamURL: URL(string: "http://example.invalid/\(key)")!,
            guideChannelID: guide)
    }

    @Test(.timeLimit(.minutes(2))) func denseCandidatesStayFast() async {
        let sourceIDs = (0..<3).map { _ in SourceID.new() }
        let start = Fixture.referenceDate
        var rng = Lcg(state: 7)
        let vocabulary = (0..<3000).map { Self.word("fl", $0) }
        let teamCount = 60
        func team(_ t: Int) -> Competitor {
            let city = Self.cities[t % 20]
            let nick = Self.nicknames[t]
            return competitor(
                "\(city) \(nick)", shortName: nick, abbreviation: String(nick.prefix(3)).uppercased(), location: city,
                id: "t\(t)")
        }

        var games: [Game] = []
        for i in 0..<250 {
            let away = (i * 7) % teamCount
            var home = (i * 13 + 1) % teamCount
            if home == away { home = (home + 1) % teamCount }
            var broadcasts: [Broadcast] = []
            switch i % 3 {
            case 0: broadcasts.append(broadcast("ESPN"))
            case 1: broadcasts.append(broadcast("FOX"))
            default: broadcasts.append(broadcast("FS1"))
            }
            if i % 2 == 0 { broadcasts.append(broadcast("ABC", national: false, priority: 2)) }
            games.append(
                game(
                    id: "d\(i)", start: start.addingTimeInterval(Double(i) * 300), away: team(away), home: team(home),
                    broadcasts: broadcasts))
        }

        struct Planted: Hashable {
            let id: ChannelID
            let programme: Programme
        }
        var plantedGuide: [String: Set<Planted>] = [:]
        var plantedReplays: [String: Set<ChannelID>] = [:]
        var plantedNetwork: [String: Set<ChannelID>] = [:]  // network token → its planted channels

        var contents: [SourceContent] = []
        for (s, id) in sourceIDs.enumerated() {
            var channels: [Channel] = []
            var programmes: [Programme] = []
            var guideIDs = Set<String>()
            // Network channels (~650 per source).
            for name in ["ESPN", "ESPN HD", "ESPN 2", "FOX", "FOX HD", "FS1", "FS1 HD", "FS1 FHD", "ABC", "CBS", "NBC"] {
                let channel = Self.fullChannel(name, key: name.lowercased(), source: id)
                channels.append(channel)
                // "ESPN 2", "CBS" and "NBC" are decoys: no game is broadcast on them.
                switch name {
                case "ESPN", "ESPN HD": plantedNetwork["espn", default: []].insert(channel.id)
                case "FOX", "FOX HD": plantedNetwork["fox", default: []].insert(channel.id)
                case "FS1", "FS1 HD", "FS1 FHD": plantedNetwork["fs1", default: []].insert(channel.id)
                case "ABC": plantedNetwork["abc", default: []].insert(channel.id)
                default: break
                }
            }
            for city in Self.cities {
                for network in ["ABC", "CBS", "NBC", "FOX"] {
                    for n in 1...8 {
                        let affiliate = Self.fullChannel(
                            "\(network) \(n) \(city)", key: "\(network)\(n)\(city)", source: id)
                        channels.append(affiliate)
                        if network == "FOX" { plantedNetwork["fox", default: []].insert(affiliate.id) }
                        if network == "ABC" { plantedNetwork["abc", default: []].insert(affiliate.id) }
                    }
                }
            }
            // Filler channels; the first 300 are linked to one guide channel each (10 per guide channel below).
            for c in 0..<6000 {
                let guide = c < 3000 ? "fg\(c % 300)" : nil
                channels.append(Self.fullChannel("Channel \(Self.word("fl", c % 3000)) \(c)", key: "f\(c)", source: id, guide: guide))
            }
            for g in 0..<300 { guideIDs.insert("fg\(g)") }

            // Both-team listings across several guide channels, each linked to HD/FHD/backup channels.
            for (i, g) in games.enumerated() {
                for k in 0..<8 where k % 3 == s {
                    let guide = "pg\(i)_\(k)"
                    guideIDs.insert(guide)
                    let linked = [
                        Self.fullChannel("Slate \(i) \(k) HD", key: "pg\(i)_\(k)hd", source: id, quality: .hd, guide: guide),
                        Self.fullChannel("Slate \(i) \(k) FHD", key: "pg\(i)_\(k)fhd", source: id, quality: .fhd, guide: guide),
                        Self.fullChannel("Slate \(i) \(k) B", key: "pg\(i)_\(k)b", source: id, backup: true, guide: guide),
                    ]
                    channels.append(contentsOf: linked)
                    let replay = k >= 6
                    let prefix = replay ? (k == 6 ? "Classic: " : "Replay: ") : ""
                    let planted = programme(
                        "\(prefix)\(g.away.displayName) at \(g.home.displayName)", guideChannelID: guide,
                        start: g.startDate.addingTimeInterval(Double(k) * 120))
                    programmes.append(planted)
                    for channel in linked {
                        plantedGuide[g.id, default: []].insert(Planted(id: channel.id, programme: planted))
                        if replay { plantedReplays[g.id, default: []].insert(channel.id) }
                    }
                }
            }

            // 100k programmes in the window; ~20 % mention one real team (city or nickname).
            for _ in 0..<100_000 {
                let guide = "fg\(rng.next(300))"
                let offset = Double(rng.next(90_000)) - 10_800
                let title: String
                if rng.next(5) == 0 {
                    let t = rng.next(teamCount)
                    switch rng.next(4) {
                    case 0: title = "\(Self.cities[t % 20]) \(Self.nicknames[t])"
                    case 1: title = "\(Self.nicknames[t]) Pregame \(vocabulary[rng.next(3000)])"
                    case 2: title = "\(Self.cities[t % 20]) Tonight"
                    default: title = "\(vocabulary[rng.next(3000)]) \(Self.cities[t % 20])"
                    }
                } else {
                    title = "\(vocabulary[rng.next(3000)]) \(vocabulary[rng.next(3000)]) \(vocabulary[rng.next(3000)])"
                }
                programmes.append(programme(title, guideChannelID: guide, start: start.addingTimeInterval(offset), duration: 3600))
            }
            contents.append(
                SourceContent(
                    sourceID: id, sourceName: "S\(s)", order: s, channels: channels, guideChannelIDs: guideIDs,
                    programmes: programmes))
        }

        let clock = ContinuousClock()
        var index = MatchIndex.empty
        let build = await clock.measure { index = await MatchEngine.buildIndexOffMain(contents, revision: 1) }
        var result: [String: GameMatches] = [:]
        let now = start.addingTimeInterval(-3600)
        let match = await clock.measure {
            result = await MatchEngine.matchOffMain(games, index: index, overrides: MatchOverrides(), now: now)
        }
        print("DENSE build=\(build) match=\(match) channels=\(index.channels.count)")

        #expect(result.count == games.count)
        for (i, g) in games.enumerated() {
            let m = result[g.id]!
            let planted = plantedGuide[g.id] ?? []
            let found = Set(m.guide.map { Planted(id: $0.id, programme: $0.programme!) })
            #expect(found == planted, "guide set for \(g.id): \(found.count) found, \(planted.count) planted")
            #expect(m.guide.count == planted.count, "no duplicate channels for \(g.id)")
            let replays = plantedReplays[g.id] ?? []
            #expect(m.guide.first.map { !replays.contains($0.id) } == true, "top guide match is a replay for \(g.id)")
            if let lastLive = m.guide.lastIndex(where: { !replays.contains($0.id) }),
                let firstReplay = m.guide.firstIndex(where: { replays.contains($0.id) })
            {
                #expect(lastLive < firstReplay, "a replay outranks a live listing for \(g.id)")
            }

            let nationalToken = ["espn", "fox", "fs1"][i % 3]
            #expect(Set(m.national.map(\.id)) == plantedNetwork[nationalToken], "national for \(g.id)")
            #expect(m.national.count == plantedNetwork[nationalToken]?.count)
            let expectedLocal = i % 2 == 0 ? plantedNetwork["abc"] ?? [] : []
            #expect(Set(m.local.map(\.id)) == expectedLocal, "local for \(g.id)")
        }
        #expect(match < .seconds(10))
        #expect(build < .seconds(20))
    }
}
