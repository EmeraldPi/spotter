import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct GuideLinkerTests {
    let sourceID = SourceID.new()

    func channel(_ name: String, tvgID: String? = nil, tvgName: String? = nil, linked: String? = nil) -> Channel {
        Channel(
            id: ChannelID(sourceID: sourceID, key: name), sourceID: sourceID, name: name,
            normalizedName: ChannelNameNormalizer.normalize(name), tvgID: tvgID, tvgName: tvgName,
            streamURL: URL(string: "http://tv.example.com/\(name.count)")!, guideChannelID: linked
        )
    }

    @Test func exactTvgIDLinks() {
        let result = GuideLinker.link([channel("X", tvgID: "espn.us")], to: [GuideChannel(id: "espn.us", displayNames: ["Other"])])
        #expect(result[0].guideChannelID == "espn.us")
    }

    @Test func tvgIDIsCaseAndWhitespaceInsensitive() {
        let result = GuideLinker.link([channel("X", tvgID: "  ESPN.us ")], to: [GuideChannel(id: "espn.US", displayNames: [])])
        #expect(result[0].guideChannelID == "espn.US")
    }

    @Test func nameFallbackUsesTvgNameThenName() {
        let guide = [GuideChannel(id: "e", displayNames: ["ESPN"]), GuideChannel(id: "c", displayNames: ["CNN"])]
        let result = GuideLinker.link([channel("US: ESPN HD"), channel("Zzz", tvgName: "CNN HD")], to: guide)
        #expect(result.map(\.guideChannelID) == ["e", "c"])
    }

    @Test func ambiguousNameIsNotLinked() {
        let guide = [GuideChannel(id: "a", displayNames: ["ESPN"]), GuideChannel(id: "b", displayNames: ["ESPN HD"])]
        let result = GuideLinker.link([channel("ESPN")], to: guide)
        #expect(result[0].guideChannelID == nil)
    }

    @Test func variantsLinkToOneGuideChannel() {
        let guide = [GuideChannel(id: "e", displayNames: ["ESPN"])]
        let result = GuideLinker.link([channel("ESPN HD"), channel("ESPN FHD"), channel("ESPN Backup")], to: guide)
        #expect(result.map(\.guideChannelID) == ["e", "e", "e"])
    }

    @Test func staleIDsAreClearedAndNoMatchStaysNil() {
        let result = GuideLinker.link([channel("Nope", linked: "gone")], to: [GuideChannel(id: "e", displayNames: ["ESPN"])])
        #expect(result[0].guideChannelID == nil)
    }

    @Test func previousLinkIsIgnoredEvenWhenStillInGuide() {
        let result = GuideLinker.link([channel("Nope", linked: "e")], to: [GuideChannel(id: "e", displayNames: ["ESPN"])])
        #expect(result[0].guideChannelID == nil)
    }

    @Test func ambiguousNameDropsPreviousLink() {
        let guide = [GuideChannel(id: "a", displayNames: ["ESPN"]), GuideChannel(id: "b", displayNames: ["ESPN"])]
        #expect(GuideLinker.link([channel("ESPN", linked: "a")], to: guide)[0].guideChannelID == nil)
    }

    @Test func previousLinkReplacedByNewMatch() {
        let guide = [GuideChannel(id: "n", displayNames: ["ESPN"])]
        #expect(GuideLinker.link([channel("ESPN", linked: "old")], to: guide)[0].guideChannelID == "n")
    }

    @Test func emptyGuideClearsNothingToLinkTo() {
        let result = GuideLinker.link([channel("ESPN", tvgID: "x")], to: [])
        #expect(result[0].guideChannelID == nil)
    }
}
