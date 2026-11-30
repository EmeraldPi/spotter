import SpotterModels
import Testing

@testable import Matching

@Suite struct BroadcastMatcherTests {
    private func run(_ broadcasts: [Broadcast], _ channelNames: [String]) -> [String: BroadcastCandidate] {
        let channels = channelNames.map { channel($0) }
        let g = game(away: competitor("A"), home: competitor("B"), broadcasts: broadcasts)
        let candidates = BroadcastMatcher(channels: channels, resolver: NetworkResolver()).candidates(for: g)
        return Dictionary(uniqueKeysWithValues: candidates.map { (channelNames[$0.channelIndex], $0) })
    }

    @Test func espnNearMisses() {
        let hits = ["ESPN", "ESPN HD", "US: ESPN FHD", "ESPN (East)", "ESPN Backup"]
        let misses = ["ESPN2", "ESPN 2", "ESPNU", "ESPN Deportes", "ESPNews", "ESPN+ 01"]
        let result = run([broadcast("ESPN")], hits + misses)
        #expect(Set(result.keys) == Set(hits))
        #expect(result.values.allSatisfy { $0.score == 100 && $0.network.key == "espn" })
    }

    @Test func espnOneIsEspn() {
        let hits = ["ESPN 1", "ESPN1", "espn 1", "  ESPN   1  ", "US: ESPN 1 HD", "ESPN1 FHD", "ESPN 1 (Backup)", "ESPN 1 West"]
        let result = run([broadcast("ESPN")], hits)
        #expect(Set(result.keys) == Set(hits))
        #expect(result.values.allSatisfy { $0.score == 100 && $0.network.key == "espn" })
    }

    @Test func espnOneDoesNotPullInOtherEspnChannels() {
        let misses = ["ESPN 2", "ESPN2", "ESPN 3", "ESPN 10", "ESPN 1 Deportes", "ESPN 1+", "ESPN News 1", "ESPNU 1"]
        #expect(run([broadcast("ESPN")], misses).isEmpty)
        // And ESPN 1 is not an ESPN2 channel.
        let espn2 = run([broadcast("ESPN2")], ["ESPN 1", "ESPN 2"])
        #expect(Set(espn2.keys) == ["ESPN 2"])
    }

    @Test func feedTokenStillAliasExact() {
        let result = run([broadcast("ESPN")], ["ESPN West", "ESPN Feed"])
        #expect(result.count == 2)
        #expect(result.values.allSatisfy { $0.score == 100 })
    }

    @Test func foxAffiliatesButNotSubBrands() {
        let names = ["FOX", "FOX 5 DC", "FOX Philadelphia", "FOX Sports 1", "FOX News", "FOX Business", "FOX Deportes"]
        let result = run([broadcast("FOX")], names)
        #expect(Set(result.keys) == ["FOX", "FOX 5 DC", "FOX Philadelphia"])
        #expect(result["FOX"]?.score == 100)
        #expect(result["FOX 5 DC"]?.score == 80)
        #expect(result["FOX Philadelphia"]?.score == 80)
    }

    @Test func cbsAffiliateAndCBSSN() {
        let names = ["CBS Chicago", "CBS Sports Network HD", "CBS Sports HQ", "NBC News Now", "WABC New York"]
        let cbs = run([broadcast("CBS")], names)
        #expect(Set(cbs.keys) == ["CBS Chicago"])
        let nbc = run([broadcast("NBC")], names)
        #expect(nbc.isEmpty)
        let both = run([broadcast("CBS"), broadcast("CBS Sports Network", short: "CBSSN")], names)
        #expect(both["CBS Sports Network HD"]?.network.key == "cbssn")
        #expect(both["CBS Chicago"]?.network.key == "cbs")
        #expect(both["CBS Sports HQ"] == nil)
    }

    @Test func abcNumberOrPlace() {
        let result = run([broadcast("ABC")], ["ABC 7 New York", "ABC New York", "ABC"])
        #expect(result.count == 3)
        #expect(result["ABC New York"]?.score == 80)
    }

    @Test func theCWAffiliates() {
        let names = ["The CW Boston", "The CW 11", "CW 11 Atlanta", "The CW", "CW", "CW Seed", "The Weather Channel"]
        let result = run([broadcast("The CW")], names)
        #expect(result["The CW Boston"]?.score == 80)
        #expect(result["The CW 11"]?.score == 80)
        #expect(result["CW 11 Atlanta"]?.score == 80)
        #expect(result["The CW"]?.score == 100)
        #expect(result["CW"]?.score == 100)
        #expect(result["CW Seed"]?.score == 80)
        #expect(result["The Weather Channel"] == nil)
    }

