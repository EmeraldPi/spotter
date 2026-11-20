import AVFAudio

/// Production audio session: `.playback`, exclusive, activated only on demand.
actor PlaybackAudioSession: PlaybackAudioSessionManaging {
    func activate() async throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .moviePlayback, policy: .default, options: [])
        try session.setActive(true)
    }

    func deactivate() async {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
