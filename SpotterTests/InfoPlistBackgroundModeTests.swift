import Foundation
import MediaPlayer
import Playback
import SpotterModels
import Testing
@testable import Spotter

@Suite struct InfoPlistBackgroundModeTests {
    private func appInfo() throws -> [String: Any] {
        // The partial plist is compiled into the app's Info.plist, so the host bundle carries the key.
        try #require(Bundle(for: PlaybackCoordinator.self).infoDictionary)
    }

    @Test func declaresAudioBackgroundModeOnly() throws {
        let modes = try #require(try appInfo()["UIBackgroundModes"] as? [String])
        #expect(modes == ["audio"])
    }

    @Test func nowPlayingKeysMatchMediaPlayer() {
        #expect(MPMediaItemPropertyTitle == "title")
        #expect(MPMediaItemPropertyArtist == "artist")
        let identity = PlaybackNowPlayingIdentity(title: "Game", subtitle: nil)
        #expect(Set(PlaybackNowPlayingInfo.dictionary(for: identity).keys) == [MPMediaItemPropertyTitle, MPMediaItemPropertyArtist])
    }
}
