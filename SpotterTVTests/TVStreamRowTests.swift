import Foundation
import SpotterModels
import Testing
@testable import SpotterTV

/// The TV row's text formulas pin the phone wording (written fresh, same strings). Fabricated matches, no network.
@MainActor @Suite struct TVStreamRowTests {
    private let source = SourceID.new()

    private func match(
        _ name: String, group: String? = nil, kind: MatchKind, programme: Programme? = nil, alsoIn: [MatchKind] = [],
        pinned: Bool = false, sourceName: String = "Home Xtream"
    ) -> StreamMatch {
        let channel = Channel(
            id: ChannelID(sourceID: source, key: name), sourceID: source, name: name, normalizedName: name.lowercased(),
            group: group, quality: .hd, streamURL: URL(string: "http://demo.invalid/\(name)")!)
        return StreamMatch(
            channel: channel, sourceName: sourceName, sourceOrder: 0, kind: kind, score: 100, network: nil,
            programme: programme, alsoIn: alsoIn, isPinned: pinned)
    }

    @Test func guideRowShowsProgrammeAndTimes() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let stop = start.addingTimeInterval(3 * 3600)
        let programme = Programme(guideChannelID: "espn.us", start: start, stop: stop, title: "Grizzlies at Cavaliers")
        let line = TVStreamRow.secondaryLine(for: match("ESPN", kind: .guide, programme: programme))
        let from = start.formatted(date: .omitted, time: .shortened)
        let to = stop.formatted(date: .omitted, time: .shortened)
        #expect(line == "Grizzlies at Cavaliers · \(from)–\(to)")
    }

    @Test func nameRowShowsGroupAndSource() {
        #expect(TVStreamRow.secondaryLine(for: match("PPV 3", group: "PPV Events", kind: .name)) == "PPV Events · Home Xtream")
        // A blank or whitespace-only group leaves the source alone.
        #expect(TVStreamRow.secondaryLine(for: match("PPV 3", group: " ", kind: .name)) == "Home Xtream")
        #expect(TVStreamRow.secondaryLine(for: match("PPV 3", group: nil, kind: .name)) == "Home Xtream")
    }

    @Test func accessibilityTextListsAlsoInAndPinned() {
        let plain = match("ESPN FHD", kind: .name)
        #expect(TVStreamRow.accessibilityText(for: plain) == "ESPN FHD, Home Xtream")
        let rich = match("ESPN FHD", kind: .broadcast, alsoIn: [.guide, .name], pinned: true)
        #expect(TVStreamRow.accessibilityText(for: rich) == "ESPN FHD, Home Xtream, also in Guide and Name, pinned")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let programme = Programme(guideChannelID: "g", start: start, stop: start.addingTimeInterval(60), title: "Tip-off")
        #expect(TVStreamRow.accessibilityText(for: match("ESPN", kind: .guide, programme: programme))
            == "ESPN, Home Xtream, Tip-off")
    }
}
