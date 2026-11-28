import AetherEngine

/// Maps the engine's decoded remote command onto the three Spotter handles; everything else is consumed as
/// unsupported so a live stream never skips or seeks.
enum PlaybackRemoteCommandMapping {
    static func map(_ command: NowPlayingRemoteCommand) -> PlaybackRemoteCommand {
        switch command {
        case .play: .play
        case .pause: .pause
        case .togglePlayPause: .togglePlayPause
        case .skip, .changePosition, .nextTrack, .previousTrack: .unsupported
        }
    }
}
