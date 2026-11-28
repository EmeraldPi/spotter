import Foundation
import SpotterModels
import Testing
@testable import Playback

struct PlaybackDisplayTextTests {
    @Test(arguments: [
        "Lakers @ Celtics", "http://u:p@h/live/1.ts", "ESPN?token=1", "rtmp://x", "www.x.tv", "a\u{0}b",
        String(repeating: "a", count: 121),
    ])
    func unsafeNamesAreRejected(raw: String) {
        #expect(PlaybackDisplayText.safe(raw) == nil)
    }

    @Test func ordinaryNamesPass() {
        for name in ["ESPN FHD", "Lakers vs Celtics", "TSN 1"] {
            #expect(PlaybackDisplayText.safe(name) == name)
        }
        #expect(PlaybackDisplayText.safe("   ") == nil)
        #expect(PlaybackDisplayText.safe(nil) == nil)
    }

    private func request(channelName: String, gameName: String?) -> PlaybackRequest {
        let base = PlaybackFixtures.channel("a")
        let channel = Channel(
            id: base.id, sourceID: base.sourceID, name: channelName, normalizedName: "n", streamURL: base.streamURL)
        let candidate = PlaybackCandidate(channel: channel, sourceName: "S")
        let queue = PlaybackQueue(candidates: [candidate], selected: channel.id)!
        var game: Game?
        if let gameName {
            let existing = PlaybackFixtures.game()
            game = Game(
                id: existing.id, league: existing.league, startDate: existing.startDate, name: gameName,
                shortName: existing.shortName, status: existing.status, away: existing.away, home: existing.home,
                broadcasts: existing.broadcasts)
        }
        return PlaybackRequest(game: game, kind: .name, queue: queue)
    }

    @Test func identityFallsBackWhenChannelNameIsACredentialURL() {
        let hostile = PlaybackNowPlayingIdentity.make(
            for: request(channelName: "http://user:s3cret@h/1.ts", gameName: nil))
        #expect(hostile.title == "Live stream")
        #expect(hostile.subtitle == nil)
        let withGame = PlaybackNowPlayingIdentity.make(
            for: request(channelName: "http://user:s3cret@h/1.ts", gameName: "Lakers vs Celtics"))
        #expect(withGame.title == "Lakers vs Celtics")
        #expect(withGame.subtitle == nil)
        let both = PlaybackNowPlayingIdentity.make(for: request(channelName: "ESPN FHD", gameName: "Lakers vs Celtics"))
        #expect(both.title == "Lakers vs Celtics")
        #expect(both.subtitle == "ESPN FHD")
        let channelOnly = PlaybackNowPlayingIdentity.make(for: request(channelName: "ESPN FHD", gameName: nil))
        #expect(channelOnly.title == "ESPN FHD")
        #expect(channelOnly.subtitle == nil)
    }

    @Test func nowPlayingDictionaryHasOnlySafeValues() {
        let identity = PlaybackNowPlayingIdentity.make(
            for: request(channelName: "http://user:s3cret@h/1.ts", gameName: "Lakers @ Celtics"))
        let dictionary = PlaybackNowPlayingInfo.dictionary(for: identity)
        #expect(Set(dictionary.keys) == ["artist", "title"])
        for value in dictionary.values {
            #expect(!value.contains("://"))
            #expect(!value.contains("@"))
            #expect(!value.contains("s3cret"))
        }
        #expect(dictionary["artist"] == "Spotter")
        #expect(dictionary["title"] == "Live stream")
    }
}
