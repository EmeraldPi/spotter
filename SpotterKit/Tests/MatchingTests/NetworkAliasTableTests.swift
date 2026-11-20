import SpotterModels
import Testing

@testable import Matching

@Suite struct NetworkAliasTableTests {
    @Test func standardTableLoadsWithUniqueKeys() {
        let aliases = NetworkAliasTable.standard.aliases
        #expect(aliases.count > 50)
        #expect(Set(aliases.map(\.key)).count == aliases.count)
    }

    @Test func normalizerForms() {
        #expect(NetworkNormalizer.normalize("ESPN+ 01") == "espn plus 01")
        #expect(NetworkNormalizer.normalize("US: ESPN FHD") == "espn")
        #expect(NetworkNormalizer.normalize("USA | HD") == "usa")
        #expect(NetworkNormalizer.normalize("Fox & Friends") == "fox and friends")
        #expect(NetworkNormalizer.normalizeKeepingBrackets("NBC Sports [Bay Area]") == "nbc sports bay area")
        #expect(NetworkNormalizer.normalizeKeepingBrackets("US: ESPN HD") == "espn")
        #expect(NetworkNormalizer.compact("Spectrum Sports Net") == "spectrumsportsnet")
        #expect(NetworkNormalizer.compact("Spectrum SportsNet HD") == "spectrumsportsnet")
    }

    @Test func callSigns() {
        #expect(NetworkNormalizer.callSign("KJZZ-TV") == "kjzz")
        #expect(NetworkNormalizer.callSign("wabc-dt") == "wabc")
        #expect(NetworkNormalizer.callSign("WXYZ") == "wxyz")
        #expect(NetworkNormalizer.callSign("ESPN") == nil)
        #expect(NetworkNormalizer.callSign("NESN") == nil)
        #expect(NetworkNormalizer.callSign(nil) == nil)
    }

    @Test func resolvesAliasesAndSkipsStreaming() {
        let resolver = NetworkResolver()
        #expect(resolver.network(for: broadcast("Fox Sports 1"))?.key == "fs1")
        #expect(resolver.network(for: broadcast("ESPN+")) == nil)
        #expect(resolver.network(for: broadcast("Prime Video", medium: .unknown)) == nil)
        #expect(resolver.network(for: broadcast("DAZN CLE", medium: .unknown)) == nil)
        #expect(resolver.network(for: broadcast("ESPN3", medium: .unknown)) == nil)
        #expect(resolver.network(for: broadcast("Some Streamer", medium: .streaming)) == nil)
        #expect(resolver.network(for: broadcast("Some Site", medium: .web)) == nil)
    }

    @Test func unknownTVNetworkGetsNameKey() {
        let ref = NetworkResolver().network(
            for: broadcast("New England Sports Network", short: "NESN"))
        #expect(ref == NetworkRef(key: "name:new england sports network", displayName: "NESN"))
    }

    @Test func networksDeduplicateAndKeepPriorityOrder() {
        let g = game(
            away: competitor("A"), home: competitor("B"),
            broadcasts: [
                broadcast("KJZZ-TV", call: "KJZZ-TV", national: false, priority: 2),
                broadcast("ESPN", national: true, priority: 1),
                broadcast("ESPN", national: false, priority: 3),
                broadcast("ESPN+", medium: .streaming),
            ])
        let keys = NetworkResolver().networks(for: g).map { $0.key }
        #expect(keys == ["espn", "name:kjzz tv"])
    }
}
