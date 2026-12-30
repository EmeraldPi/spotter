import Playback
import SpotterModels
import Testing
@testable import SpotterTV

@MainActor @Suite struct TVGameStreamsTests {
    /// Review A2: the request factory must carry THAT row's channel, never the best match's. The view wiring is
    /// proven in `TVGamePageUITests` by the channel the Multiview placeholder shows after each placement.
    @Test func nonBestRowAddCarriesThatRowsChannel() throws {
        let game = PreviewData.liveGame
        let matches = try #require(PreviewData.matchResults[game.id])
        let rows = matches.list(.broadcast)
        let best = try #require(matches.best)
        let row = rows[1]
        let request = GamePlaybackEntry.add(game: game, match: row, matches: matches)
        #expect(request.queue.current.channel.id == row.channel.id)
        #expect(request.queue.current.channel.id != best.channel.id)
        #expect(request.queue.current.channel.name == "ESPN HD")
    }

    @Test func noMatchGameSearchPrefillIsPinned() {
        #expect(SearchPrefill.query(for: PreviewData.noMatchGame) == "Jazz Clippers")
    }
}
