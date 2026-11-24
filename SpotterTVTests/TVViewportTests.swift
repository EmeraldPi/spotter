import Playback
import Testing
@testable import SpotterTV

@MainActor @Suite struct TVViewportTests {
    @Test func televisionLimitIsTheExpandedLimit() {
        #expect(MultiviewViewport.televisionLimit == 4)
        #expect(MultiviewViewport.televisionLimit == MultiviewSession.expandedLimit)
    }

    @Test func fourTilesStayVisibleAndAFifthOpensTheChooser() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        for key in ["t1", "t2", "t3", "t4"] {
            await env.coordinator.addToMultiview(PlaybackAppFixtures.request(key))
            await settle()
            env.context(.multiview, limit: MultiviewViewport.televisionLimit)
        }
        #expect(env.coordinator.multiview.visibleTileIDs.count == 4)
        #expect(env.coordinator.multiview.tiles.count == 4)
        await env.coordinator.addToMultiview(PlaybackAppFixtures.request("t5"))
        #expect(env.coordinator.pendingAddition != nil)
        #expect(env.coordinator.multiview.tiles.count == 4)
    }
}
