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
}
