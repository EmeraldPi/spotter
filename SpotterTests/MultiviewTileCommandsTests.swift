import Foundation
import Playback
import Testing
@testable import Spotter

@MainActor @Suite struct MultiviewTileCommandsTests {
    typealias F = PlaybackAppFixtures

    private func twoTiles() async -> PlaybackEnv {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await settle()
        return env
    }

    @Test func selectAudioMovesAudibleAndSameSelectionIsNoOp() async {
        let env = await twoTiles()
        let session = env.coordinator.multiview
        let first = session.tiles[0].id, second = session.tiles[1].id
        #expect(session.audibleTileID == first)
        let before = env.hub.log
        await env.coordinator.selectAudio(tileID: first)
        #expect(env.hub.log == before)  // same selection: nothing happens
        await env.coordinator.selectAudio(tileID: second)
        await settle()
        #expect(session.audibleTileID == second)
        #expect(session.primaryTileID == first)  // stable primary: audio moves by volume only
        #expect(!env.hub.log.dropFirst(before.count).contains { $0.contains("stop") || $0.contains("load") })
    }

    @Test func pinMovesAudioAndReloadsNothing() async {
        let env = await twoTiles()
        let session = env.coordinator.multiview
        let second = session.tiles[1].id
        let before = env.hub.log
        await env.coordinator.pin(tileID: second)
        await settle()
        #expect(session.pinnedTileID == second && session.audibleTileID == second)
        #expect(!env.hub.log.dropFirst(before.count).contains { $0.contains("stop") || $0.contains("load") })
        env.context(.games, limit: 2)
        await env.coordinator.pin(tileID: session.tiles[0].id)
        #expect(session.pinnedTileID == second)
    }

    @Test func commandsAreIgnoredOutsideTheMultiviewTab() async {
        let env = await twoTiles()
        let session = env.coordinator.multiview
        let second = session.tiles[1].id
        env.context(.games, limit: 2)
        await env.coordinator.selectAudio(tileID: second)
        #expect(session.audibleTileID == session.tiles[0].id)
    }

    @Test func removeAndStopAllClearAssignmentsAndStopEngines() async {
        let env = await twoTiles()
        let session = env.coordinator.multiview
        env.coordinator.removeTile(tileID: session.tiles[0].id)
        #expect(session.tiles.count == 1)
        env.coordinator.stopAllTiles()
        await settle()
        #expect(session.tiles.isEmpty)
        #expect(env.hub.log.filter { $0.hasSuffix(":stop") }.count >= 2)
    }

    @Test func removeStopAllAndSwapAreIgnoredOutsideTheMultiviewTab() async {
        let env = await twoTiles()
        let session = env.coordinator.multiview
        let id = session.tiles[0].id
        env.context(.games, limit: 2)
        env.coordinator.requestSwap(tileID: id)
        #expect(env.coordinator.pendingSwapTileID == nil)
        env.coordinator.removeTile(tileID: id)
        #expect(session.tiles.count == 2)
        env.coordinator.stopAllTiles()
        #expect(session.tiles.count == 2)
        env.context(.multiview, .background, limit: 2)
        env.coordinator.removeTile(tileID: id)
        env.coordinator.stopAllTiles()
        env.coordinator.requestSwap(tileID: id)
        #expect(session.tiles.count == 2 && env.coordinator.pendingSwapTileID == nil)
        env.context(.multiview, .active, limit: 2)
        env.coordinator.requestSwap(tileID: id)
        #expect(env.coordinator.pendingSwapTileID == id)
    }

    @Test func swapRequestRecordsOnlyForExistingTiles() async {
        let env = await twoTiles()
        let id = env.coordinator.multiview.tiles[0].id
        env.coordinator.requestSwap(tileID: id)
        #expect(env.coordinator.pendingSwapTileID == id)
        env.coordinator.clearSwapRequest()
        env.coordinator.requestSwap(tileID: UUID())
        #expect(env.coordinator.pendingSwapTileID == nil)
    }

    @Test func demoArgumentParsesEveryScenarioAndRequiresDemoContent() {
        let demo = "-SpotterDemoContent"
        for scenario in MultiviewDemoScenario.allCases {
            #expect(InitialMultiviewArgument.parse([demo, "-SpotterMultiviewDemo", scenario.rawValue]) == scenario)
        }
        #expect(InitialMultiviewArgument.parse(["-SpotterMultiviewDemo", "two"]) == nil)
        #expect(InitialMultiviewArgument.parse([demo, "-SpotterMultiviewDemo", "bogus"]) == nil)
        #expect(InitialMultiviewArgument.parse([demo]) == nil)
    }

    @Test func portraitDemoKeepsTwoActiveAndTwoRetained() async {
        let coordinator = PlaybackCoordinator.preview()
        coordinator.applyContext(selectedTab: .multiview, scenePhase: .active, visibleLimit: 2)
        coordinator.seedMultiviewDemo(.four)
        #expect(coordinator.multiview.tiles.count == 4)
        #expect(coordinator.multiview.visibleTileIDs.count == 2)
        #expect(coordinator.multiview.visibleLimit == 2)
    }
}
