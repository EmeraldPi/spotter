import Foundation
import Testing
import SpotterModels
@testable import IPTVKit

@Suite struct VODFilterTests {
    @Test(arguments: [
        "VOD", "vod", "VOD | Action", "Movies 4K", "Movie", "Film", "Films: Drama", "Series", "TV Series",
        "tv-series", "TV Shows", "TV SHOWS - US", "Box Set", "Box Sets", "  Movies  ", "|VOD| Kids", "FILMS_HD",
    ])
    func vodGroupsAreFiltered(_ group: String) {
        #expect(VODFilter.isVODGroup(group))
        #expect(VODFilter.isVOD(url: URL(string: "http://h.example.com/live/u/p/1.ts")!, group: group))
    }

    @Test(arguments: ["Sports", "Live Events", "News", "Moviestar", "Filmore Network", "Seriesmax", "US | NFL", ""])
    func liveGroupsAreKept(_ group: String) {
        #expect(!VODFilter.isVODGroup(group))
    }

    @Test func nilGroupIsKept() {
        #expect(!VODFilter.isVOD(url: URL(string: "http://h.example.com/live/u/p/1.ts")!, group: nil))
    }

    @Test func parserSkipsVODGroupEntries() throws {
        let text = """
        #EXTM3U
        #EXTINF:-1 group-title="VOD | Action",Heat
        http://h.example.com/live/u/p/1.ts
        #EXTINF:-1 group-title="Movies 4K",Alien
        http://h.example.com/live/u/p/2.ts
        #EXTINF:-1 group-title="Sports",ESPN
        http://h.example.com/live/u/p/3.ts
        #EXTINF:-1 group-title="Live Events",PPV 1
        http://h.example.com/live/u/p/4.ts
        #EXTINF:-1,Via Ext Group
        #EXTGRP:Box Sets
        http://h.example.com/live/u/p/5.ts
        """
        var splitter = M3ULineSplitter(sourceID: .new())
        splitter.feed(Data(text.utf8))
        let list = try splitter.finish()
        #expect(list.channels.map(\.name) == ["ESPN", "PPV 1"])
    }
}
