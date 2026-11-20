import SpotterModels
import Testing
@testable import Spotter

struct DemoMatchesTests {
    @Test func liveDemoGameHasEveryKindOfMatch() throws {
        let matches = try #require(PreviewData.matchResults[PreviewData.liveGame.id])
        #expect(!matches.national.isEmpty)
        #expect(!matches.guide.isEmpty)
        #expect(!matches.name.isEmpty)
        #expect(matches.best != nil)
    }

    @Test func noMatchGameHasNoStreams() {
        let game = PreviewData.noMatchGame
        #expect(PreviewData.matchResults[game.id]?.streamCount == 0)
        #expect(game.id != PreviewData.liveGame.id)
    }
}
