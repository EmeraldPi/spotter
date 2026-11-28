import Foundation
import SpotterModels
import Testing
@testable import Playback

struct PlaybackDisplayTextTests {
    @Test(arguments: [
        "Lakers @ Celtics", "http://u:p@h/live/1.ts", "ESPN?token=1", "rtmp://x", "www.x.tv", "a\u{0}b",
        String(repeating: "a", count: 121), "Bearer abc123", "ESPN Bearer", "Authorization Basic dXNlcjpwYXNz",
        "/live/user/pass/1.ts", "live/user/pass", "Password hunter2", "api_key abc", "Basic dXNlcjpwYXNz", "Basic dTpw", "[Basic dTpw]", "[-Basic dTpw]", "Basic +jpw", "[Basic +jpw]", "Basic-dTpw", "basic -dTpw", "-Basic dTpw", "~~Basic-dTpw", "***basic: dXNlcjpwYXNz", "(basic dXNlcjpwYXNz)", "ESPN - Basic dXNlcjpwYXNz",
        "ESPN basic dXNlcjpwYXNzd29yZA",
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

    private func credentialRequest(channelName: String, gameName: String?) -> PlaybackRequest {
        let base = PlaybackFixtures.channel("a")
        let channel = Channel(
            id: base.id, sourceID: base.sourceID, name: channelName, normalizedName: "n",
            streamURL: URL(string: "http://alice:s3cretpw@h.example.invalid/live/bobuser/pw12345/1.ts?token=zz9876")!)
        let queue = PlaybackQueue(
            candidates: [PlaybackCandidate(channel: channel, sourceName: "S")], selected: channel.id)!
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

    @Test(arguments: ["alice", "S3CRETPW", "bobuser HD", "pw12345", "zz9876 sports"])
    func knownSourceCredentialsNeverReachTitleOrSubtitle(leak: String) {
        // As the channel name, with no game: the title would be promoted from it.
        let channelOnly = PlaybackNowPlayingIdentity.make(for: credentialRequest(channelName: leak, gameName: nil))
        #expect(channelOnly.title == "Live stream")
        #expect(channelOnly.subtitle == nil)
        // As the channel name beside a game: the subtitle would carry it.
        let withGame = PlaybackNowPlayingIdentity.make(
            for: credentialRequest(channelName: leak, gameName: "Lakers vs Celtics"))
        #expect(withGame.title == "Lakers vs Celtics")
        #expect(withGame.subtitle == nil)
        // As the game name: the title would carry it.
        let leakyGame = PlaybackNowPlayingIdentity.make(for: credentialRequest(channelName: "ESPN FHD", gameName: leak))
        #expect(leakyGame.title == "ESPN FHD")
        #expect(leakyGame.subtitle == nil)
    }

    private func shortCredentialRequest(channelName: String, gameName: String?) -> PlaybackRequest {
        let base = PlaybackFixtures.channel("a")
        let channel = Channel(
            id: base.id, sourceID: base.sourceID, name: channelName, normalizedName: "n",
            streamURL: URL(
                string: "http://al:zx@h.example.invalid/live/1.ts?tk=q9&next=http://nu:np4ss@h2.example.invalid/x?k=v7")!)
        let queue = PlaybackQueue(
            candidates: [PlaybackCandidate(channel: channel, sourceName: "S")], selected: channel.id)!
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

    @Test(arguments: ["zx", "ESPN ZX", "al", "q9 sports", "nu", "np4ss", "v7", "NP4SS HD"])
    func shortAndNestedCredentialsNeverReachTitleOrSubtitle(leak: String) {
        let channelOnly = PlaybackNowPlayingIdentity.make(for: shortCredentialRequest(channelName: leak, gameName: nil))
        #expect(channelOnly == PlaybackNowPlayingIdentity(title: "Live stream", subtitle: nil))
        let withGame = PlaybackNowPlayingIdentity.make(
            for: shortCredentialRequest(channelName: leak, gameName: "Lakers vs Celtics"))
        #expect(withGame == PlaybackNowPlayingIdentity(title: "Lakers vs Celtics", subtitle: nil))
        let leakyGame = PlaybackNowPlayingIdentity.make(
            for: shortCredentialRequest(channelName: "ESPN FHD", gameName: leak))
        #expect(leakyGame == PlaybackNowPlayingIdentity(title: "ESPN FHD", subtitle: nil))
    }

    @Test func shortSecretsDoNotBlankOrdinaryNames() {
        // A two-letter secret matches a whole word only, so "Lazio" survives a secret "zi"-style fragment.
        let identity = PlaybackNowPlayingIdentity.make(
            for: shortCredentialRequest(channelName: "Alaska Sports", gameName: "Lakers vs Celtics"))
        #expect(identity == PlaybackNowPlayingIdentity(title: "Lakers vs Celtics", subtitle: "Alaska Sports"))
    }

    @Test(arguments: ["Basic Sports", "Basic Cable HD", "Basic Training"])
    func basicAsAnOrdinaryWordSurvives(name: String) {
        #expect(PlaybackDisplayText.safe(name) == name)
    }

    private func xtreamRequest(path: String, channelName: String, gameName: String?) -> PlaybackRequest {
        let base = PlaybackFixtures.channel("a")
        let channel = Channel(
            id: base.id, sourceID: base.sourceID, name: channelName, normalizedName: "n",
            streamURL: URL(string: "http://h11.example.invalid\(path)")!)
        let queue = PlaybackQueue(
            candidates: [PlaybackCandidate(channel: channel, sourceName: "S")], selected: channel.id)!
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

    /// Production accepts a 2-character Xtream password (`PlaybackLogPrivacyTests`) and punctuation credentials.
    @Test(arguments: [
        ("/live/abcd/cd/7.ts", "cd"), ("/live/abcd/cd/7.ts", "ESPN CD"), ("/live/abcd/cd/7.ts", "abcd"),
        ("/live/abcd/a-/7.ts", "a-"), ("/live/abcd/a-/7.ts", "ESPN a- HD"), ("/live/abcd/a-/7.ts", "A-Team"),
        ("/movie/wxyz/q_/9.mkv", "q_"),
        // A username containing an encoded slash must not shift the password out of its slot.
        ("/live/ab%2Fcd/zq/7.ts", "zq"), ("/live/ab%2Fcd/zq/7.ts", "ESPN ZQ HD"), ("/live/ab%2Fcd/zq/7.ts", "ab/cd"),
    ])
    func xtreamPathCredentialsOfAnyLengthNeverReachTitleOrSubtitle(path: String, leak: String) {
        let channelOnly = PlaybackNowPlayingIdentity.make(for: xtreamRequest(path: path, channelName: leak, gameName: nil))
        #expect(channelOnly == PlaybackNowPlayingIdentity(title: "Live stream", subtitle: nil))
        let withGame = PlaybackNowPlayingIdentity.make(
            for: xtreamRequest(path: path, channelName: leak, gameName: "Lakers vs Celtics"))
        #expect(withGame == PlaybackNowPlayingIdentity(title: "Lakers vs Celtics", subtitle: nil))
        let leakyGame = PlaybackNowPlayingIdentity.make(for: xtreamRequest(path: path, channelName: "ESPN FHD", gameName: leak))
        #expect(leakyGame == PlaybackNowPlayingIdentity(title: "ESPN FHD", subtitle: nil))
    }

    @Test func shortXtreamSlotsDoNotBlankOrdinaryNames() {
        for name in ["Alaska Sports", "TSN 1", "Cardiff City", "ABCD Network"] {
            let identity = PlaybackNowPlayingIdentity.make(
                for: xtreamRequest(path: "/live/abcd/cd/7.ts", channelName: name, gameName: "Lakers vs Celtics"))
            let expectedSubtitle: String? = name == "ABCD Network" ? nil : name
            #expect(identity == PlaybackNowPlayingIdentity(title: "Lakers vs Celtics", subtitle: expectedSubtitle))
        }
    }

    @Test func detachedBearerAndRelativePathNeverReachTitleOrSubtitle() {
        for leak in ["Bearer abc123", "/live/user/pass/1.ts"] {
            let channelOnly = PlaybackNowPlayingIdentity.make(for: request(channelName: leak, gameName: nil))
            #expect(channelOnly == PlaybackNowPlayingIdentity(title: "Live stream", subtitle: nil))
            let withGame = PlaybackNowPlayingIdentity.make(for: request(channelName: leak, gameName: "Lakers vs Celtics"))
            #expect(withGame == PlaybackNowPlayingIdentity(title: "Lakers vs Celtics", subtitle: nil))
        }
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