    @Test func countryCodeWithoutSeparatorIsNotStripped() {
        #expect(NetworkNormalizer.normalizeKeepingBrackets("In Demand") == "in demand")
        #expect(NetworkNormalizer.normalizeKeepingBrackets("US ESPN") == "us espn")
        #expect(NetworkNormalizer.normalizeKeepingBrackets("[US] NBC Sports Bay Area") == "nbc sports bay area")
        #expect(NetworkNormalizer.normalizeKeepingBrackets("(UK) Sky Sports") == "sky sports")
        #expect(NetworkNormalizer.normalizeKeepingBrackets("US - ESPN") == "espn")
        #expect(NetworkNormalizer.normalizeKeepingBrackets("[Bay Area] Sports") == "bay area sports")
        #expect(run([broadcast("USA Network", medium: .unknown)], ["Network"]).isEmpty)
        let bayArea = run([broadcast("NBC Sports Bay Area", national: false)], ["[US] NBC Sports [Bay Area]"])
        #expect(bayArea.values.first?.score == 90)
    }

    @Test func foxSports1ResolvesAndMatchesFS1() {
        let result = run([broadcast("Fox Sports 1", short: "FS1")], ["FS1 HD", "FOX Sports 1", "FOX"])
        #expect(Set(result.keys) == ["FS1 HD", "FOX Sports 1"])
        #expect(result["FS1 HD"]?.network.key == "fs1")
    }

    @Test func streamingBroadcastsNeverMatch() {
        let result = run(
            [broadcast("ESPN+", medium: .streaming), broadcast("Prime Video", medium: .unknown), broadcast("DAZN CLE", medium: .unknown)],
            ["ESPN+", "ESPN Plus", "Prime Video", "DAZN CLE", "DAZN"])
        #expect(result.isEmpty)
    }

    @Test func regionalExactNESN() {
        let result = run(
            [broadcast("New England Sports Network", short: "NESN", national: false)], ["US: NESN HD", "NESN Plus"])
        #expect(Set(result.keys) == ["US: NESN HD"])
        #expect(result["US: NESN HD"]?.score == 90)
        #expect(result["US: NESN HD"]?.network.displayName == "NESN")
    }

    @Test func regionalCompactSpectrum() {
        let result = run(
            [broadcast("Spectrum Sports Network", short: "Spectrum Sports Net", national: false)],
            ["US: Spectrum SportsNet HD"])
        #expect(result["US: Spectrum SportsNet HD"]?.score == 90)
    }

    @Test func regionalBracketKeepingKey() {
        let result = run(
            [broadcast("NBC Sports Bay Area", national: false)], ["NBC Sports [Bay Area]", "NBC Sports [Chicago]"])
        #expect(Set(result.keys) == ["NBC Sports [Bay Area]"])
        #expect(result["NBC Sports [Bay Area]"]?.score == 90)
    }

    @Test func ballyWestDoesNotMatchEast() {
        let result = run([broadcast("Bally Sports West", national: false)], ["Bally Sports East", "Bally Sports West HD"])
        #expect(Set(result.keys) == ["Bally Sports West HD"])
    }

    @Test func callSignKJZZ() {
        let result = run(
            [broadcast("KJZZ-TV", call: "KJZZ-TV", national: false)], ["KJZZ 14 Salt Lake", "KSL 5"])
        #expect(Set(result.keys) == ["KJZZ 14 Salt Lake"])
        #expect(result["KJZZ 14 Salt Lake"]?.score == 70)
    }

    @Test func usaNetworkForms() {
        let result = run([broadcast("USA Network")], ["USA Network HD", "USA East", "USA | HD", "USA Today"])
        #expect(Set(result.keys) == ["USA Network HD", "USA East", "USA | HD"])
        #expect(result.values.allSatisfy { $0.score == 100 })
    }

    @Test func tvgNameOnlyMatchIsFound() {
        let channels = [channel("Sports 12", tvgName: "ESPN HD")]
        let g = game(away: competitor("A"), home: competitor("B"), broadcasts: [broadcast("ESPN")])
        let found = BroadcastMatcher(channels: channels, resolver: NetworkResolver()).candidates(for: g)
        #expect(found.map(\.channelIndex) == [0])
    }

    @Test func oneCandidatePerChannelHighestScore() {
        let channels = [channel("ABC 7 New York")]
        let g = game(
            away: competitor("A"), home: competitor("B"),
            broadcasts: [broadcast("ABC"), broadcast("ABC 7 New York", short: "WABC", national: false)])
        let found = BroadcastMatcher(channels: channels, resolver: NetworkResolver()).candidates(for: g)
        #expect(found.count == 1)
        #expect(found[0].score == 90)
    }

    @Test func nationalBeatsLocalForSameNetwork() {
        let channels = [channel("ESPN")]
        let g = game(
            away: competitor("A"), home: competitor("B"),
            broadcasts: [broadcast("ESPN", national: false, priority: 1), broadcast("ESPN", national: true, priority: 5)])
        let found = BroadcastMatcher(channels: channels, resolver: NetworkResolver()).candidates(for: g)
        #expect(found.count == 1)
        #expect(found[0].isNational)
    }
}
