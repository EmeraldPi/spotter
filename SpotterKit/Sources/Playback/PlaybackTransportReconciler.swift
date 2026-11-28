import Foundation

/// Turns an engine status change that Spotter did not cause into the remote command it amounts to.
///
/// Picture in Picture has its own play/pause button. On the native route AVKit sets the player's rate; on the
/// software route the playback delegate calls the engine's transport. Neither goes through Spotter, so the only
/// evidence is the engine's status. Before every driver `play()`/`pause()` the controller records an expectation;
/// an unexpected change while Picture in Picture is up is reported as a command, so the coordinator's intent,
/// the button, audio demand and teardown all agree. Outside Picture in Picture nothing is reconciled.
struct PlaybackTransportReconciler {
    private var expectsPause = false
    private var expectsPlay = false

    /// Records that the controller is about to call the driver's `play()` (true) or `pause()` (false).
    mutating func expect(_ playing: Bool) {
        if playing {
            expectsPlay = true
            expectsPause = false
        } else {
            expectsPause = true
            expectsPlay = false
        }
    }

    mutating func observe(_ status: PlaybackStatus, wantsToPlay: Bool, pipActive: Bool) -> PlaybackRemoteCommand? {
        switch status {
        case .paused:
            // The first matching status consumes an expectation, whether or not Picture in Picture is up. The
            // opposite status proves an expectation for it never produced a change (the engine was already there).
            expectsPlay = false
            if expectsPause {
                expectsPause = false
                return nil
            }
            guard pipActive, wantsToPlay else { return nil }
            return .pause
        case .playing:
            expectsPause = false
            if expectsPlay {
                expectsPlay = false
                return nil
            }
            guard pipActive, !wantsToPlay else { return nil }
            return .play
        case .idle, .loading, .rebuffering, .reconnecting, .ended, .failed:
            return nil  // buffering and lifecycle phases are never transport
        }
    }

    /// Forgets expectations (a new engine, a release): nothing recorded for an old engine applies to the next.
    mutating func reset() {
        expectsPause = false
        expectsPlay = false
    }
}
